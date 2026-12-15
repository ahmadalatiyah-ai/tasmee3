import Foundation
import CryptoKit

/// The app's Firestore database, read over plain HTTPS. Who may do what is in
/// firebase/firestore.rules; the key only names the project.
enum Cloud {
    /// Debug builds can be pointed at the emulator: launch with `-cloudBase http://127.0.0.1:8180/v1/projects/demo-tasmee3`.
    static var base: String {
        #if DEBUG
        if let b = UserDefaults.standard.string(forKey: "cloudBase") { return b }
        #endif
        return "https://firestore.googleapis.com/v1/projects/tasmee3-4541c"
    }

    private static let key = "AIzaSyDaZB-0xZphXV96QTBnhEGp_yvY_D09DzQ"
    private static let docs = "databases/(default)/documents"

    static func url(_ path: String, _ query: String = "") -> URL? {
        URL(string: "\(base)/\(docs)/\(path)?key=\(key)\(query)")
    }

    /// Firebase's sign-in services: `identitytoolkit.googleapis.com/…`.
    static func auth(_ path: String) -> URL? {
        var start = "https://"
        #if DEBUG
        if let b = UserDefaults.standard.string(forKey: "authBase") { start = b }
        #endif
        return URL(string: "\(start)\(path)?key=\(key)")
    }

    /// As the signed-in reader. Nil when there is no connection.
    static func send(_ method: String, _ path: String, token: String) async -> (Data, Int)? {
        await request(method, url(path), token, nil)
    }

    /// Writes the document's `json`, if it is still as it was at `version` (nil: not there yet).
    static func write(_ path: String, _ json: String, version: String?, token: String) async -> Int? {
        let name = (base.components(separatedBy: "/v1/").last ?? "") + "/\(docs)/\(path)"
        let write: [String: Any] = ["update": ["name": name, "fields": ["json": ["stringValue": json]]] as [String: Any],
                                    "currentDocument": version.map { ["updateTime": $0] } ?? ["exists": false] as [String: Any]]
        guard let body = try? JSONSerialization.data(withJSONObject: ["writes": [write]]) else { return nil }
        return await request("POST", URL(string: "\(base)/\(docs):commit?key=\(key)"), token, body)?.1
    }

    /// Writes the whole document, whatever was there. Text and whole numbers only.
    static func put(_ path: String, _ fields: [String: Any], token: String) async -> Bool {
        let name = (base.components(separatedBy: "/v1/").last ?? "") + "/\(docs)/\(path)"
        let values = fields.mapValues { v in (v as? Int).map { ["integerValue": String($0)] } ?? ["stringValue": "\(v)"] }
        guard let body = try? JSONSerialization.data(withJSONObject: ["writes": [["update": ["name": name, "fields": values] as [String: Any]]]]) else { return false }
        return await request("POST", URL(string: "\(base)/\(docs):commit?key=\(key)"), token, body)?.1 == 200
    }

    private static func request(_ method: String, _ u: URL?, _ token: String, _ body: Data?) async -> (Data, Int)? {
        guard let u else { return nil }
        var q = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        q.httpMethod = method
        q.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil { q.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        q.httpBody = body
        guard let (d, a) = try? await URLSession.shared.data(for: q), let h = a as? HTTPURLResponse else { return nil }
        return (d, h.statusCode)
    }

    /// One text field of a document; nil when there is no such document or no connection.
    static func text(_ path: String, _ field: String) async -> String? {
        struct Doc: Decodable { struct Value: Decodable { let stringValue: String? }; let fields: [String: Value] }
        guard let u = url(path) else { return nil }
        let q = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        guard let (d, a) = try? await URLSession.shared.data(for: q), (a as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return (try? JSONDecoder().decode(Doc.self, from: d))?.fields[field]?.stringValue
    }
}

/// The app's texts: those it came with, until a list has been published from the control
/// panel (admin/); then that list, kept on the phone. The same as android/…/Catalog.kt.
enum Catalog {
    /// `old`: titles it had before, whose saved progress is carried over.
    struct Entry: Codable { let cat: String; let title: String; let lines: [String]; let old: [String] }
    struct Saved: Codable { let v: Int; let items: [Entry] }
    private struct Published: Decodable {
        struct Item: Decodable { let title: String; let cat: String; let hash: String; let old: [String]? }
        let v: Int
        let items: [Item]
    }

    private static var file: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("catalog.json")
    }

    static func saved() -> Saved? {
        guard let f = file, let d = try? Data(contentsOf: f), let s = try? JSONDecoder().decode(Saved.self, from: d), !s.items.isEmpty else { return nil }
        return s
    }

    static func shipped() -> [TextItem]? {
        Bundle.main.url(forResource: "texts", withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([TextItem].self, from: $0) }
    }

    /// The Qur'an, from the Tanzil Project (tanzil.net), copied verbatim as its terms ask; the
    /// notice is kept in quran.json. Always shown, whatever list has been published.
    static func quran() -> [TextItem] { items("quran") }

    /// al-Sahifa al-Sajjadiyya, its 54 du'as, from Arabic Wikisource; see sahifa.json for what was
    /// done to it. Always shown, whatever list has been published.
    static func sahifa() -> [TextItem] { items("sahifa") }

    private static func items(_ file: String) -> [TextItem] {
        struct File: Decodable { let items: [TextItem] }
        return Bundle.main.url(forResource: file, withExtension: "json")
            .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(File.self, from: $0) }?.items ?? []
    }

    /// Must match hashOf in admin/admin.js.
    static func hash(_ text: String) -> String {
        String(SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined().prefix(32))
    }

    private static var checked: Date?

    /// Looks for a newer list and keeps it on the phone, whole or not at all. Only texts the
    /// phone doesn't have are fetched. True when there is something new to show.
    static func update() async -> Bool {
        if let c = checked, Date().timeIntervalSince(c) < 300 { return false }
        checked = Date()
        guard let json = await Cloud.text("published/current", "json") else { checked = nil; return false }
        let have = saved()
        guard let new = try? JSONDecoder().decode(Published.self, from: Data(json.utf8)), !new.items.isEmpty, new.v != have?.v else { return false }
        var bodies: [String: [String]] = [:]
        for lines in (shipped() ?? []).map(\.lines) + (have?.items ?? []).map(\.lines) { bodies[hash(lines.joined(separator: "\n"))] = lines }
        var items: [Entry] = []
        for i in new.items {
            if bodies[i.hash] == nil {
                guard let t = await Cloud.text("bodies/\(i.hash)", "text"), hash(t) == i.hash else { checked = nil; return false }
                bodies[i.hash] = t.components(separatedBy: "\n")
            }
            items.append(Entry(cat: i.cat, title: i.title, lines: bodies[i.hash] ?? [], old: i.old ?? []))
        }
        guard let f = file, let d = try? JSONEncoder().encode(Saved(v: new.v, items: items)) else { return false }
        return (try? d.write(to: f, options: .atomic)) != nil
    }
}
