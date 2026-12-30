import Foundation

/// On trial, for du'a and ziyarat: the letters an Arabic phoneme model hears (ArabicEar), made into
/// words for `Session`. The model writes consonants as they were said, with no spaces: they are
/// lined up against the sounds of the text around the reader's place, and each word of the text is
/// given as itself when its sounds were heard, or as a word that is none of the text's when not.
final class PhonemeFeed {
    /// One sound of a word of the text as it may be heard: `may` when it can go unsaid (the «ن» of a
    /// tanwin, a «ة» read as «ه» at a stop).
    struct Sound { let c: Character; var alt: Character? = nil; var may = false }

    private let words: [Word]
    private let sounds: [[Sound]]
    /// Where `Session` is.
    var expected: (() -> Int)?
    var onWords: (([String], Bool) -> Void)?
    var onTaskStart: (() -> Void)?
    /// `Session` is stopped at a word heard wrong.
    var held: (() -> Bool)?
    /// Not in strict recitation: the reader, stopped at a red word, who reads on right is let go on
    /// (`onGoOn`: the word they are at, and the words gone past that were read).
    var lenient = false
    var onGoOn: ((Int, Set<Int>) -> Void)?
    /// The reader began at this word, not at the one waited for (`Session.begin`).
    var onBegin: ((Int) -> Void)?
    /// The same, found only after words were marked wrong: those marks were not the reader's.
    var onFound: ((Int) -> Void)?

    private(set) var log: [String] = []
    static var debug = false
    private func note(_ line: @autoclosure () -> String) { if Self.debug { log.append(line()) } }

    /// Heard and not yet given as a word.
    private var buf: [Character] = []
    private var heard: [String] = []
    private var lastSound = Date.distantPast
    /// The last letter the model wrote, heard or not.
    private var lastWritten: Character?
    /// With nothing new for this long, what is left is judged without waiting for what follows it.
    static let quiet = 1.2
    static let taskWords = 150

    /// The Qur'an, as a second opinion (`PhonemeSecond`): its text marks what is said into the next
    /// letter, a «و» or «ي» that is said counts as a sound, and a word is another word only when
    /// other sounds were heard in its place (the model drops sounds on a reciter's long vowels).
    /// Measured on the Mac, 19 Dec 2026: 16 of the user's 19 swaps, 10 false in 2884 words.
    let quran: Bool
    /// «حفّظني»: a wrong word is red at once, though nothing is said after it.
    var atOnce = false

    init(words: [Word], quran: Bool = false) {
        self.words = words
        self.quran = quran
        sounds = words.indices.map {
            Self.sounds(words[$0].txt, next: $0 + 1 < words.count ? words[$0 + 1].txt : nil, quran: quran,
                        stop: $0 + 1 == words.count || words[$0 + 1].seg != words[$0].seg)
        }
    }

    /// What was heard and not yet judged is let go (the reader was taken elsewhere).
    func reset() { buf = []; lastWritten = nil }

    // MARK: the text's words as they sound

    private static let sun = Set("تثدذرزسشصضطظلن")
    private static let weak = Set("اويىءأإآؤئٱ")
    private static let tanwin: Set<UInt32> = [0x064B, 0x064C, 0x064D]
    /// A «ن» that ends a word is swallowed by these when they begin the next.
    private static let swallow = Set("يرملون")

    /// The letters of what the model writes, and of the text, that are told apart here.
    static func fold(_ c: Character, quran: Bool = false) -> Character? {
        switch c {
        case "و", "ي": return quran ? c : nil
        case "ظ": return "ض"
        case "ں": return "ن"
        case "ة": return "ه"
        default:
            guard let v = c.unicodeScalars.first?.value, (0x0621...0x064A).contains(v), !weak.contains(c) else { return nil }
            return c
        }
    }

    /// Sounds two engines, or two readers, often give one for the other: half a difference.
    private static let near: [Set<Character>] = [["س", "ص"], ["ت", "ط"], ["ذ", "ز"], ["ض", "د"], ["ث", "س"], ["ق", "ك"], ["ه", "ح"], ["ذ", "ض"], ["ز", "ض"], ["ث", "ت"], ["ذ", "د"], ["ع", "ح"], ["غ", "خ"], ["ج", "ش"]]
    private static func differ(_ a: Sound, _ b: Character) -> Double {
        if a.c == b || a.alt == b { return 0 }
        return near.contains([a.c, b]) ? 0.5 : 1
    }

    /// The same, for a du'a or poem in «حفّظني», where nothing after the word makes up for a sound misheard:
    /// «مَروعه» is often said, and written, «مروعت» or «بروعه».
    private func differ(_ i: Int, _ ref: [Sound], _ own: [Int], _ b: Character) -> Double {
        let c = Self.differ(ref[i], b)
        guard c == 1, atOnce, !quran else { return c }
        let first = i == 0 || own[i - 1] != own[i], last = i + 1 == ref.count || own[i + 1] != own[i]
        return last && ref[i].c == "ه" && b == "ت" || first && ref[i].c == "م" && b == "ب" ? 0.5 : c
    }

    /// `stop`: the word ends its line (in the Qur'an, an ayah: a «ةٍ» is read «ه» there).
    static func sounds(_ txt: String, next: String?, quran: Bool = false, stop: Bool = false) -> [Sound] {
        var letters: [(Character, Bool)] = []      // the letter, and whether a tanwin is on it
        var vowel: [Int: UInt32] = [:]             // the short vowel on a letter
        var marked = Set<Int>(), doubled = Set<Int>()
        for u in txt.unicodeScalars {
            if (0x064B...0x0652).contains(u.value), !letters.isEmpty { marked.insert(letters.count - 1) }
            if u.value == 0x0651, !letters.isEmpty { doubled.insert(letters.count - 1) }
            if tanwin.contains(u.value) { if !letters.isEmpty { letters[letters.count - 1].1 = true }; continue }
            if (0x064E...0x0650).contains(u.value), !letters.isEmpty { vowel[letters.count - 1] = u.value }
            if (0x0621...0x064A).contains(u.value) || u.value == 0x0671 { letters.append((Character(u), false)) }
        }
        // The article before a sun letter: its «ل» is not said.
        var k = 0
        if letters.count > 3, "وفبكل".contains(letters[0].0), letters[1].0 == "ا" || letters[1].0 == "ٱ" { k = 1 }
        // (The Qur'an's text marks it, as it does every letter said into the next: below.)
        if !quran, letters.count > k + 2, letters[k].0 == "ا" || letters[k].0 == "ٱ", letters[k + 1].0 == "ل", sun.contains(letters[k + 2].0), letters[k + 2].0 != "ل" {
            letters.remove(at: k + 1)
            vowel = Dictionary(uniqueKeysWithValues: vowel.compactMap { $0.key == k + 1 ? nil : ($0.key > k + 1 ? $0.key - 1 : $0.key, $0.value) })
        }
        var out: [Sound] = []
        for (i, (c, tan)) in letters.enumerated() {
            if c == "ة" {
                // «ة»: «ت» read on, «ه» or nothing at a stop.
                let atStop = quran && stop
                out.append(Sound(c: "ت", alt: tan && !atStop ? nil : "ه", may: (!tan || atStop) && i == letters.count - 1))
            } else if quran, c == "و" || c == "ي" {
                // Said: with a vowel of its own, or doubled. After a fatha («يَوْم») it may be written.
                if vowel[i] != nil || doubled.contains(i) { out.append(Sound(c: c)) }
                else if i > 0, vowel[i - 1] == 0x064E, !(i + 1 < letters.count && "اى".contains(letters[i + 1].0)) { out.append(Sound(c: c, may: true)) }
            } else if let f = fold(c) {
                // A bare letter before a doubled one is said into it («عَاهَدتُّم», «الرَّحْمَٰن»).
                if quran, !marked.contains(i), i + 1 < letters.count, doubled.contains(i + 1), letters[i + 1].0 != c {
                    out.append(Sound(c: f, may: true)); continue
                }
                // (Twice is one sound, doubled, unless a long vowel is between, «الظُّنُون»: the model
                // writes that vowel, and not the «ي» of «اللَّيْل».)
                if let l = out.last, l.c == f, !l.may, i > 0 {
                    let b = letters[i - 1].0
                    // (What is between them is written: a long vowel, a hamza, a «و» or «ي» said.)
                    let said = "اىءأإؤئآ".contains(b) || (b == "و" || b == "ي")
                        && (vowel[i - 1] != nil || i > 1 && vowel[i - 2] == (b == "و" ? 0x064F : 0x0650))
                    if !said { continue }
                }
                out.append(Sound(c: f))
            }
            if tan { out.append(Sound(c: "ن", may: true)) }
        }
        if quran, let l = out.last, let li = letters.indices.last, let ns = next?.unicodeScalars {
            // The same between two words («مِن رَّبِّهِمْ»).
            if !l.may, !marked.contains(li), fold(letters[li].0) != nil, ns.prefix(4).contains(where: { $0.value == 0x0651 }) { out[out.count - 1].may = true }
            // A «ن» before «ب» is said «م».
            if l.c == "ن", ns.first(where: { (0x0621...0x064A).contains($0.value) })?.value == 0x0628 { out[out.count - 1].alt = "م" }
        }
        // A last «ن» before a letter that swallows it.
        if let l = out.last, l.c == "ن", !l.may, let n = next?.unicodeScalars.first(where: { (0x0621...0x064A).contains($0.value) }), swallow.contains(Character(n)) {
            out[out.count - 1].may = true
        }
        return out
    }

    /// Word `k`'s sounds, to follow `ref`: a first sound that is the last one before it may be said
    /// as one with it («مِنْ نُورِ»), so it may go unheard.
    private func sounds(of k: Int, after ref: [Sound]) -> [Sound] {
        var s = sounds[k]
        // (The last one said: a tanwin's «ن» goes into a «م» after it, «معلوماً مقسوماً».)
        if let first = s.first, let last = ref.last(where: { !$0.may }), first.c == last.c { s[0].may = true }
        return s
    }

    /// How many sounds of a word must be heard.
    private func weight(_ j: Int) -> Int { sounds[j].filter { !$0.may }.count }

    // MARK: hearing

    /// Letters as the model wrote them, as they come.
    func hear(_ s: String, now: Date = Date()) {
        var any = false
        for c in s {
            // (A letter written twice running is one sound, doubled. With a vowel between, as
            // «الفضلَ والفضيلة» has, they are two.)
            defer { lastWritten = c }
            guard let f = Self.fold(c, quran: quran), c != lastWritten else { continue }
            buf.append(f); any = true
            if opening != nil { opening!.append(f) }
        }
        if any { lastSound = now }
        drain(flush: false)
        if any, findOpening() { drain(flush: false) }
    }

    /// Now and then: what is left after the reader fell silent.
    func tick(now: Date = Date()) {
        if !buf.isEmpty, now.timeIntervalSince(lastSound) >= Self.quiet { drain(flush: true) }
    }

    func finish() { drain(flush: true) }

    /// What stands for a word that is none of the text's.
    static let wrong = Session.unheard
    /// Words left unread, the red one among them, that the reader may go on past.
    static let fill = 2
    /// The words after the reader's place that what is heard is laid against.
    static let window = 14
    /// The words before the reader's place that they may be reading again.
    static let behind = 16
    /// A sound heard that is none of the text's (a word read again, a word added) costs this; a
    /// sound of the text unheard, or heard as another, costs one.
    static let extra = 0.35
    /// What is heard is taken for words before the place, in a du'a or poem of «حفّظني», only when it fits them better by this much.
    static let again = 0.3
    /// Each sound of the text that is heard draws the lining up on by this much: without it, what
    /// follows a word said wrong would sooner be taken for words added.
    static let pull = 0.3
    /// A word is judged once this many sounds after it are heard right.
    static let after = 3

    /// How far another word of the text is looked for: a reader mixes up what stands close together.
    static let mixed = 40

    /// Word `p`, near enough to be taken as read, was heard as another word that stands close by in the text,
    /// sound for sound («النقم» for «النعم»): that word, or nil. (Only a sound said for one unlike it, after a
    /// first sound that is the same: one unheard, a near one or another «و» or «ف» before the word is the engine's slip.)
    private func otherWord(_ p: Int, _ j: Judged) -> String? {
        let own = sounds[p].filter { !$0.may }
        guard let from = j.heardStart, own.count >= 3 else { return nil }
        let h = Array(buf[from..<j.heardEnd])
        guard h.count >= 3 else { return nil }
        // (The «ل» of the article goes unwritten now and then.)
        func bare(_ w: [Character]) -> [Character] { w.first == "ل" && w.count > 3 ? Array(w.dropFirst()) : w }
        let mine = bare(own.map(\.c)), said = bare(h)
        guard mine.count == said.count, mine[0] == said[0], zip(mine, said).contains(where: { Self.differ(Sound(c: $0), $1) >= 1 }) else { return nil }
        for q in max(0, p - Self.mixed)..<min(words.count, p + Self.mixed + 1) where q != p && bare(sounds[q].filter({ !$0.may }).map(\.c)) == said { return words[q].txt }
        return nil
    }

    /// How much of a word must differ for it to be another word.
    private func tooFar(_ err: Double, _ weight: Int) -> Bool {
        switch weight {
        case ...1: return false
        case 2...3: return err >= 1.5
        case 4: return err >= 2
        default: return err >= Double(weight) * (quran ? 0.33 : 0.5)
        }
    }

    private struct Judged { let word: Int; let right: Bool; let done: Bool; let heardStart: Int?; let heardEnd: Int }

    /// The words from `p` on against what is heard: each word reached, whether it was heard right,
    /// whether enough follows it to say so, and where in what is heard it ends.
    private func line(from p: Int, flush: Bool, tie: Double = 0) -> [Judged] {
        var ref: [Sound] = [], own: [Int] = [], list: [Int] = []
        // The words before the place too: the reader may be reading some of them again, from any
        // of them (after a stop, most do).
        for b in max(0, p - Self.behind)..<p where !words[b].opt { for x in sounds(of: b, after: ref) { ref.append(x); own.append(b) } }
        let nb = ref.count
        var k = p
        while k < words.count, list.count < Self.window {
            if !words[k].opt, !sounds[k].isEmpty { list.append(k); for x in sounds(of: k, after: ref) { ref.append(x); own.append(k) } }
            k += 1
        }
        let n = ref.count, m = buf.count
        guard n > 0, m > 0 else { return [] }
        var d = [[Double]](repeating: [Double](repeating: 0, count: m + 1), count: n + 1)
        var bk = [[UInt8]](repeating: [UInt8](repeating: 0, count: m + 1), count: n + 1)
        // (A line rhymes with the one before, «الشريعه» «مَروعه», and the reader is not saying that one again. A short
        // word is too easily found inside another for that.)
        let again = nb > 0 && atOnce && !quran && list.first.map(weight) ?? 0 >= 4 ? Self.again : 0
        d[0][0] = again
        for j in 1...m { d[0][j] = again + Self.extra * Double(j); bk[0][j] = 3 }
        for i in 1...n {
            let del = ref[i - 1].may ? 0.0 : 1.0
            d[i][0] = i < nb ? again : i == nb ? 0 : d[i - 1][0] + del; bk[i][0] = 2
            for j in 1...m {
                let a = d[i - 1][j - 1] + differ(i - 1, ref, own, buf[j - 1]) - (i > nb ? Self.pull : 0)
                let b = d[i - 1][j] + del
                let c = d[i][j - 1] + Self.extra
                if a <= b + tie, a <= c + tie { d[i][j] = a; bk[i][j] = 1 } else if b <= c + tie { d[i][j] = b; bk[i][j] = 2 } else { d[i][j] = c; bk[i][j] = 3 }
            }
        }
        // How far into the text the reader is: where the lining up of all that is heard is cheapest.
        var top = 0
        for i in 1...n where d[i][m] < d[top][m] { top = i }
        // (A last sound that may go unsaid, a tanwin's «ن», is the word's all the same.)
        while top < n, ref[top].may, d[top + 1][m] <= d[top][m] { top += 1 }
        // (Stopped on, a last «ه» is often not written: «مَروعه». With nothing after it, the word would be waited for for ever.)
        if flush, atOnce, top > nb, top < n, ref[top].c == "ه", own[top - 1] == own[top], top + 1 == n || own[top + 1] != own[top] { top += 1 }
        guard top > nb else { return [] }
        var other = [Int: Double](), err = [Int: Double](), end = [Int: Int](), start = [Int: Int](), okAt = [Bool](repeating: false, count: n)
        var i = top, j = m
        var pending = 0.0      // sounds heard that are none of the text's, since the last one that is
        var hits = [Int: Double](), gaps = [Int: [(cost: Double, after: Double)]]()
        while i > nb {
            let w = own[i - 1]
            switch bk[i][j] {
            case 1:
                let c = differ(i - 1, ref, own, buf[j - 1])
                err[w, default: 0] += c; other[w, default: 0] += c
                okAt[i - 1] = c < 1
                // (Sounds added inside a word are that word's; between two words, nobody's.)
                if pending > 0, i < top, own[i] == w {
                    if quran { err[w, default: 0] += pending; other[w, default: 0] += pending } else { gaps[w, default: []].append((pending, hits[w] ?? 0)) }
                }
                pending = 0
                if c < 1 { hits[w, default: 0] += 1 }
                if end[w] == nil { end[w] = j }
                start[w] = j - 1
                i -= 1; j -= 1
            case 2:
                if !ref[i - 1].may { err[w, default: 0] += 1 }
                i -= 1
            default:
                pending += 1; j -= 1
            }
        }
        // (A word begun, then said again whole but for its first sound, «الـ… عليم»: only that sound is wanting.)
        for (w, g) in gaps { for x in g { err[w, default: 0] += x.cost <= 3 && x.after >= 3 && Int(x.after) >= weight(w) - 1 ? min(x.cost, 1) : x.cost } }
        // (The Qur'an judged by this ear alone, «حفّظني»: a word not heard was left out. But the microphone
        // may open a moment into the first word, and then the one after it is heard.)
        func clipped(_ w: Int) -> Bool { given == 0 && w == list.first && list.count > 1 && (hits[list[1]] ?? 0) >= 2 }
        var out: [Judged] = []
        var carried = 0
        for w in list {
            guard let last = own.lastIndex(of: w), last < top else { break }
            let hits = okAt[(last + 1)..<top].filter { $0 }.count
            let e = end[w] ?? carried
            carried = e
            out.append(Judged(word: w, right: !(tooFar(err[w] ?? 0, weight(w)) && (!quran || (other[w] ?? 0) >= 1 || atOnce && !clipped(w))), done: flush || hits >= Self.after, heardStart: start[w], heardEnd: e))
        }
        return out
    }

    /// One more heard sound `h` laid against `ref`: `d[i]` is the least difference between what was
    /// heard so far and the first `i` sounds of `ref` (a sound heard and not in the text costs one).
    private static func step(_ d: inout [Double], _ ref: [Sound], _ h: Character) {
        let prev = d
        d[0] = prev[0] + 1
        for i in 1...ref.count {
            d[i] = min(prev[i - 1] + differ(ref[i - 1], h), prev[i] + 1, d[i - 1] + (ref[i - 1].may ? 0 : 1))
        }
    }

    /// `heard` is, nearly sound for sound, a stretch of the text before word `p`.
    private func readAgain(_ heard: [Character], before p: Int) -> Bool {
        var ref: [Sound] = []
        for k in max(0, p - 40)..<p where !words[k].opt { ref += sounds(of: k, after: ref) }
        guard ref.count >= heard.count else { return false }
        // (All of `heard`, against any stretch of `ref`.)
        var d = [Double](repeating: 0, count: ref.count + 1)
        for h in heard { Self.step(&d, ref, h) }
        return (d.min() ?? 99) <= Double(heard.count) * 0.25
    }

    /// Words given right so far, and whether a beginning elsewhere was looked for.
    private var given = 0
    static let beginSounds = 14
    /// How many sounds the place is looked for with next: more each time it isn't clear yet («سُبْحَانَكَ
    /// يَا…» begins a hundred lines of دعاء المجير), up to `beginLast`. Nil once settled.
    private var beginWith: Int? = PhonemeFeed.beginSounds
    static let beginLast = 38
    /// How many sounds the words read right after a red one must have between them, to go on.
    static let goOnSounds = 7

    /// The one word after `p` whose text what was heard first begins, if it is clear which; `wait` when it
    /// is somewhere after `p`, and more must be heard to know where.
    private func elsewhere(after p: Int, _ count: Int) -> (at: Int?, wait: Bool) {
        let head = Array(buf.prefix(count))
        guard head.count >= 10 else { return (nil, false) }
        var costs: [(cost: Double, at: Int)] = []
        // (Every word of the text is tried: what was heard may as well be words before the place,
        // read again, and then the reader hasn't begun elsewhere.)
        for q in words.indices where !words[q].opt && weight(q) >= 1 {
            var ref: [Sound] = []
            var k = q
            while ref.count < head.count + 3, k < words.count { if !words[k].opt { ref += sounds(of: k, after: ref) }; k += 1 }
            guard ref.count >= head.count - 2 else { continue }
            // (All of `head` against the beginning of `ref`.)
            var d = [Double](repeating: 0, count: ref.count + 1)
            for i in 1...ref.count { d[i] = d[i - 1] + (ref[i - 1].may ? 0 : 1) }
            for h in head { Self.step(&d, ref, h) }
            let c = d[(head.count - 2)...].min() ?? 99
            costs.append((c, q))
        }
        guard let best = costs.min(by: { ($0.cost, -$0.at) < ($1.cost, -$1.at) }) else { return (nil, false) }
        // (The words next to the best place begin nearly the same sounds: they are no other place.)
        let second = costs.filter { abs($0.at - best.at) > 2 }.map(\.cost).min() ?? 99
        guard best.at > p else { return (nil, false) }
        // (A sound or two misheard, and no other place anywhere near it, is clear too.)
        if best.cost <= 1.5 && second - best.cost >= 2 || best.cost <= Double(head.count) * 0.2 && second - best.cost >= 4 { return (best.at, false) }
        return (nil, best.cost <= Double(head.count) * 0.2 && head.count < Self.beginLast)
    }

    /// All that was heard since the reading began, while the place it began at may still be looked for.
    private var opening: [Character]? = []
    private var openingNext = 20
    static let openingLast = 80

    /// Words were marked wrong at the very beginning: the reader may have begun further on, in the middle
    /// of a word even. All that was heard, laid against the whole text, must fit one place and no other.
    private func findOpening() -> Bool {
        guard onFound != nil, !quran, !atOnce, let all = opening, all.count >= openingNext else { return false }
        guard all.count <= Self.openingLast else { opening = nil; return false }
        guard heard.contains(Self.wrong) || held?() == true else { return false }
        openingNext = all.count + 6
        var ref: [Sound] = [], own: [Int] = []
        for k in words.indices where !words[k].opt { for x in sounds(of: k, after: ref) { ref.append(x); own.append(k) } }
        guard ref.count > all.count else { opening = nil; return false }
        // (`from`: the sound of the text each lining up begins at.)
        var d = [Double](repeating: 0, count: ref.count + 1), from = Array(0...ref.count)
        for h in all {
            var up = d[0], upFrom = from[0]
            d[0] += 1
            for i in 1...ref.count {
                let a = up + Self.differ(ref[i - 1], h), b = d[i] + 1, c = d[i - 1] + (ref[i - 1].may ? 0 : 1)
                let f = a <= b && a <= c ? upFrom : b <= c ? from[i] : from[i - 1]
                up = d[i]; upFrom = from[i]
                d[i] = min(a, b, c); from[i] = f
            }
        }
        guard let end = d.indices.min(by: { d[$0] < d[$1] }) else { return false }
        let second = d.indices.filter { abs(from[$0] - from[end]) > 12 }.map { d[$0] }.min() ?? 99
        guard d[end] <= Double(all.count) * 0.25, second - d[end] >= 4 else { return false }
        opening = nil
        // The first word begun there, and what was heard from it on.
        guard let q = own[min(from[end], own.count - 1)...].first(where: { k in own.firstIndex(of: k)! >= from[end] }),
              q > (expected?() ?? 0) + Self.window else { return false }
        let first = own.firstIndex(of: q)!, stretch = Array(ref[first..<min(ref.count, first + all.count + 10)])
        var cut = 0, best = Double.infinity
        for o in 0..<min(12, all.count) {
            var e = [Double](repeating: 0, count: stretch.count + 1)
            for i in 1...stretch.count { e[i] = e[i - 1] + (stretch[i - 1].may ? 0 : 1) }
            for h in all[o...] { Self.step(&e, stretch, h) }
            if let c = e.min(), c < best { best = c; cut = o }
        }
        onFound?(q)
        guard expected?() == q else { return false }
        note("بدأ القارئ من «\(words[q].txt)» (\(q))، عُرف بعد \(all.count) صوتًا")
        beginWith = nil; heard = []; buf = Array(all[cut...])
        return true
    }

    private func drain(flush: Bool) {
        var rounds = 0
        while !buf.isEmpty, rounds < 60 {
            rounds += 1
            if buf.count > 140 { buf.removeFirst(40) }
            let at = min(max(expected?() ?? 0, 0), words.count)
            var p = at
            while p < words.count, words[p].opt || sounds[p].isEmpty { p += 1 }
            guard p < words.count else { buf = []; return }
            let stopped = held?() == true
            // Nothing read yet: the reader may have begun somewhere further on. (Looked for as soon
            // as enough is heard to know where, the waited word's own place among the candidates.)
            if !stopped, given == 0, let n = beginWith, buf.count >= n || flush {
                let found = elsewhere(after: p, n)
                // (Not judged meanwhile: the word waited for is not what was read.)
                if found.wait { if buf.count >= n { beginWith = n + 8 }; return }
                beginWith = nil
                if let q = found.at {
                    onBegin?(q)
                    if expected?() == q { note("بدأ القارئ من «\(words[q].txt)» (\(q))"); continue }
                }
            }
            let got = line(from: p, flush: flush)
            if atOnce, !stopped, flush, got.isEmpty, wentPast(p) {
                note("«\(words[p].txt)» ✗ لم تُقل، سُمع ما بعدها: \(String(buf.prefix(16)))")
                giveUnsounded(at..<p)
                give(Self.wrong)
                if held?() != true { give(Self.wrong) }
                buf = []
                return
            }
            guard var first = got.first, first.word == p, first.done else { return }
            // (After a word with no sound of its own, «يا», a sound heard may be that word's: laid out at the same cost, it is before this one, not in it.)
            if !first.right, !stopped, p > 0, !words[p - 1].opt, sounds[p - 1].isEmpty, let again = line(from: p, flush: flush, tie: 1e-9).first, again.word == p, again.done, again.right { first = again }
            let said = first.right && !quran ? otherWord(p, first) : nil
            if let said { note("«\(words[p].txt)» ✗ سُمعت «\(said)»") }
            if first.right, said == nil {
                note("«\(words[p].txt)» ← \(String(buf[0..<first.heardEnd]))")
                buf.removeFirst(first.heardEnd)
                given += 1
                giveUnsounded(at..<p)
                give(words[p].n)
                if expected?() == p { return }
                continue
            }
            // What was heard in the word's place is words of the text read again: let go.
            let next = got.dropFirst().first { $0.right && $0.heardStart != nil && weight($0.word) >= 2 }
            let cut = next?.heardStart ?? (flush ? buf.count : 0)
            if cut >= 4, readAgain(Array(buf[0..<cut]), before: p) {
                note("أُعيدت قراءته: \(String(buf[0..<cut]))")
                buf.removeFirst(cut)
                continue
            }
            // (Marked wrong, the first word would hold the reader there: not before their place was looked for.)
            if !stopped, given == 0, beginWith != nil, !flush { return }
            if !stopped {
                note("«\(words[p].txt)» ✗ سُمع \(String(buf.prefix(12)))")
                giveUnsounded(at..<p)
                give(Self.wrong)
                // (`Session` marks a word only once another is heard after it, and the reader may have stopped here.)
                if atOnce, held?() != true { give(Self.wrong) }
                guard held?() == true else { buf.removeFirst(min(buf.count, max(1, first.heardEnd))); continue }
                if !lenient { buf = []; return }
                continue
            }
            guard lenient else {
                if saidLater(p, at: at, flush: flush) { continue }
                if buf.count > 60 { buf.removeFirst(20) }
                return
            }
            guard goOn(past: p, got) else { return }
        }
    }

    /// Whether all that was heard is words that come after `p` in the text: `p` was left out.
    private func wentPast(_ p: Int) -> Bool {
        guard buf.count >= 5, !readAgain(buf, before: p) else { return false }
        var ref: [Sound] = []
        for k in p + 1..<min(words.count, p + Self.window) where !words[k].opt { ref += sounds(of: k, after: ref) }
        guard ref.count >= buf.count else { return false }
        var d = [Double](repeating: 0, count: ref.count + 1)
        for h in buf { Self.step(&d, ref, h) }
        return (d.min() ?? 99) <= Double(buf.count) * 0.25
    }

    /// Stopped at `p`, the reader reads on: once two words after it are heard right, with few gone
    /// past unread, `Session` goes on to where they are. Whether it did.
    /// Stopped at a word, the reader read on a little before seeing it, then says the word: it is
    /// looked for after what was heard since. (Before a quiet, it must be the last thing said;
    /// otherwise what follows it must be heard right too.)
    private func saidLater(_ p: Int, at: Int, flush: Bool) -> Bool {
        let whole = buf
        for o in 1..<max(1, whole.count) {
            buf = Array(whole[o...])
            guard let f = line(from: p, flush: flush).first, f.word == p, f.done, f.right, f.heardStart != nil,
                  !flush || f.heardEnd >= buf.count - 1 else { continue }
            note("«\(words[p].txt)» ← \(String(buf[0..<f.heardEnd])) (بعد \(o))")
            buf.removeFirst(f.heardEnd)
            given += 1
            giveUnsounded(at..<p)
            give(words[p].n)
            return true
        }
        buf = whole
        return false
    }

    private func goOn(past p: Int, _ got: [Judged]) -> Bool {
        let rest = got.dropFirst().prefix { $0.done }
        guard let lastRight = rest.last(where: { $0.right }) else { return false }
        let upTo = rest.prefix { $0.word <= lastRight.word }
        let read = Set(upTo.filter { $0.right }.map(\.word))
        // (Two short words, «وأكرم مَن», are found by chance in any line the reader passed on to.)
        guard read.filter({ weight($0) >= 2 }).count >= 2, read.reduce(0, { $0 + weight($1) }) >= Self.goOnSounds,
              upTo.count - read.count + 1 <= Self.fill else { return false }
        // (A word with no sound the model writes, «يا», is taken as read: it must not stay red beside the word that was wrong.)
        onGoOn?(lastRight.word + 1, read.union((p..<lastRight.word).filter { !words[$0].opt && sounds[$0].isEmpty }))
        guard let e = expected?(), e > p else { return false }
        note("مضى القارئ إلى \(e)")
        buf.removeFirst(min(buf.count, lastRight.heardEnd))
        return true
    }

    /// A word with no sound the model writes («يا»: its letters are all long vowels) can't be
    /// heard: it is taken as read when the word after it is judged, or `Session` would wait at it
    /// for ever.
    private func giveUnsounded(_ range: Range<Int>) {
        for k in range where !words[k].opt { give(words[k].n) }
    }

    private func give(_ w: String) {
        if heard.isEmpty { onTaskStart?() }
        heard.append(w)
        note("→ \(w)")
        onWords?(heard, false)
        if heard.count >= Self.taskWords { heard = [] }
    }
}
