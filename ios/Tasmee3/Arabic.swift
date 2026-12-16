import Foundation

/// Arabic normalisation and fuzzy word matching (port of the web page's JavaScript).
enum AR {
    private static func isDia(_ v: UInt32) -> Bool {
        return (0x064B...0x065F).contains(v) || v == 0x0670 || v == 0x0640 || (0x06D6...0x06ED).contains(v) || (0x08F0...0x08F2).contains(v)
    }

    /// Removes diacritics only, keeps spaces and letters (used for speech hints).
    static func stripDiacritics(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars where !isDia(u.value) { out.append(u) }
        return String(out)
    }

    static func norm(_ s: String) -> String {
        // Apple writes the letter «ألف» of «الم» as the number ("1000 لام ميم").
        if s == "1000" || s == "١٠٠٠" { return "الف" }
        var out: [Character] = []
        for u in s.unicodeScalars {
            if isDia(u.value) { continue }
            var c = Character(u)
            switch c {
            case "أ", "إ", "آ", "ٱ": c = "ا"
            case "ى": c = "ي"
            case "ة": c = "ه"
            case "ؤ": c = "و"
            case "ئ": c = "ي"
            default: break
            }
            guard let sv = c.unicodeScalars.first?.value, (0x0621...0x064A).contains(sv) else { continue }
            out.append(c)
        }
        if out.count >= 3, let l = out.last, l == "ا" || l == "ي" { out[out.count - 1] = "ا" }
        return String(out)
    }

    static func lev(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        let m = x.count, n = y.count
        if m == 0 { return n }
        if n == 0 { return m }
        var p = Array(0...n)
        for i in 1...m {
            var c = [Int](repeating: 0, count: n + 1)
            c[0] = i
            for j in 1...n {
                c[j] = min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            p = c
        }
        return p[n]
    }

    private static func collapse(_ s: String) -> String {
        var out: [Character] = []
        for ch in s where out.last != ch { out.append(ch) }
        return String(out)
    }

    private static func ph(_ s: String) -> String {
        return collapse(String(s.map { $0 == "ظ" ? "ض" : $0 }))
    }

    private static func sk(_ s: String) -> String {
        return collapse(String(s.filter { $0 != "ا" }))
    }

    private static func cr(_ x0: String) -> String {
        var x = Array(x0)
        if x.count >= 4 && x[0] == "ا" && x[1] == "ل" { x.removeFirst(2) }
        if x.last == "ه" { x.removeLast() }
        if x.count > 4 {
            if x.count - 2 >= 3 && Array(x.suffix(2)) == ["ت", "ا"] {
                x.removeLast(2)
            } else if x.count - 1 >= 3 && x.last == "ت" {
                x.removeLast()
            }
        }
        return String(x)
    }

    private static let groups = ["قغك", "سصث", "تط", "ذزظض", "حخ"]

    /// The Qur'an only: letters Apple's recogniser mixes up in recitation, as one
    /// («تنذر» heard «تنظر» or «تنزلهم», «أشقاها» heard «عشقها», «جلاها» heard «جاءها»).
    static func foldQuran(_ s: String) -> String {
        collapse(String(s.map { c -> Character in
            switch c {
            case "ذ", "ظ", "ض": return "ز"
            case "ص", "ث": return "س"
            case "ط": return "ت"
            case "ع", "ء": return "ا"
            default: return c
            }
        }))
    }

    /// The Qur'an only: the same word once those letters are folded, or a long word whose
    /// first four letters are right and that is at most two letters off («لتنذر» heard «لتنزيل»).
    static func sameQuran(_ a: String, _ b: String) -> Bool {
        let fa = foldQuran(a), fb = foldQuran(b)
        if fa == fb || same(fa, fb) { return true }
        guard fa.count >= 5, fb.count >= 5, abs(fa.count - fb.count) <= 2,
              fa.prefix(4) == fb.prefix(4) else { return false }
        return lev(fa, fb) <= 2
    }

    private static func same0(_ a0: String, _ b0: String) -> Bool {
        if a0.isEmpty || b0.isEmpty { return false }
        let a = ph(a0), b = ph(b0)
        let al = a.count, bl = b.count
        if min(al, bl) >= 2 && (a == "ا" + b || b == "ا" + a) { return true }
        if bl >= 5 && sk(a) == sk(b) && sk(b).count >= 3 { return true }
        let t = bl <= 2 ? 0 : (bl <= 6 ? 1 : 2)
        if bl == 3 && a.first != b.first { return false }
        if lev(a, b) <= t { return true }
        if bl >= 5 && sk(b).count >= 4 && lev(sk(a), sk(b)) <= 1 { return true }
        if al >= 4 && bl >= 6 && bl > al && bl - al <= 3 && b.hasSuffix(a) { return true }
        if bl >= 4 && al >= 6 && al > bl && al - bl <= 3 && a.hasSuffix(b) { return true }
        let ca = cr(a), cb = cr(b)
        if ca.count < 3 || cb.count < 3 { return false }
        if ca == cb { return true }
        if cb.count >= 4 && (ca == "ا" + cb || cb == "ا" + ca) { return true }
        if cb.count >= 4 && lev(ca, cb) <= 1 {
            if ca.first == cb.first { return true }
            if let fa = ca.first, let fb = cb.first,
               groups.contains(where: { $0.contains(fa) && $0.contains(fb) }) { return true }
        }
        return false
    }

    private static let spRegex = try! NSRegularExpression(pattern: "^(?:و+ا?|ف)(?=.{3})")

    private static func sp(_ x: String) -> String {
        let r = NSRange(x.startIndex..., in: x)
        return spRegex.stringByReplacingMatches(in: x, range: r, withTemplate: "")
    }

    private static func subs(_ h: String, _ e: String) -> Bool {
        let hh = Array(h)
        var i = 0
        for c in e where i < hh.count && c == hh[i] { i += 1 }
        return i == hh.count
    }

    /// `a` = heard (normalised), `b` = expected (normalised).
    static func same(_ a: String, _ b: String) -> Bool {
        if same0(a, b) { return true }
        if a.isEmpty || b.isEmpty { return false }
        let A = sp(a), B = sp(b)
        if (A != a || B != b) && A.count >= 2 && B.count >= 3 && same0(A, B) { return true }
        return B.count >= 5 && A.count >= 3 && B.count - A.count <= 2 && A.first == B.first && subs(A, B)
    }

    /// Words in a line the way Session.load counts them (brackets and empty tokens left out).
    /// In the Qur'an the letters that open some surahs count one word for each letter.
    static func wordCount(_ line: String, quran: Bool = false) -> Int {
        let ws = tokens(line.replacingOccurrences(of: "[", with: " ").replacingOccurrences(of: "]", with: " "))
            .filter { !norm($0).isEmpty }
        guard quran, let first = ws.first, let l = openingLetters(first) else { return ws.count }
        return ws.count + l.count - 1
    }

    /// The names of the letters if `word` is a surah's opening letters: written bare, with no
    /// diacritics, in the plain text («الم», not «أَلَمْ»).
    static func openingLetters(_ word: String) -> [String]? {
        stripDiacritics(word) == word ? letters[norm(word)] : nil
    }

    /// The letters that open 29 surahs («الٓمٓ», «كٓهيعٓصٓ»…), as they are read: each letter by
    /// its name. Only these are taken, never the letters said as one word. Keyed by `norm`.
    static let letters: [String: [String]] = [
        "الم": ["ألف", "لام", "ميم"], "المص": ["ألف", "لام", "ميم", "صاد"], "الر": ["ألف", "لام", "را"],
        "المر": ["ألف", "لام", "ميم", "را"], "كهيعص": ["كاف", "ها", "يا", "عين", "صاد"], "طه": ["طا", "ها"],
        "طسم": ["طا", "سين", "ميم"], "طس": ["طا", "سين"], "يس": ["يا", "سين"], "ص": ["صاد"], "حم": ["حا", "ميم"],
        "عسق": ["عين", "سين", "قاف"], "ق": ["قاف"], "ن": ["نون"],
    ]

    static let letterNames = Set(letters.values.joined())
    static func isLetterName(_ txt: String) -> Bool { letterNames.contains(txt) }

    /// A letter's name as the recogniser may write it: «را», «راء» or the letter alone
    /// (for the opening letters only, see Session.same).
    static func sameLetter(_ heard: String, _ name: String) -> Bool {
        guard ["را", "ها", "يا", "طا", "حا"].contains(name) else { return false }
        return heard == name + "ء" || heard == String(name.prefix(1))
    }

    /// Splits at spaces, by scalar: to Swift a space followed by a stray diacritic («الله ُعليه»)
    /// is one character that isn't a space, and the two words would be taken as one.
    static func tokens(_ s: String) -> [String] {
        s.unicodeScalars.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map { String($0) }
    }
}
