import Foundation

/// Where each word of the Qur'an sits in the Madina mushaf (604 pages of 15 lines), from
/// mushaf.json. A place is `page * 16 + line`.
enum Mushaf {
    private struct File: Decodable { let ayat: [[Int]]; let runs: [[Int]]; let ends: [[Int]] }
    private static let file: File? = Bundle.main.url(forResource: "mushaf", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(File.self, from: $0) }
    /// Per surah, once asked for: the place of each of its words, and where each ayah starts in them.
    private static var kept: [Int: (places: [Int], starts: [Int])] = [:]

    private static func surah(_ s: Int) -> (places: [Int], starts: [Int])? {
        if let k = kept[s] { return k }
        guard let f = file, s >= 1, s <= f.runs.count, s <= f.ayat.count else { return nil }
        var places: [Int] = [], starts: [Int] = [0]
        let r = f.runs[s - 1]
        for i in stride(from: 0, to: r.count - 1, by: 2) { places += Array(repeating: r[i], count: r[i + 1]) }
        for n in f.ayat[s - 1] { starts.append(starts[starts.count - 1] + n) }
        kept[s] = (places, starts)
        return kept[s]
    }

    /// The places of the `count` words the app shows for ayah `a` of surah `s`. Where the app
    /// splits an ayah into one word more or fewer than the mushaf's count, they are spread over it.
    static func places(surah s: Int, ayah a: Int, count: Int) -> [Int]? {
        guard count > 0, let k = surah(s), a >= 1, a < k.starts.count else { return nil }
        let from = k.starts[a - 1], n = k.starts[a] - from
        guard n > 0, from + n <= k.places.count else { return nil }
        return (0..<count).map { k.places[from + min(n - 1, $0 * n / count)] }
    }

    /// The number that ends ayah `a` of surah `s` did not fit its last word's line: it begins the next one.
    static func signIsNext(surah s: Int, ayah a: Int) -> Bool {
        guard let f = file, s >= 1, s <= f.ends.count else { return false }
        return f.ends[s - 1].contains(a)
    }

    static var ready: Bool { file != nil }

    private struct Glyphs: Decodable { let s: [[String]] }
    private static let glyphFile: Glyphs? = Bundle.main.url(forResource: "mushafGlyphs", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Glyphs.self, from: $0) }

    /// The glyphs of ayah `a` of surah `s` in its page's font: one for each of its words, then the
    /// sign that ends it. Nil unless the app shows the ayah in as many words as the mushaf counts.
    static func glyphs(surah s: Int, ayah a: Int, count: Int) -> [String]? {
        guard let f = glyphFile, s >= 1, s <= f.s.count, a >= 1, a <= f.s[s - 1].count else { return nil }
        let g = f.s[s - 1][a - 1].split(separator: "|").map(String.init)
        return g.count == count + 1 ? g : nil
    }
}
