import Foundation

/// A second opinion on the Qur'an while Tilawa follows the reader: Apple's recogniser hears the
/// same voice, and a word it plainly heard as another word («الجان» for «الجوار», «تصدقان» for
/// «تكذبان») is a slip Tilawa often raises no doubt about (about half of the words swapped on
/// purpose in the recordings of 2026-12-18). It never moves the reader on; it only takes them
/// back to a word just passed.
///
/// Taken only when sure: one word of the text heard as one other word, between words heard
/// exactly (two before, one after), the two not alike in sound, the heard one not a cut-off
/// start of the word, and Apple still hearing it so a moment later.
final class SecondEar {
    private let text: [String]          // the words of the text, as `AR.norm` writes them
    private var base = 0                // where the reader was as this task began
    private var cut = 0                 // words of this task heard before a stop: an earlier reading
    private var seen: [String: Date] = [:]
    /// Where `Session` is.
    var pos: (() -> Int)?
    /// `Session` is stopped at a word (read wrong, or words left out before it). What Apple hears
    /// meanwhile, and heard before, is the reading that was stopped and its correction: once the
    /// reader goes on, «الصادقين» heard then for «المكذبين» took them back to the word they had
    /// just read again right (the user, 19 Dec 2026).
    var held: (() -> Bool)?
    /// Word `i` was read as another word; returns whether the reader was taken back to it.
    var onWrong: ((_ i: Int, _ heard: String) -> Bool)?
    /// Read in the settings (on by default).
    static var enabled: Bool { UserDefaults.standard.object(forKey: "secondEar") as? Bool ?? true }
    /// A word is taken back at most so often: Apple may hear a word wrongly the same way again.
    static let tries = 2
    private var times: [Int: Int] = [:]
    private var lastPos = 0
    static let before = 2, after = 1
    static let wait = 0.4
    static let window = 60

    init(words: [Word]) { text = words.map(\.n) }

    /// Apple began a new task (its words start over).
    func taskStarted() { base = pos?() ?? 0; cut = 0; count = 0; seen = [:] }

    /// The reader was taken back (by Tilawa or by this): what was heard so far is an earlier reading.
    func stopped() { cut = Int.max; seen = [:] }

    private var count = 0
    func heard(_ words: [String], final: Bool, now: Date = Date()) {
        var h = words.flatMap { $0.split(separator: " ").map { AR.norm(String($0)) } }.filter { !$0.isEmpty }
        // (Taken back, by Tilawa or by this: what was heard so far is an earlier reading.)
        let p = pos?() ?? 0
        if held?() == true { cut = Int.max; seen = [:]; lastPos = p; count = h.count; return }
        if cut == Int.max || p < lastPos { cut = count; seen = [:] }
        lastPos = p
        count = h.count
        guard p > 0, h.count > cut else { return }
        h = Array(h[cut...].suffix(Self.window))
        // The text the words may be: from a little before where they began to a little past the reader.
        let lo = max(0, min(base, p) - 5, p - Self.window - 20), hi = min(text.count, p + 12)
        guard hi - lo >= 4, h.count >= 4 else { return }
        var found: Set<String> = []
        for (i, x) in Self.swaps(Array(text[lo..<hi]), h).map({ ($0.0 + lo, $0.1) }) where i < p && p - i <= 12 && times[i, default: 0] < Self.tries {
            let key = "\(i) \(x)"
            found.insert(key)
            let since = seen[key] ?? now
            seen[key] = since
            if final || now.timeIntervalSince(since) >= Self.wait {
                times[i, default: 0] += 1
                if onWrong?(i, x) == true { stopped(); return }
            }
        }
        seen = seen.filter { found.contains($0.key) }
    }

    // MARK: the comparison

    /// The words of `t` heard in `h` as one other word, between words heard exactly.
    static func swaps(_ text: [String], _ heard: [String]) -> [(Int, String)] {
        // (Words are the same if Apple writes them alike: «ضل» and «ظل».)
        let t = text.map(sound), h = heard.map(sound)
        // Aligns all of `h` to a stretch of `t` (the ends of `t` are free).
        let n = t.count, m = h.count
        var d = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        for j in 0...m { d[0][j] = j }
        for i in 1...n {
            for j in 1...m {
                d[i][j] = min(d[i - 1][j - 1] + (t[i - 1] == h[j - 1] ? 0 : 1), d[i - 1][j] + 1, d[i][j - 1] + 1)
            }
        }
        var i = (0...n).min { d[$0][m] < d[$1][m] || (d[$0][m] == d[$1][m] && $0 > $1) }!
        var j = m
        // (kind: 0 same, 1 another word, 2 a word of the text not heard, 3 a word heard that isn't there)
        var ops: [(kind: Int, i: Int, j: Int)] = []
        while j > 0 {
            if i > 0, d[i][j] == d[i - 1][j - 1] + (t[i - 1] == h[j - 1] ? 0 : 1) {
                ops.append((t[i - 1] == h[j - 1] ? 0 : 1, i - 1, j - 1)); i -= 1; j -= 1
            } else if i > 0, d[i][j] == d[i - 1][j] + 1 {
                ops.append((2, i - 1, -1)); i -= 1
            } else {
                ops.append((3, -1, j - 1)); j -= 1
            }
        }
        ops.reverse()
        var out: [(Int, String)] = []
        var k = 0
        while k < ops.count {
            defer { k += 1 }
            guard ops[k].kind != 0 else { continue }
            // A stretch that isn't the same: one word of the text, heard as one word or as two
            // (Apple writes «تصدقان» as «تصدق أن»).
            var e = k
            while e + 1 < ops.count, ops[e + 1].kind != 0 { e += 1 }
            let part = ops[k...e]
            defer { k = e }
            let ti = part.filter { $0.i >= 0 }.map(\.i), hj = part.filter { $0.j >= 0 }.map(\.j)
            guard ti.count == 1, hj.count >= 1, hj.count <= 2, !part.contains(where: { $0.kind == 2 }),
                  k >= before, e + after < ops.count,
                  ops[(k - before)..<k].allSatisfy({ $0.kind == 0 }), ops[(e + 1)...(e + after)].allSatisfy({ $0.kind == 0 }) else { continue }
            let w = text[ti[0]], x = hj.map { heard[$0] }.joined()
            // (Cut off: the start of the word, some of its letters in order, or «ال» and a letter.)
            // (Or the word read on into the next: «وإذِ استسقى» heard as «وإذا».)
            guard w.count >= 3, x.count >= 3, !w.hasPrefix(x), !core(w).hasPrefix(core(x)), !x.hasPrefix(w),
                  !within(x, w), !(x.hasPrefix("ال") && x.count <= 3),
                  !(x.count < w.count && w.hasPrefix(x.dropLast())) else { continue }
            // (As near as the two get, with or without what may be joined to their starts: the
            // «ال» of «أليما» isn't the article, and Apple wrote it «الأليمة».)
            let forms = { (v: String) in Set([v, core(v)]).map { ending(sound($0)) } }
            let (a, b) = forms(w).flatMap { p in forms(x).map { (p, $0) } }.min {
                AR.lev($0.0, $0.1) * max($1.0.count, $1.1.count) < AR.lev($1.0, $1.1) * max($0.0.count, $0.1.count)
            }!
            if hj.count == 1 {
                guard AR.lev(a, b) * 2 >= max(a.count, b.count) + 1 else { continue }
            } else {
                // (Heard as two: half its letters differ, and its longer piece alone is unlike the word.)
                let c = sound(core(hj.map { heard[$0] }.max { $0.count < $1.count }!))
                guard AR.lev(a, b) * 2 >= max(a.count, b.count), AR.lev(a, c) * 2 >= max(a.count, c.count) + 1 else { continue }
            }
            out.append((ti[0], x))
        }
        return out
    }

    /// A word's last «ه» or «ا» alike (a tanwin read as «ـة»).
    static func ending(_ w: String) -> String { w.hasSuffix("ه") ? String(w.dropLast()) + "ا" : w }

    /// The letters of `x` are in `w`, in order.
    static func within(_ x: String, _ w: String) -> Bool {
        var it = w.makeIterator()
        return x.allSatisfy { c in while let d = it.next() { if d == c { return true } }; return false }
    }

    /// Letters Apple writes for one another.
    private static let alike: [Character: Character] = [
        "ث": "س", "ص": "س", "ذ": "ز", "ظ": "ز", "ض": "ز", "ط": "ت", "ق": "ك", "غ": "خ", "ح": "ه", "ء": "ا", "ع": "ا",
    ]
    static func sound(_ w: String) -> String { String(w.map { alike[$0] ?? $0 }) }
    /// The word without what is joined to its start.
    static func core(_ w: String) -> String {
        for p in ["وال", "فال", "بال", "كال", "لل", "ال", "و", "ف", "ب", "ل"] where w.hasPrefix(p) && w.count - p.count >= 3 {
            return String(w.dropFirst(p.count))
        }
        return w
    }
}
