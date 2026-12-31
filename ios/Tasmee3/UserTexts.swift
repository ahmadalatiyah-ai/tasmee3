import Foundation

/// Texts the reader added in the app, kept in Documents/user-texts.json.
enum UserTexts {
    static var url: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("user-texts.json")
    }

    static func load() -> [TextItem] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        guard let items = try? JSONDecoder().decode([TextItem].self, from: data) else {
            // Set aside, and what was agreed with the account about texts forgotten: they then come back here.
            let bad = url.appendingPathExtension("bad")
            try? FileManager.default.removeItem(at: bad)
            if (try? FileManager.default.moveItem(at: url, to: bad)) != nil { SyncState.forgetTexts() }
            return []
        }
        return items
            .map { TextItem(cat: Renames.cat($0.cat), title: $0.title, lines: $0.lines) }
    }

    static func save(_ items: [TextItem]) {
        guard let url, let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: url, options: .atomic)
    }

    // MARK: the bin

    /// A text the reader deleted, kept on this phone for 30 days in Documents/deleted-texts.json.
    struct Gone: Codable, Identifiable {
        var id = UUID()
        let at: Date
        let item: TextItem
    }
    private static var binURL: URL? { url?.deletingLastPathComponent().appendingPathComponent("deleted-texts.json") }

    static func bin() -> [Gone] {
        guard let binURL, let data = try? Data(contentsOf: binURL) else { return [] }
        return ((try? JSONDecoder().decode([Gone].self, from: data)) ?? []).filter { $0.at.timeIntervalSinceNow > -30 * 86_400 }
    }

    static func setBin(_ g: [Gone]) {
        guard let binURL, let data = try? JSONEncoder().encode(g) else { return }
        try? data.write(to: binURL, options: .atomic)
    }

    /// Splits pasted text into segments: one per line; a single long block is cut after
    /// punctuation, or every 18 words where there is none.
    static func segments(_ raw: String) -> [String] {
        let lines = raw.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if lines.count > 1 { return lines }
        guard let one = lines.first else { return [] }
        let words = one.split(separator: " ").map(String.init)
        guard words.count > 25 else { return [one] }
        var out: [String] = [], cur: [String] = []
        for w in words {
            cur.append(w)
            let ends = w.last.map { "،.؛:!؟?".contains($0) } ?? false
            if (ends && cur.count >= 5) || cur.count >= 18 {
                out.append(cur.joined(separator: " ")); cur = []
            }
        }
        if !cur.isEmpty { out.append(cur.joined(separator: " ")) }
        return out
    }
}
