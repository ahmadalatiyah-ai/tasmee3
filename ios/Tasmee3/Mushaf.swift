import Foundation

/// Where each word of the Qur'an sits in the Madina mushaf (604 pages of 15 lines), from
/// mushaf.json. A place is `page * 16 + line`.
enum Mushaf {
    private struct File: Decodable { let ayat: [[Int]]; let runs: [[Int]] }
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

    static var ready: Bool { file != nil }
}
