import Foundation

/// Turns what Tilawa (an on-device Qur'an recogniser, tilawa.dev) says about the reader into
/// heard words for `Session`, as if a recogniser that never mishears had heard them.
///
/// Tilawa doesn't give words: it says where the reader is (surah, ayah, word of the Uthmani
/// text, from 1) and which words look wrong. A word is taken as read when the reader goes on
/// to the next one; the text of the words there is what `Session` hears. A word Tilawa says
/// was read wrong is heard as a word that is nowhere in the Qur'an, so `Session` stops at it
/// in red, as it does for any wrong word; a passage left out is a jump, which `Session` stops
/// at too. Kept apart from Tilawa itself so it can be checked on the Mac.
final class TilawaFeed {
    struct Ref: Hashable { let surah: Int, ayah: Int, word: Int }

    /// What the reader is heard to say so far in this task; and that a new task begins.
    var onWords: (([String], Bool) -> Void)?
    /// The word of the text `Session` waits for (its `pos`): in a du'a a word is given to it only
    /// in its place. The same words come again and again («التي», «كل شيء»), and `Session`,
    /// which knows words and not places, took «التي» of one line for «التي» of the next.
    var expected: (() -> Int)?
    /// Takes `Session` back to word `p` (`Session.back(to:)`).
    var onBack: ((Int) -> Void)?
    /// The reader began at this word, not at the top of the text (see `beginAnywhere`).
    var onBegin: ((Int) -> Void)?
    /// A du'a, not in strict recitation: a word said wrong is marked and the reader goes on (the
    /// user, 19 Dec 2026). `Session` is told to go on past its red word once the reader has read
    /// on right (`onGoOn`: the word they are at, and the words gone past that were read), and of
    /// a word found wrong only after it was passed (`onMark`), instead of being taken back to it.
    var lenient = false
    var onGoOn: ((Int, Set<Int>) -> Void)?
    var onMark: ((Int) -> Void)?
    /// `Session` is held at a red word.
    var held: (() -> Bool)?
    /// Words read right further on while `Session` was held at its word.
    private var ahead: Set<Int> = []
    /// For each word of `Session`'s text, the group it is in (optional text: the next group).
    private var groupAt: [Int] = []
    var onTaskStart: (() -> Void)?
    private(set) var log: [String] = []

    /// The words of the text, grouped as the Uthmani script writes them (one group for
    /// «يَـٰٓأَيُّهَا», which is «يا أيها»), in order; and where each Uthmani word is.
    private var groups: [[String]] = []
    private var refOf: [Ref] = []
    private var index: [Ref: Int] = [:]
    /// The basmala said before each surah's first ayah.
    private var basmala: [Int: [String]] = [:]

    private var list: [String] = []
    private var cur: Int?
    private var curAt = 0.0
    private var curSaid = false
    private var curSince = Date()
    private var lastSaid: Int?

    /// Tilawa's doubts about words, by its id for each (one id may change its kind).
    private struct Doubt { var at: Int, state: String, kind: String, since: Date }
    private var doubts: [String: Doubt] = [:]
    /// Doubts about a reading the reader has since gone back over: the word is heard again
    /// (Tilawa gives a new id if it is wrong again).
    private var spent: Set<String> = []

    /// The reader went on past words Tilawa didn't follow them through: `prev` is the word they
    /// were on (not yet taken), `from...to` the words gone past. Taken as read unless Tilawa
    /// doubts them; meanwhile what comes after waits.
    private struct Gap {
        var prev: Int?, from: Int, to: Int, since: Date, back = false, credit = 0
        /// In a du'a: the words Tilawa put the reader at further on before it came back into the
        /// gap. Words of the gap that read the same were read (it took them for the like words
        /// there); other words were not: the reader said something else in their place.
        var seen: Set<String> = []
        /// In a du'a: the words of the stretch Tilawa matched the voice to just before it jumped.
        /// The same words in the gap were read: it took them for their copy there («اللهم اغفر
        /// لي الذنوب التي» comes again and again in دعاء كميل).
        var alt: Set<String> = []
    }
    /// Tilawa's latest span (where the run it matched the voice to began, to the word).
    private var span: ClosedRange<Int>?
    private var gap: Gap?
    private var queue: [Int] = []
    /// A du'a or ziyara (not the Qur'an): Tilawa hears these less surely, so a word it doubts
    /// waits (`hold`) until it confirms the doubt, drops it, or `holdWait` passes, and is
    /// wrong only if confirmed; what comes after waits with it. In the Qur'an a doubt is enough.
    private let holdDoubts: Bool
    private var hold: (i: Int, since: Date)?
    static let holdWait = 3.0   // Tilawa confirms a real slip within ~2.8 s (du'a recordings)
    /// Words Tilawa matched the reader's voice to in its latest reading (its span: from where
    /// it follows the reader to where they are), whatever word it reported.
    private var aligned: Set<Int> = []
    /// Tilawa left word `from` for one far word (`at` ms): a word said that isn't here, if it
    /// comes back to the next word («اللهم» said again in دعاء كميل, taken for an «اللهم» elsewhere).
    private var exc: (from: Int, t: Double)?
    static let excWait = 2500.0
    /// The word an added word was said before: the reader stops there until reading it again.
    private var addedStop: Int?
    /// Not in strict recitation: the word an added word was said before, heard as read wrong.
    private var addedRed: Int?
    /// The Qur'an: the word the reader was stopped at as read wrong, until it is read again; where
    /// Tilawa's span began then; and how often they came back in just after it since.
    private var red: Int?
    private var redSpan: Int?
    /// The Qur'an: where the run Tilawa last matched the voice to began.
    private var run: Int?
    private var redTries = 0
    /// The Qur'an: when each word was taken as read right (while `Session` waited for it).
    private var passed: [Int: Date] = [:]
    /// The time of the event being handled.
    private var clock = Date()
    /// Words of the basmala already heard (Tilawa hears it as al-Fatiha's first ayah).
    private var basmalaSaid = 0
    /// Nothing was heard yet in this run (Tilawa takes a while to find the reader).
    private var fresh = true
    /// Tilawa has been sure once of where the reader is.
    private var found = false
    private let stopped: Bool
    /// The reader starts at the top of the text, with nothing read of it yet.
    private let top: Bool
    /// A doubt that lasts this long (s) about a word just passed is taken: Tilawa raises it a
    /// moment after the reader goes on, and drops the ones raised by mistake at once.
    static let lateWait = 0.4
    /// Words a second the reader may have read before Tilawa found them, at the start.
    static let startPace = 3.0
    /// In a du'a, at most so many words of a gap that Tilawa matched to nothing are taken as read.
    static let duaFill = 2
    /// So short a stay on a word (audio ms) before a jump is Tilawa passing through it.
    static let brief = 300.0

    static let wrong = Session.unheard
    static let taskLength = 30
    /// A word the reader stayed on this long (audio ms) before going back was read.
    static let dwell = 350.0
    /// The last word before a pause is taken as read once the reader has stayed on it this long.
    static let idle = 1.2
    /// How long to wait for a doubt about words gone past, and for it to be settled.
    static let gapWait = 1.5, doubtWait = 10.0
    /// At most so many words Tilawa didn't follow are taken as read (more is a passage left out).
    static let gapFill = 3

    /// `refs`: for each line of the text, its surah and ayah (ayah 0 for a basmala).
    /// `from`: the word of `words` the reader starts at.
    /// `stopped`: the reader is stopped at that word (read wrong, or words left out before it).
    init(words: [Word], refs: [(surah: Int, ayah: Int)], from: Int = 0, stopped: Bool = false) {
        holdDoubts = refs.contains { $0.surah > 114 }
        self.stopped = stopped
        top = from == 0 && !stopped
        var lineGroups: [Int: [[String]]] = [:]
        var groupOfWord: [Int: (seg: Int, k: Int)] = [:]
        var wordsOfGroup: [Int: [Int: [Int]]] = [:]
        for (wi, word) in words.enumerated() {
            // Optional [ ] text isn't in Tilawa's text (TilawaText): never said, so `Session` passes it.
            if word.opt { continue }
            if word.glue, var g = lineGroups[word.seg], !g.isEmpty {
                g[g.count - 1].append(word.txt); lineGroups[word.seg] = g
            } else {
                lineGroups[word.seg, default: []].append([word.txt])
            }
            groupOfWord[wi] = (word.seg, lineGroups[word.seg]!.count - 1)
            wordsOfGroup[word.seg, default: [:]][lineGroups[word.seg]!.count - 1, default: []].append(wi)
        }
        var start: Int?
        var groupOf: [Int: Int] = [:]
        let s0 = groupOfWord[from] ?? words.indices.dropFirst(from).lazy.compactMap { groupOfWord[$0] }.first
        for seg in lineGroups.keys.sorted() where seg < refs.count {
            let r = refs[seg]
            for (k, g) in lineGroups[seg]!.enumerated() {
                if r.ayah == 0 { basmala[r.surah, default: []] += g; continue }
                let ref = Ref(surah: r.surah, ayah: r.ayah, word: k + 1)
                if start == nil, let s = s0, s.seg < seg || (s.seg == seg && s.k <= k) { start = groups.count }
                index[ref] = groups.count
                for wi in wordsOfGroup[seg]?[k] ?? [] { groupOf[wi] = groups.count }
                groups.append(g); refOf.append(ref)
            }
        }
        // A word with no group of its own (optional text, a basmala): the next group.
        var next = groups.count
        groupAt = Array(repeating: next, count: words.count + 1)
        for wi in words.indices.reversed() {
            if let g = groupOf[wi] { next = g }
            groupAt[wi] = groupOf[wi] ?? next
        }
        // Where the reader starts, as if they had just finished the word before it.
        cur = (start ?? 0) - 1; curSaid = true
    }

    /// Something of this run was heard.
    var begun: Bool { !fresh }

    /// Tilawa puts the reader at or past the word `Session` waits for (not on words before it,
    /// which is reading them again).
    func atOrPast(_ r: Ref) -> Bool {
        guard let i = at(r), let e = expected?(), e >= 0, e < groupAt.count else { return false }
        return i >= groupAt[e]
    }

    /// The surah the reader is in (to start Tilawa again on the next one, in a juz').
    var surah: Int? { cur.flatMap { $0 >= 0 && $0 < refOf.count ? refOf[$0].surah : nil } }

    /// Where the word is in the text: Tilawa's word number past the end of an ayah (an
    /// ayah it splits into more words than the mushaf) is its last word.
    private func at(_ r: Ref) -> Int? {
        if let i = index[r] { return i }
        var k = r.word
        while k > 1 { k -= 1; if let i = index[Ref(surah: r.surah, ayah: r.ayah, word: k)] { return i } }
        return nil
    }

    /// `start`: where Tilawa's span begins (the first word it matched the voice to in this run).
    func position(_ r: Ref, start: Ref? = nil, locked: Bool, timeMs: Double, now: Date = Date()) {
        clock = now
        defer { settle(now) }
        guard locked else { basmalaHint(r); startHint(r, timeMs); return }
        found = true
        guard let i = at(r) else { return }
        let s0 = holdDoubts ? start.flatMap(at).map { min($0, i) } : nil
        // (The Qur'an: where the run Tilawa matched the voice to began.)
        let sp = holdDoubts ? nil : start.flatMap(at).map { min($0, i) }
        // The reader says the word they were stopped at again, without having left it: Tilawa
        // begins a new run at it. Heard again once they go on, or stay.
        // (`rs`: where the run began, in the Qur'an or a du'a.)
        let rs = sp ?? s0
        defer { if rs != nil { run = rs } }
        if i == cur, i == red, curSaid, let rs, rs == i, redSpan != i {
            redSpan = i
            reread(from: i)
            curSaid = false; curAt = timeMs; curSince = now
        }
        if let c = cur, i < c { aligned = aligned.filter { $0 < (s0 ?? i) } }
        if let s = s0 { for k in s...i { aligned.insert(k) } } else { aligned.insert(i) }
        beginAnywhere(i, sp ?? s0, timeMs)
        let before = span
        span = (s0 ?? i)...i
        let alt = Set((before.map { Array($0) } ?? []).map { Self.key(groups[$0]) })
        guard i != cur else { return }
        if holdDoubts, let c = cur, c >= 0 {
            if let x = exc, i - x.from >= 1, i - x.from <= 2, timeMs - x.t <= Self.excWait,
               Self.key(groups[c]) != Self.key(groups[x.from + 1]) {
                exc = nil
                addedAt(x.from, back: i, timeMs: timeMs, now: now)
                return
            }
            let far = refOf[i].ayah != refOf[c].ayah || abs(i - c) > 3
            if far && s0 == i { if exc == nil { exc = (c, timeMs) } } else { exc = nil }
        }
        if let x = addedStop, let c = cur, i < c, (s0 ?? i) <= x { addedStop = nil }
        if let c = cur {
            if i == c + 1 {
                // (Stopped at the word and went on: read again only if Tilawa's run takes it in.)
                if curSaid, c == red, let rs, rs <= c, rs != redSpan { reread(from: c); curSaid = false }
                if !curSaid { say(c) }
            } else if i > c + 1 {
                // Gone on past words: settled once Tilawa has had time to doubt them.
                // (Words read again, still waiting, were read: they come first.)
                if holdDoubts, let g = gap, g.back {
                    gap = nil
                    let wait = queue; queue = []
                    for k in g.from...g.to { say(k) }
                    for k in wait.sorted() { say(k) }
                }
                if var g = gap {
                    if !curSaid { say(c) }   // the word read inside the gap (waits with it)
                    g.to = max(g.to, i - 1); gap = g
                } else {
                    // (In a du'a a word Tilawa was on only for a moment before it jumped is one of
                    // the words gone past: it passed through it on the way to like words further on.)
                    if holdDoubts, !curSaid, c >= 0, timeMs - curAt < Self.brief {
                        gap = Gap(prev: nil, from: c, to: i - 1, since: now, alt: alt.subtracting([Self.key(groups[c])])); aligned.remove(c)
                    } else if holdDoubts {
                        // (The word it stayed on was read: shown now, not after the jump is judged.)
                        if !curSaid, c >= 0 { say(c) }
                        gap = Gap(prev: nil, from: c + 1, to: i - 1, since: now, alt: alt)
                    } else {
                        // (The first words of a run were read while Tilawa was finding the reader.)
                        // (Not when they are stopped at a word: that one they must be heard to read.)
                        let found = fresh && !stopped ? Int(timeMs / 1000 * Self.startPace) : 0
                        gap = Gap(prev: curSaid || c < 0 ? nil : c, from: c + 1, to: i - 1, since: now, credit: found)
                    }
                }
                note("قفز من \(c >= 0 ? "\(refOf[c].ayah):\(refOf[c].word)" : "البداية") إلى \(r.ayah):\(r.word)")
            } else if var g = gap, !g.back, i >= g.from, i <= g.to + 1 {
                // Back into words it had jumped past: the jump was Tilawa's passing guess (to like
                // words further on). What it heard there stood for words of the gap, which may be
                // more than a few by that many.
                let farWords = queue.filter { $0 >= i } + (curSaid ? [] : [c])
                for k in farWords { g.seen.insert(Self.key(groups[k])) }
                queue.removeAll { $0 >= i }
                g.to = i - 1; g.credit += farWords.count; gap = g
                for (id, d) in doubts where d.at >= i { doubts[id] = nil }
                note("عودة من قفزة إلى \(r.ayah):\(r.word)")
            } else {
                // Went back to read again: the word they were on was read; and Tilawa may come
                // back in at the second word of the ayah or later («ما ودعك» heard from «ودعك»),
                // so the words before it in that ayah are taken as read too, unless doubted.
                if !curSaid, timeMs - curAt >= Self.dwell { say(c) }
                // Doubts about the words read again are for the earlier reading of them: back
                // before the word, or back to it after staying past it a while (not Tilawa
                // wavering between two words).
                // Tilawa's span says where the reading again began, which may be a few words before
                // the word it reports (after a stop the reader goes back and reads on, and the word
                // they stopped at may never be reported).
                let r0 = refOf[i]
                let first = index[Ref(surah: r0.surah, ayah: r0.ayah, word: 1)] ?? i
                var from = min(s0 ?? sp ?? i, max(first, i - Self.gapFill))
                // (Stopped at this word and saying it alone: nothing before it was read again, and
                // it is taken once they stay on it, without waiting for a word after it, which at
                // the end of an ayah may not come.)
                if red == i, rs == i { from = i }
                let deliberate = timeMs - curAt >= 1000
                // The Qur'an, stopped at a word: back to it or before it is reading it again, and
                // Tilawa's doubts from there on are for the earlier reading (it never takes back
                // one it was sure of). Back in just after it: the word itself wasn't heard, so it
                // stays, the first time (said wrong again, Tilawa matches nothing to it).
                let again = red != nil && from <= red!
                if let x = red, from <= x, x < i, (rs ?? i) > x {
                    redTries += 1
                    if redTries < 2 { from = x + 1 }
                }
                if again, from <= red! { reread(from: from) }
                // (A du'a, the reader not stopped at a word: Tilawa goes back for a moment to like
                // words on a guess («سبحان الله الملك» comes twice in a line) and returns. A doubt it
                // has just raised about a word said wrong is not for an earlier reading: it stands,
                // and takes the reader back if Tilawa becomes sure of it.)
                let free = holdDoubts && red == nil && addedStop == nil && held?() != true
                for (id, d) in doubts where d.at > i || (d.at == i && c > i && deliberate)
                    || (holdDoubts && d.at >= from && d.at < i && now.timeIntervalSince(d.since) > Self.gapWait) {
                    if free, d.kind == "wrong_word", d.state == "suspected", now.timeIntervalSince(d.since) < Self.holdWait { continue }
                    doubts[id] = nil; spent.insert(id)
                    note("قراءة جديدة لـ \(refOf[d.at].ayah):\(refOf[d.at].word)")
                }
                // (A back-gap still waiting was Tilawa's passing guess: this one replaces it.)
                if gap?.back == true { queue.removeAll { $0 >= i }; gap = nil }
                // Back before words it had jumped to and not yet settled: that jump was its passing
                // guess, or the reader went back to read them again. What came before stands.
                if holdDoubts, let g = gap, !g.back, i < g.from {
                    let wait = queue.filter { $0 < i }; queue = []; gap = nil
                    if let p = g.prev, p < i { say(p) }
                    for k in wait.sorted() { say(k) }
                }
                if from < i, gap == nil {
                    if lastSaid != i - 1 { gap = Gap(prev: nil, from: from, to: i - 1, since: now, back: true, credit: i - from) }
                    note("رجوع إلى \(r0.ayah):\(r0.word)")
                }
            }
        }
        cur = i; curAt = timeMs; curSaid = false; curSince = now; fresh = false
    }

    /// Nothing read yet: the reader begins at any ayah (or line of a du'a), and Tilawa finds them there.
    /// `Session` is taken to the start of that ayah (to where Tilawa's run began, if that is
    /// well into the ayah); the words before stay hidden and aren't counted. Not when they may
    /// have read from the top while Tilawa was finding them, and never once a word was read:
    /// going on past words then is leaving them out.
    private func beginAnywhere(_ i: Int, _ sp: Int?, _ timeMs: Double) {
        guard top, fresh, cur == -1, expected?() == basmalaSaid else { return }
        let s = sp ?? i
        let first = index[Ref(surah: refOf[s].surah, ayah: refOf[s].ayah, word: 1)] ?? s
        let to = s - first <= Self.gapFill ? first : s
        guard to > Int(timeMs / 1000 * Self.startPace) + Self.gapFill, let w = groupAt.firstIndex(of: to) else { return }
        onBegin?(w)
        guard expected?() == w else { return }
        note("بدء القراءة من \(refOf[to].ayah):\(refOf[to].word)")
        cur = to - 1; curSaid = true
        onTaskStart?()
    }

    /// The reader reads again from word `i`, having been stopped at a word from there on:
    /// what Tilawa doubted there was the earlier reading.
    private func reread(from i: Int) {
        for (id, d) in doubts where d.at >= i {
            doubts[id] = nil; spent.insert(id)
            note("قراءة جديدة لـ \(refOf[d.at].ayah):\(refOf[d.at].word)")
        }
        if let x = addedStop, x >= i { addedStop = nil }
    }

    /// A du'a, at its start: Tilawa isn't sure yet where the reader is (the opening words,
    /// «بسم الله الرحمن الرحيم», are in many texts), but one of the places it weighs is the
    /// next words here. Taken as read, so the first words show as they are said and not seven
    /// seconds later.
    private func startHint(_ r: Ref, _ timeMs: Double) {
        // (Until Tilawa is sure where the reader is: the words it weighs one after another, not the
        // first alone: «بسم» was taken, then it found the reader at the seventh word, and the five
        // between were words left out.)
        guard holdDoubts, !found, !stopped, let c = cur, let i = at(r), i > c, i - c <= 3 else { return }
        note("البداية: \(r.ayah):\(r.word)")
        for k in (c + 1)...i { say(k) }
        cur = i; curSaid = true; curAt = timeMs
    }

    /// The basmala, heard word by word before the surah's first ayah (not once that is reached).
    private func basmalaHint(_ r: Ref) {
        guard !holdDoubts, fresh, r.surah == 1, r.ayah == 1, let c = cur, c + 1 < refOf.count else { return }
        let n = refOf[c + 1]
        // (Only while `Session` waits for the basmala's next word.)
        guard n.ayah == 1, n.word == 1, let b = basmala[n.surah], expected?() == basmalaSaid else { return }
        let k = min(r.word, b.count)
        if k > basmalaSaid { note("البسملة: \(k)"); push(Array(b[basmalaSaid..<k])); basmalaSaid = k }
    }

    /// The Qur'an: takes `Session` back to word `i`, passed a moment ago, and stops it there.
    private func stopBack(_ i: Int, _ why: String) -> Bool {
        guard let e = expected?(), e > 0, e <= groupAt.count, let w = groupAt.firstIndex(of: i), w < e, e - w <= 12 else { return false }
        if lenient {
            note("\(why) (يبقى أحمر): \(groups[i].joined(separator: " "))")
            for k in groupAt.indices where groupAt[k] == i && k < e { onMark?(k) }
            return true
        }
        onBack?(w)
        guard expected?() == w else { return false }
        note("\(why): \(groups[i].joined(separator: " "))")
        // (Words that waited to be said came after it.)
        queue.removeAll { $0 >= i }
        if let g = gap, g.from >= i { gap = nil }
        addedStop = i; red = i; redSpan = run; redTries = 0
        push([Self.wrong])
        return true
    }

    /// The Qur'an: word `w` of the text, passed a moment ago, was read as another word (Apple's
    /// recogniser heard it so: `SecondEar`). Returns whether the reader was taken back to it.
    func wrong(word w: Int, by: String = "آبل سمعها كلمة أخرى") -> Bool {
        guard !holdDoubts, w >= 0, w < groupAt.count else { return false }
        let i = groupAt[w]
        guard stopBack(i, by) else { return false }
        for (id, d) in doubts where d.at >= i { doubts[id] = nil; spent.insert(id) }
        return true
    }

    /// state: suspected, confirmed, resolved, uncertain.
    /// `expected`, `observed`: the sounds Tilawa looked for at the word and the ones it heard.
    func checker(id: String, _ r: Ref, state: String, kind: String, expected said: String? = nil, observed: String? = nil, now: Date = Date()) {
        clock = now
        defer { settle(now) }
        guard let i = at(r), !spent.contains(id) else { return }
        // The same word, read on into the next one or stopped on: no slip.
        if !holdDoubts, kind == "wrong_word", let said, let observed, Self.sameSaid(said, observed) { doubts[id] = nil; return }
        // (Before Tilawa has found the reader it doubts the surah's first word, hearing the
        // basmala or the isti'adha against it.)
        if !holdDoubts, fresh, doubts[id] == nil { spent.insert(id); return }
        let old = doubts[id]
        doubts[id] = Doubt(at: i, state: state, kind: kind, since: old?.since ?? now)
        if old?.state != state || old?.kind != kind { note("شك عند \(r.ayah):\(r.word): \(kind) \(state)") }
        // A word said before word i that isn't in the du'a («اللهم» before «يا أبا عبد الله»):
        // Tilawa is sure of it only after the reader went on. Back to the word, and stop there.
        if holdDoubts, kind == "added_word", state == "confirmed", old?.state != "confirmed",
           let e = expected?(), e > 0, e <= groupAt.count, let w = groupAt.firstIndex(of: i), w < e, e - w <= 12 {
            note("كلمة زائدة قبل \(groups[i].joined(separator: " "))")
            if lenient {
                onMark?(w)
            } else {
                onBack?(w)
                addedStop = i
                push([Self.wrong])
            }
        }
        // The Qur'an: Tilawa is sure that a word was said wrong («يشاء» for «يريد») or left out
        // only two to four seconds later, when the reader is words past it. Back to the word,
        // and stop there until it is read again. (It is rarely sure of one read right: twice
        // in 53 whole recitations.)
        // (A du'a: only what it is sure of; it doubts words read right there more often.)
        if kind == "wrong_word" && (state == "confirmed" || !holdDoubts && state == "uncertain") || kind == "omitted_word" && state == "confirmed", old?.state != state,
           stopBack(i, "خطأ مؤكد بعد المضي") {
            doubts[id] = nil; spent.insert(id)
        }
    }

    /// A word said after word `c` that isn't in the text: the words up to `c` were read, then
    /// `Session` stops at the next word. Tilawa came back at `i`.
    private func addedAt(_ c: Int, back i: Int, timeMs: Double, now: Date) {
        note("كلمة زائدة بعد \(groups[c].joined(separator: " "))")
        if let g = gap, !g.back, g.from > c { gap = nil }
        let wait = queue.filter { $0 <= c }.sorted(); queue = []
        if (lastSaid ?? -1) < c && hold?.i != c && !wait.contains(c) { say(c) }
        for k in wait { say(k) }
        // (Not in strict recitation: the word after the added one is red, and the reader goes on.)
        if lenient { addedRed = c + 1 } else { addedStop = c + 1 }
        say(c + 1)
        cur = i; curAt = timeMs; curSaid = i == c + 1; curSince = now
        aligned.insert(i)
    }

    /// Called every fraction of a second: the word the reader stopped on, before a pause.
    func tick(now: Date = Date()) {
        clock = now
        settle(now)
        guard gap == nil, let c = cur, c >= 0, !curSaid, now.timeIntervalSince(curSince) >= Self.idle else { return }
        say(c)
    }

    /// The end of the recital: the word the reader was on.
    func finish() {
        settle(.distantFuture)
        release(.distantFuture, force: true)
        if let c = cur, c >= 0, !curSaid { say(c) }
    }

    /// (The Qur'an: «uncertain» too. Asked to decide at the next word, Tilawa ends most real
    /// slips so, «الأمر» for «المصير», and few words read right: three in 34 minutes.)
    private func open(_ d: Doubt) -> Bool {
        d.state == "suspected" || d.state == "confirmed" || (!holdDoubts && d.state == "uncertain" && d.kind == "wrong_word")
    }
    private func wrong(_ i: Int) -> Bool {
        doubts.values.contains { $0.at == i && open($0) && ($0.kind == "wrong_word" || $0.kind == "omitted_word") }
    }

    private func settle(_ now: Date) {
        release(now)
        // The Qur'an: Tilawa doubts a word a moment after the reader went on from it (and is sure
        // two or three seconds later). Back to it now, while they are a word or two past.
        // (Not in a du'a: it doubts words read right there too often, a word "left out" above
        // all; there only what it is sure of takes the reader back, seconds later.)
        if !holdDoubts, let d = doubts.values.filter({
            $0.state == "suspected" && ($0.kind == "wrong_word" || $0.kind == "omitted_word")
                && now.timeIntervalSince($0.since) >= Self.lateWait && passed[$0.at] != nil
        }).min(by: { $0.at < $1.at }) {
            passed[d.at] = nil
            _ = stopBack(d.at, "خطأ بعد المضي")
        }
        guard let g = gap else { return }
        let lo = g.prev ?? g.from
        // Doubts about these words; and a passage left out that Tilawa raised as the reader
        // jumped, wherever it puts it (in like verses it may put it at the like one before).
        // (In a du'a only doubts at these words, and only confirmed ones: Tilawa raises passages
        // left out elsewhere, around optional text it doesn't have.)
        let near = doubts.values.filter {
            $0.kind != "added_word" && ($0.at >= lo && $0.at <= g.to + 1
                || !holdDoubts && $0.kind == "skipped_passage" && $0.since.timeIntervalSince(g.since) > -1)
        }
        let waited = now.timeIntervalSince(g.since)
        // In a du'a a jump is taken only once the reader goes on from where it lands (or stays
        // there): Tilawa jumps to like words on a guess and comes back.
        if holdDoubts, !g.back, let c = cur, c < g.to + 3, waited < Self.holdWait { return }
        let left: Bool
        if near.contains(where: { open($0) && ($0.state == "confirmed" || !holdDoubts && $0.kind == "skipped_passage") }) {
            guard waited >= Self.gapWait else { return }
            left = true
        } else if near.contains(where: { $0.state == "suspected" }) {
            // (In a du'a an unconfirmed doubt doesn't make words left out: they are held instead.)
            guard waited >= (holdDoubts ? Self.holdWait : Self.doubtWait) else { return }
            left = !holdDoubts
        } else {
            guard waited >= Self.gapWait else { return }
            left = false
        }
        gap = nil
        var wait = queue; queue = []
        // Words that waited from before the jump come first, in their order.
        let first = g.prev ?? g.from
        for k in wait.filter({ $0 < first }).sorted() { say(k) }
        wait.removeAll { $0 < first }
        // The word the reader was on before the jump was read, unless Tilawa doubts it.
        if let p = g.prev, !(left && near.contains(where: { $0.at == p && open($0) })) { say(p) }
        // The words gone past only when few and none doubted. A gap that grew with a second jump
        // holds words read between the two (waiting): each stretch of words not read is judged
        // apart, and all are said in order.
        if left { note("تُرك ما بعد الكلمة \(g.from)") }
        var said = Set<Int>()
        if g.from <= g.to {
            var i = g.from
            while i <= g.to {
                if wait.contains(i) { say(i); said.insert(i); i += 1; continue }
                var j = i
                while j + 1 <= g.to && !wait.contains(j + 1) { j += 1 }
                if left {
                } else if holdDoubts && !g.back {
                    // A du'a: words Tilawa matched the voice to, or took for like words further on,
                    // were read; of the rest at most `duaFill`. Past that the reader said something
                    // else, or left words out: what was read up to there, then `Session` stops.
                    // (Words before the one `Session` waits for were read already: going over them
                    // again, or not, changes nothing.)
                    let wanted = expected.map { groupAt[min(max($0(), 0), groupAt.count - 1)] } ?? i
                    let lo = max(i, wanted)   // (all of them before it: none to judge)
                    let open = (lo <= j ? Array(lo...j) : []).filter { !aligned.contains($0) && !g.seen.contains(Self.key(groups[$0])) }
                    // (Words read as their copy: then every word must be one, none left over.)
                    let viaAlt = open.contains { g.alt.contains(Self.key(groups[$0])) }
                    let unmatched = open.filter { !g.alt.contains(Self.key(groups[$0])) }
                    // Words Tilawa heard further on, none of them any of these: the reader said them
                    // in place of these, so a word of these not matched was said otherwise, not lost.
                    // (If some are, Tilawa took the reader's words for like words there and lost them.)
                    let keys = Set((g.from...g.to).map { Self.key(groups[$0]) })
                    let said = !g.seen.isEmpty && g.seen.isDisjoint(with: keys)
                    if unmatched.isEmpty || (!said && !viaAlt && unmatched.count <= Self.duaFill) {
                        for k in i...j { say(k) }
                    } else {
                        for k in i..<unmatched[0] { say(k) }
                        note("لم يُقرأ ما بعد الكلمة \(unmatched[0])")
                    }
                } else if j - i + 1 <= Self.gapFill + g.credit { for k in i...j { say(k) } }
                i = j + 1
            }
        }
        for i in wait where !said.contains(i) { say(i) }
    }

    private func say(_ i: Int) {
        if i == cur { curSaid = true }
        if gap != nil || hold != nil { if !queue.contains(i) && hold?.i != i { queue.append(i) }; return }
        if holdDoubts, doubted(i) { hold = (i, Date.distantPast); holdStart = true; return }
        emit(i, wrong: wrong(i))
    }

    private var holdStart = false
    /// (A word said before the word, «اللهم» before «يا أبا عبد الله», is a doubt about it too.)
    private func doubted(_ i: Int) -> Bool {
        doubts.values.contains { $0.at == i && $0.state == "suspected" && ($0.kind == "wrong_word" || $0.kind == "omitted_word" || $0.kind == "added_word") }
    }
    private func confirmed(_ i: Int) -> Bool {
        doubts.values.contains { $0.at == i && $0.state == "confirmed" && ($0.kind == "wrong_word" || $0.kind == "omitted_word" || $0.kind == "added_word") }
    }
    /// A word added before word `i` that Tilawa still holds to after a while (it drops the ones
    /// it raised by mistake within a moment): read wrong, though it never confirms it.
    private func addedStill(_ i: Int, _ now: Date) -> Bool {
        doubts.values.contains { $0.at == i && $0.state == "suspected" && $0.kind == "added_word" && now.timeIntervalSince($0.since) >= Self.addedWait }
    }
    static let addedWait = 1.5

    /// The held word, once its doubt is settled or has waited long enough; then what waited.
    private func release(_ now: Date, force: Bool = false) {
        guard var h = hold else { return }
        if holdStart { h.since = now; hold = h; holdStart = false }
        let bad = confirmed(h.i) || ((force || now.timeIntervalSince(min(doubts.values.filter { $0.at == h.i }.map(\.since).min() ?? h.since, h.since)) >= Self.holdWait) && addedStill(h.i, now))
        // (Waited from when Tilawa raised the doubt: words doubted one after another don't wait in turn.)
        let raised = doubts.values.filter { $0.at == h.i }.map(\.since).min() ?? h.since
        guard force || bad || !doubted(h.i) || now.timeIntervalSince(min(raised, h.since)) >= Self.holdWait else { return }
        hold = nil
        if !bad { note("شك لم يتأكد: \(groups[h.i].joined(separator: " "))") }
        emit(h.i, wrong: bad)
        let wait = queue; queue = []
        for k in wait.sorted() { say(k) }
    }

    static var debug = false
    private func emit(_ i: Int, wrong isWrong: Bool) {
        let r = refOf[i]
        if Self.debug { note("emit \(r.ayah):\(r.word)\(isWrong ? " ✗" : "") pos→\(expected?() ?? -1)") }
        // The reader started the surah: the basmala was said before its first ayah.
        if r.ayah == 1, r.word == 1, lastSaid != i, let b = basmala[r.surah] { push(Array(b.dropFirst(basmalaSaid))); basmalaSaid = 0 }
        lastSaid = i; fresh = false
        if let x = addedStop, i >= x { push([Self.wrong]); return }
        var isWrong = isWrong
        if addedRed == i { addedRed = nil; isWrong = true }
        if holdDoubts, let e = expected?(), e >= 0, e < groupAt.count, groupAt[e] != i {
            let at = groupAt[e]
            // Not the word `Session` waits for: before it, words read again (nothing for
            // `Session`); after it, the reader is somewhere else (it stops at its word).
            guard i > at else { return }
            // Not in strict recitation: held at a red word, the reader has read on right. Once two
            // words are read after it, with at most `duaFill` gone past unread (the red one
            // among them), `Session` goes on to where they are; more is a passage left out.
            if lenient {
                ahead = ahead.filter { $0 > at }
                if !isWrong { ahead.insert(i) }
                let unread = (at..<i).filter { !ahead.contains($0) }.count
                if !isWrong, held?() == true, unread <= Self.duaFill, ahead.count >= 2,
                   let w = groupAt.firstIndex(of: i) {
                    let read = Set(groupAt.indices.filter { groupAt[$0] > at && groupAt[$0] < i && ahead.contains(groupAt[$0]) })
                    onGoOn?(w, read)
                    if expected?() == w {
                        note("مضى القارئ بعد الأحمر إلى \(r.ayah):\(r.word)")
                        ahead = []; red = nil
                        push(groups[i])
                        return
                    }
                }
            }
            push([Self.wrong])
        } else if isWrong {
            note("سُمعت خطأً: \(groups[i].joined(separator: " "))")
            red = i; redSpan = run; redTries = 0
            push([Self.wrong])
        } else {
            if !holdDoubts, let e = expected?(), e < groupAt.count, groupAt[e] == i { passed[i] = clock }
            if red == i { red = nil }
            // The Qur'an: a word before the one `Session` waits for, read again, and written the
            // same as it («على الله» said again while held at «وكان الله»): `Session` goes by the
            // letters and would take it for its word. It is not that word: nothing for `Session`.
            if !holdDoubts, let e = expected?(), e >= 0, e < groupAt.count, i < groupAt[e], groupAt[e] < groups.count,
               groups[i].map({ AR.norm($0) }) == groups[groupAt[e]].map({ AR.norm($0) }) { return }
            push(groups[i])
        }
    }

    private func push(_ words: [String]) {
        if list.count + words.count > Self.taskLength {
            onWords?(list, true)
            list = []
            onTaskStart?()
        }
        list += words
        onWords?(list, false)
    }

    private func note(_ s: String) { log.append(s) }

    /// Tilawa's sounds for a word without their vowels (its letters, a doubled one once).
    private static func letters(_ p: String) -> [Character] {
        var out: [Character] = []
        for ch in p where !"aiuAIU".contains(ch) {
            let c: Character = ch == "ں" ? "ن" : ch
            if out.last != c { out.append(c) }
        }
        return out
    }

    /// The sounds heard are the word's own, as it is read on into the next word or stopped on:
    /// «خَاشِعَةٌ» is «خاشعه» stopped on and «خاشعتن» read on; Tilawa doubts one for the other.
    static func sameSaid(_ expected: String, _ observed: String) -> Bool {
        var a = letters(expected), b = letters(observed)
        if a.last == "ه" { a[a.count - 1] = "ت" }
        if b.last == "ه" { b[b.count - 1] = "ت" }
        if a == b { return true }
        if b.count == a.count + 1, b.last == "ن", Array(b.dropLast()) == a { return true }
        if a.count == b.count + 1, a.last == "ن", Array(a.dropLast()) == b { return true }
        return false
    }

    /// A word as compared with the like words Tilawa took it for: letters only, without «و» or «ف» before it.
    private static func key(_ g: [String]) -> String {
        var k = AR.norm(g.joined())
        if k.count > 3, let f = k.first, f == "و" || f == "ف" { k.removeFirst() }
        return k
    }
}
