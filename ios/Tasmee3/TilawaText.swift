import Foundation

/// The du'a, ziyarat and other texts besides the Qur'an, written for Tilawa (tilawa.dev) as more
/// "surahs" of its reference, so that it follows them as it follows the Qur'an: each text a surah
/// numbered past 114, each line an ayah, each word in Tilawa's sounds (its letters and vowels), read
/// off the vowelled text by simple rules. Tilawa hears sounds, not words, so it hears a du'a as well
/// as an ayah; what it lacks is how each word sounds, which this gives it. Kept apart from Tilawa so
/// it can be checked on the Mac.
enum TilawaText {
    /// The first surah number given to a text.
    static let firstSurah = 201

    /// For `items` (texts besides the Qur'an), in this order from `firstSurah`: the ayahs, as the
    /// elements of a JSON array in Tilawa's reference format.
    static func ayahs(_ items: [TextItem]) -> String {
        var out: [String] = []
        for (i, item) in items.enumerated() {
            for (a, line) in item.lines.enumerated() {
                out.append(ayah(surah: firstSurah + i, ayah: a + 1, words: words(line)))
            }
        }
        return out.joined(separator: ",")
    }

    /// The words of a line as `Session` makes them, without optional [ ] text: Tilawa follows the
    /// text without it (as most read it); read, it is words added, which don't stop the reader.
    /// (In it, Tilawa would take the words after it, often the same, for it.)
    static func words(_ line: String) -> [String] {
        let spaced = line.replacingOccurrences(of: "[", with: " [ ").replacingOccurrences(of: "]", with: " ] ")
        var out: [String] = []
        var opt = false
        for t in AR.tokens(spaced) {
            if t == "[" { opt = true } else if t == "]" { opt = false } else if !opt, !AR.norm(t).isEmpty { out.append(t) }
        }
        return out
    }

    static func ayah(surah: Int, ayah: Int, words: [String]) -> String {
        var prev: [String] = []
        var parts = words.enumerated().map { k, w -> String in
            var t = sounds(w, first: k == 0, last: k == words.count - 1)
            // «يا أبا» is said «يابا»: a hamza with a fatha after a long a runs into it.
            if prev.last == "A", t.count > 2, t[0] == "ء", t[1] == "a" { t.removeFirst(2) }
            prev = t
            return t.isEmpty ? "ء" : t.joined()
        }
        if parts.isEmpty { parts = ["ء"] }
        var offsets: [Int] = []
        var n = 0
        for p in parts { offsets.append(n); n += p.count + 1 }
        let p = parts.joined(separator: "|")
        let zeros = String(repeating: "0", count: p.count)
        let waqf = parts.map { s -> [String] in
            var s = s
            if let l = s.last, "aiu".contains(l) { s.removeLast() }
            return [s]
        }
        let obj: [String: Any] = [
            "s": surah, "a": ayah, "w": words.isEmpty ? ["ء"] : words, "p": p, "o": offsets,
            "waqf": waqf, "wm": parts.map { _ in 0 }, "iso": parts.map { [$0] }, "we": parts.last!,
            "aux": ["gem": zeros, "madd": zeros, "tafkheem": zeros, "ghunna": zeros, "qalqalah": zeros],
        ]
        let data = try! JSONSerialization.data(withJSONObject: obj)
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Sounds

    private static let fatha: Unicode.Scalar = "\u{064E}", damma: Unicode.Scalar = "\u{064F}", kasra: Unicode.Scalar = "\u{0650}"
    private static let sukun: Unicode.Scalar = "\u{0652}", shadda: Unicode.Scalar = "\u{0651}", dagger: Unicode.Scalar = "\u{0670}"
    private static let tanween: [Unicode.Scalar: String] = ["\u{064B}": "a", "\u{064C}": "u", "\u{064D}": "i"]
    private static let sun = Set("تثدذرزسشصضطظلن".unicodeScalars)
    private static let hamzas = Set("أإؤئءآ".unicodeScalars)
    private static let letters = Set("ءبتثجحخدذرزسشصضطظعغفقكلمنهوي".unicodeScalars)
    private static let vowels: Set<String> = ["a", "i", "u"]

    private struct L { var c: Unicode.Scalar; var m: [Unicode.Scalar] }

    private static func parse(_ word: String) -> [L] {
        var out: [L] = []
        for c in word.unicodeScalars {
            if (c.value >= 0x064B && c.value <= 0x0652) || c == dagger {
                if !out.isEmpty { out[out.count - 1].m.append(c) }
            } else if c != "ـ" {
                out.append(L(c: c == "ٱ" ? "ا" : c, m: []))
            }
        }
        return out
    }

    /// The sounds of a word: Tilawa's letters, a i u for the short vowels and A I U for the long.
    /// `first`/`last`: the word opens / ends its line (a hamza for a joining alif; no last vowel).
    static func sounds(_ word: String, first: Bool, last: Bool) -> [String] {
        var ls = parse(word)
        var t: [String] = []
        var pre: (String, String)?
        if ls.count > 2, "وفبك".unicodeScalars.contains(ls[0].c), ls[1].c == "ا", ls[2].c == "ل" {
            let v = ls[0].m.first ?? fatha
            pre = (String(ls[0].c), v == damma ? "u" : v == kasra ? "i" : "a")
            ls.removeFirst()
        }
        if let a = ls.first, a.c == "ا", a.m.allSatisfy({ [sukun, fatha, kasra, damma].contains($0) }) {
            let article = ls.count > 2 && ls[1].c == "ل"
            if first && pre == nil { t += ["ء", article ? "a" : "i"] }
            ls.removeFirst()
            // A sun letter: the lam of «ال» isn't said.
            if article, !ls[0].m.contains(shadda), ls[0].m.isEmpty, ls.count > 1, sun.contains(ls[1].c) { ls.removeFirst() }
        }
        if let pre { t = [pre.0, pre.1] + t }
        for (n, l) in ls.enumerated() {
            var c = l.c
            let m = l.m
            let end = n == ls.count - 1
            let prevVowel = t.last.flatMap { vowels.contains($0) ? $0 : nil }
            if hamzas.contains(c) {
                if c == "آ" { t += ["ء", "A"]; continue }
                c = "ء"
            }
            if c == "ا" || c == "ى" {
                if prevVowel == "a" { t[t.count - 1] = "A" }
                else if m.contains(dagger) || (t.last.map { letters.contains($0.unicodeScalars.first!) } ?? false) { t.append("A") }
                continue
            }
            let marked = m.contains { [fatha, damma, kasra, sukun, shadda].contains($0) }
            if c == "و", !marked, prevVowel == "u" { t[t.count - 1] = "U"; continue }
            if c == "ي", !marked, prevVowel == "i" { t[t.count - 1] = "I"; continue }
            if c == "ة" { c = end && last ? "ه" : "ت" }
            guard letters.contains(c) else { continue }
            let s = String(c)
            if !(t.last == s && m.contains(shadda)) { t.append(s) }
            // «اللّه», «اللّهمّ»: the long a after the doubled lam isn't written.
            if c == "ل", m.contains(shadda), n >= 1, n + 1 < ls.count, ls[n + 1].c == "ه", ls[n - 1].c == "ل" {
                t.append("A"); continue
            }
            var v = ""
            if m.contains(fatha) { v = "a" } else if m.contains(damma) { v = "u" } else if m.contains(kasra) { v = "i" }
            if m.contains(dagger) { v = "A" }
            if let tan = m.lazy.compactMap({ tanween[$0] }).first {
                if end && last { if tan == "a" { t.append("A") } } else { t += [tan, "ن"] }
                continue
            }
            if !v.isEmpty, !(end && last && vowels.contains(v)) { t.append(v) }
        }
        return allah(word, t)
    }

    /// «الله», «اللهم», «لله», «بالله»…: the long a after the lam isn't written.
    private static func allah(_ word: String, _ t: [String]) -> [String] {
        let bare = String(String.UnicodeScalarView(word.unicodeScalars.filter {
            !(($0.value >= 0x064B && $0.value <= 0x0652) || $0 == dagger || $0 == "ـ")
        })).replacingOccurrences(of: "ٱ", with: "ا")
        guard bare.range(of: "^[وفبتك]?ا?لله(م)?$", options: .regularExpression) != nil else { return t }
        guard !t.contains("A") || !zip(t, t.dropFirst()).contains(where: { $0 == "A" && $1 == "ه" }) else { return t }
        for k in 0..<max(0, t.count - 1) where t[k] == "ل" && t[k + 1] == "ه" {
            return Array(t[...k]) + ["A"] + Array(t[(k + 1)...])
        }
        return t
    }
}
