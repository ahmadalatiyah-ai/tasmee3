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

    /// A report to the control panel, written together with the count it takes (firestore.rules: so many
    /// an hour, and a few offered texts a day). True once it is there, now or from an earlier try.
    static func report(_ id: String, _ fields: [String: Any]) async -> Bool {
        let root = (base.components(separatedBy: "/v1/").last ?? "") + "/\(docs)"
        func bucket(_ at: Date) -> String {
            fields["body"] != nil ? "b\(Int(at.timeIntervalSince1970) / 86_400)" : "h\(Int(at.timeIntervalSince1970) / 3_600)"
        }
        func status(_ path: String) async -> Int? {
            guard let u = url(path), let (_, a) = try? await URLSession.shared.data(for: URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)) else { return nil }
            return (a as? HTTPURLResponse)?.statusCode
        }
        let clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        var now = Date()
        for _ in 0..<2 {
            let write: [String: Any] = ["update": ["name": "\(root)/reports/\(id)", "fields": fields] as [String: Any], "currentDocument": ["exists": false]]
            let count: [String: Any] = ["update": ["name": "\(root)/quota/\(bucket(now))", "fields": ["last": ["stringValue": id]]] as [String: Any],
                                        "updateMask": ["fieldPaths": ["last"]],
                                        "updateTransforms": [["fieldPath": "n", "increment": ["integerValue": "1"]] as [String: Any]]]
            guard let u = URL(string: "\(base)/\(docs):commit?key=\(key)"), let body = try? JSONSerialization.data(withJSONObject: ["writes": [write, count]]) else { return false }
            var q = URLRequest(url: u, timeoutInterval: 20)
            q.httpMethod = "POST"
            q.setValue("application/json", forHTTPHeaderField: "Content-Type")
            q.httpBody = body
            guard let (_, a) = try? await URLSession.shared.data(for: q), let h = a as? HTTPURLResponse else { return false }
            if h.statusCode == 200 { return true }
            // Refused because it is there already? (Only a report that is there may not be asked after;
            // the second question guards against rules that refuse every one.)
            if await status("reports/\(id)") == 403, await status("reports/\(id)-") == 404 { return true }
            // The phone's clock is wrong: once more, by the server's.
            guard let server = h.value(forHTTPHeaderField: "Date").flatMap(clock.date), bucket(server) != bucket(now) else { return false }
            now = server
        }
        return false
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
    /// notice is kept in quran.json. On screen it is in the King Fahd Complex's Uthmani text
    /// (`shown`), or Tanzil's (`shownAlt`) with Amiri Quran. Always shown, whatever list has been published.
    static func quran() -> [TextItem] { quranItems }

    private static let quranItems: [TextItem] = {
        struct File: Decodable { let items: [TextItem]; let juz: [[Int]]? }
        guard let url = Bundle.main.url(forResource: "quran", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        var surahs = file.items
        // Each line is one ayah. Every surah but al-Fatiha (whose basmala is its first ayah)
        // and al-Tawba (which has none) starts with its basmala on a line of its own.
        for k in surahs.indices {
            let basmala = k != 0 && k != 8
            surahs[k].marks = surahs[k].lines.indices.map { basmala ? $0 : $0 + 1 }
        }
        return surahs + juz(surahs, file.juz ?? [])
    }()

    static let juzNames = ["الأول", "الثاني", "الثالث", "الرابع", "الخامس", "السادس", "السابع", "الثامن", "التاسع", "العاشر",
        "الحادي عشر", "الثاني عشر", "الثالث عشر", "الرابع عشر", "الخامس عشر", "السادس عشر", "السابع عشر", "الثامن عشر",
        "التاسع عشر", "العشرون", "الحادي والعشرون", "الثاني والعشرون", "الثالث والعشرون", "الرابع والعشرون",
        "الخامس والعشرون", "السادس والعشرون", "السابع والعشرون", "الثامن والعشرون", "التاسع والعشرون", "الثلاثون"]

    /// The thirty ajza', from the surahs: `starts` holds where each begins, [surah, ayah].
    /// A basmala goes with the ayah after it.
    private static func juz(_ surahs: [TextItem], _ starts: [[Int]]) -> [TextItem] {
        guard !surahs.isEmpty, starts.count == juzNames.count, starts.allSatisfy({ $0.count == 2 }) else { return [] }
        return starts.indices.map { j in
            let from = (starts[j][0], starts[j][1])
            let to = j + 1 < starts.count ? (starts[j + 1][0], starts[j + 1][1]) : (surahs.count + 1, 1)
            var lines: [String] = [], marks: [Int] = [], heads: [String] = [], shown: [String] = [], alt: [String] = []
            for s in from.0...min(to.0, surahs.count) {
                let sur = surahs[s - 1]
                var first = true
                for (i, line) in sur.lines.enumerated() {
                    let m = sur.marks?[i] ?? 0
                    let at = (s, max(m, 1))
                    guard at >= from, at < to else { continue }
                    lines.append(line); marks.append(m)
                    if let s = sur.shown, i < s.count { shown.append(s[i]) }
                    if let s = sur.shownAlt, i < s.count { alt.append(s[i]) }
                    heads.append(first ? sur.title : "")
                    first = false
                }
            }
            return TextItem(cat: surahs[0].cat, title: "الجزء " + juzNames[j], lines: lines, marks: marks, heads: heads, part: j + 1,
                            shown: shown.count == lines.count ? shown : nil, shownAlt: alt.count == lines.count ? alt : nil)
        }
    }

    /// al-Sahifa al-Sajjadiyya, its 54 du'as, from Arabic Wikisource; see sahifa.json for what was
    /// done to it. Always shown, whatever list has been published.
    static func sahifa() -> [TextItem] { items("sahifa") }

    /// The du'as and ziyarat of the Ma'sumin from Haqibat al-Mumin (hmomen.com), by its makers'
    /// leave; see haqiba.json for what was done to them. Always shown, whatever list has been published.
    static func haqiba() -> [TextItem] { items("haqiba") }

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
        // What the phone lacks is asked for together (URLSession keeps to six at a time), not one after another.
        let missing = Set(new.items.map(\.hash)).subtracting(bodies.keys)
        let came = await withTaskGroup(of: (String, String?).self) { g in
            for h in missing { g.addTask { (h, await Cloud.text("bodies/\(h)", "text")) } }
            var out: [String: [String]] = [:]
            for await (h, t) in g { if let t, hash(t) == h { out[h] = t.components(separatedBy: "\n") } }
            return out
        }
        guard came.count == missing.count else { checked = nil; return false }
        bodies.merge(came) { a, _ in a }
        let items = new.items.map { Entry(cat: $0.cat, title: $0.title, lines: bodies[$0.hash] ?? [], old: $0.old ?? []) }
        guard let f = file, let d = try? JSONEncoder().encode(Saved(v: new.v, items: items)) else { return false }
        return (try? d.write(to: f, options: .atomic)) != nil
    }
}
