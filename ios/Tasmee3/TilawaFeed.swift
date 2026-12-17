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
    private struct Gap { var prev: Int?, from: Int, to: Int, since: Date, back = false, credit = 0 }
    private var gap: Gap?
    private var queue: [Int] = []
    /// A du'a or ziyara (not the Qur'an): Tilawa hears these less surely, so a word it doubts
    /// waits (`hold`) until it confirms the doubt, drops it, or `holdWait` passes, and is
    /// wrong only if confirmed; what comes after waits with it. In the Qur'an a doubt is enough.
    private let holdDoubts: Bool
    private var hold: (i: Int, since: Date)?
    static let holdWait = 4.0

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
    init(words: [Word], refs: [(surah: Int, ayah: Int)], from: Int = 0) {
        holdDoubts = refs.contains { $0.surah > 114 }
        var lineGroups: [Int: [[String]]] = [:]
        var groupOfWord: [Int: (seg: Int, k: Int)] = [:]
        for (wi, word) in words.enumerated() {
            // Optional [ ] text isn't in Tilawa's text (TilawaText): never said, so `Session` passes it.
            if word.opt { continue }
            if word.glue, var g = lineGroups[word.seg], !g.isEmpty {
                g[g.count - 1].append(word.txt); lineGroups[word.seg] = g
            } else {
                lineGroups[word.seg, default: []].append([word.txt])
            }
            groupOfWord[wi] = (word.seg, lineGroups[word.seg]!.count - 1)
        }
        var start: Int?
        let s0 = groupOfWord[from] ?? words.indices.dropFirst(from).lazy.compactMap { groupOfWord[$0] }.first
        for seg in lineGroups.keys.sorted() where seg < refs.count {
            let r = refs[seg]
            for (k, g) in lineGroups[seg]!.enumerated() {
                if r.ayah == 0 { basmala[r.surah, default: []] += g; continue }
                let ref = Ref(surah: r.surah, ayah: r.ayah, word: k + 1)
                if start == nil, let s = s0, s.seg < seg || (s.seg == seg && s.k <= k) { start = groups.count }
                index[ref] = groups.count
                groups.append(g); refOf.append(ref)
            }
        }
        // Where the reader starts, as if they had just finished the word before it.
        cur = (start ?? 0) - 1; curSaid = true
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

    func position(_ r: Ref, locked: Bool, timeMs: Double, now: Date = Date()) {
        defer { settle(now) }
        guard locked, let i = at(r), i != cur else { return }
        if let c = cur {
            if i == c + 1 {
                if !curSaid { say(c) }
            } else if i > c + 1 {
                // Gone on past words: settled once Tilawa has had time to doubt them.
                if var g = gap {
                    if !curSaid { say(c) }   // the word read inside the gap (waits with it)
                    g.to = max(g.to, i - 1); gap = g
                } else {
                    gap = Gap(prev: curSaid || c < 0 ? nil : c, from: c + 1, to: i - 1, since: now)
                }
                note("قفز من \(c >= 0 ? "\(refOf[c].ayah):\(refOf[c].word)" : "البداية") إلى \(r.ayah):\(r.word)")
            } else if var g = gap, !g.back, i >= g.from, i <= g.to + 1 {
                // Back into words it had jumped past: the jump was Tilawa's passing guess (to like
                // words further on). What it heard there stood for words of the gap, which may be
                // more than a few by that many.
                let far = queue.filter { $0 >= i }.count + (curSaid ? 0 : 1)
                queue.removeAll { $0 >= i }
                g.to = i - 1; g.credit += far; gap = g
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
                let deliberate = timeMs - curAt >= 1000
                for (id, d) in doubts where d.at > i || (d.at == i && c > i && deliberate) {
                    doubts[id] = nil; spent.insert(id)
                    note("قراءة جديدة لـ \(refOf[d.at].ayah):\(refOf[d.at].word)")
                }
                let r0 = refOf[i]
                // (A back-gap still waiting was Tilawa's passing guess: this one replaces it.)
                if gap?.back == true { queue.removeAll { $0 >= i }; gap = nil }
                if r0.word > 1, gap == nil, let first = index[Ref(surah: r0.surah, ayah: r0.ayah, word: 1)] {
                    let from = max(first, i - Self.gapFill)
                    if lastSaid != i - 1 { gap = Gap(prev: nil, from: from, to: i - 1, since: now, back: true) }
                    note("رجوع إلى \(r0.ayah):\(r0.word)")
                }
            }
        }
        cur = i; curAt = timeMs; curSaid = false; curSince = now
    }

    /// state: suspected, confirmed, resolved, uncertain.
    func checker(id: String, _ r: Ref, state: String, kind: String, now: Date = Date()) {
        defer { settle(now) }
        guard let i = at(r), !spent.contains(id) else { return }
        let old = doubts[id]
        doubts[id] = Doubt(at: i, state: state, kind: kind, since: old?.since ?? now)
        if old?.state != state || old?.kind != kind { note("شك عند \(r.ayah):\(r.word): \(kind) \(state)") }
    }

    /// Called every fraction of a second: the word the reader stopped on, before a pause.
    func tick(now: Date = Date()) {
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

    private func open(_ d: Doubt) -> Bool { d.state == "suspected" || d.state == "confirmed" }
    private func wrong(_ i: Int) -> Bool {
        doubts.values.contains { $0.at == i && open($0) && ($0.kind == "wrong_word" || $0.kind == "omitted_word") }
    }

    private func settle(_ now: Date) {
        release(now)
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
        let wait = queue; queue = []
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
                if !left && j - i + 1 <= Self.gapFill + g.credit { for k in i...j { say(k) } }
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
    private func doubted(_ i: Int) -> Bool {
        doubts.values.contains { $0.at == i && $0.state == "suspected" && ($0.kind == "wrong_word" || $0.kind == "omitted_word") }
    }
    private func confirmed(_ i: Int) -> Bool {
        doubts.values.contains { $0.at == i && $0.state == "confirmed" && ($0.kind == "wrong_word" || $0.kind == "omitted_word") }
    }

    /// The held word, once its doubt is settled or has waited long enough; then what waited.
    private func release(_ now: Date, force: Bool = false) {
        guard var h = hold else { return }
        if holdStart { h.since = now; hold = h; holdStart = false }
        let bad = confirmed(h.i)
        guard force || bad || !doubted(h.i) || now.timeIntervalSince(h.since) >= Self.holdWait else { return }
        hold = nil
        if !bad { note("شك لم يتأكد: \(groups[h.i].joined(separator: " "))") }
        emit(h.i, wrong: bad)
        let wait = queue; queue = []
        for k in wait { say(k) }
    }

    private func emit(_ i: Int, wrong isWrong: Bool) {
        let r = refOf[i]
        // The reader started the surah: the basmala was said before its first ayah.
        if r.ayah == 1, r.word == 1, lastSaid != i, let b = basmala[r.surah] { push(b) }
        lastSaid = i
        if isWrong {
            note("سُمعت خطأً: \(groups[i].joined(separator: " "))")
            push([Self.wrong])
        } else {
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
}
