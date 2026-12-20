import Foundation

/// One question of «اختبرني»: some segments in a row, of which the reader sees only the
/// first `prompt` words and recites the rest.
struct QuizCard: Identifiable {
    let item: TextItem
    let segs: ClosedRange<Int>
    let prompt: Int
    /// Set when the question is about a narration.
    var hadith: HadithQuestion? = nil
    /// The Qur'an: the surah and the ayah asked about, shown above the question.
    var label: String? = nil
    var id: String { "\(item.title)#\(segs.lowerBound)" }
}

/// Segments a test may ask about, for one text.
struct QuizPool {
    let item: TextItem
    /// Segments a question may start at.
    let starts: [Int]
    /// Last segment a question may reach.
    let last: Int
    /// Starts asked before the others: the segments with words got wrong time after time.
    var first: Set<Int> = []

    init(item: TextItem, range: ClosedRange<Int>? = nil) {
        self.item = item
        starts = Array(range ?? 0...max(0, item.lines.count - 1)).filter { $0 < item.lines.count }
        last = min(range?.upperBound ?? .max, item.lines.count - 1)
    }

    init(item: TextItem, starts: [Int]) {
        self.item = item
        self.starts = starts
        last = item.lines.count - 1
    }
}

enum Quiz {
    static func words(of item: TextItem) -> [Word] {
        let s = Session()
        s.load(item, quiet: true)
        return s.words
    }

    /// Readers often say the opening aloud before going on. Those words are taken off the
    /// start of what was heard: in a text that repeats itself they would otherwise fit a
    /// later line, and the matcher would jump there.
    static func afterPrompt(_ heard: [String], _ words: [Word], prompt: Int, final: Bool) -> [String] {
        let h = heard.map { AR.norm($0) }
        guard !h.isEmpty, prompt <= words.count else { return heard }
        for i in 0..<prompt {
            let n = min(prompt - i, h.count)
            if (0..<n).allSatisfy({ AR.same(h[$0], words[i + $0].n) }) {
                // The hidden words can start like the opening does («اللهم اغفر لي الذنوب
                // التي…» twice): go by the place that fits more of what was heard, and wait
                // for more words while both fit the same.
                let opening = fit(h, words, at: i), hidden = fit(h, words, at: prompt)
                if hidden == opening { return final || hidden.0 < h.count ? heard : [] }
                if hidden > opening { return heard }
                return Array(heard.dropFirst(n))
            }
        }
        return heard
    }

    /// How many heard words fit the text in a row from `at`, and how many of them exactly.
    private static func fit(_ h: [String], _ words: [Word], at: Int) -> (Int, Int) {
        var n = 0, exact = 0
        while n < h.count, at + n < words.count, AR.same(h[n], words[at + n].n) {
            if h[n] == words[at + n].n { exact += 1 }
            n += 1
        }
        return (n, exact)
    }

    /// Segments holding any of the words `gids` (indices in the whole text).
    static func segments(of item: TextItem, holding gids: Set<Int>) -> [Int] {
        var out: [Int] = [], from = 0
        for (i, line) in item.lines.enumerated() {
            let to = from + AR.wordCount(line, quran: item.shown != nil)
            if gids.contains(where: { $0 >= from && $0 < to }) { out.append(i) }
            from = to
        }
        return out
    }

    /// Up to `count` questions from random places, `length` segments each, not overlapping.
    static func make(_ pools: [QuizPool], count: Int, length: Int) -> [QuizCard] {
        var places: [(Int, Int)] = []
        for (p, pool) in pools.enumerated() { for s in pool.starts { places.append((p, s)) } }
        places.shuffle()
        places = places.filter { pools[$0.0].first.contains($0.1) } + places.filter { !pools[$0.0].first.contains($0.1) }
        var texts: [Int: [Word]] = [:]
        var used: [Int: Set<Int>] = [:]
        var cards: [QuizCard] = [], unclear: [(Int, QuizCard)] = []

        func take(_ p: Int, _ c: QuizCard) {
            guard cards.count < count, used[p, default: []].isDisjoint(with: c.segs) else { return }
            used[p, default: []].formUnion(c.segs)
            cards.append(c)
        }
        for (p, s) in places {
            if cards.count == count { break }
            if texts[p] == nil { texts[p] = words(of: pools[p].item) }
            guard let (c, clear) = card(pools[p], texts[p]!, at: s, length: length) else { continue }
            if clear { take(p, c) } else { unclear.append((p, c)) }
        }
        // Only when there isn't enough else to ask: openings that come more than once.
        for (p, c) in unclear { take(p, c) }
        return cards
    }

    /// Questions about the Qur'an, where each line is an ayah: a question starts at the head of
    /// an ayah, with the ayah before it (or the basmala) shown as already read.
    static func makeQuran(_ pools: [QuizPool], count: Int, length: Int) -> [QuizCard] {
        var places: [(Int, Int)] = []
        for (p, pool) in pools.enumerated() {
            let marks = pool.item.marks ?? []
            for s in pool.starts where s < marks.count && marks[s] > 0 { places.append((p, s)) }
        }
        places.shuffle()
        var sizes: [Int: [Int]] = [:], used: [Int: Set<Int>] = [:], cards: [QuizCard] = []
        for (p, s) in places {
            if cards.count == count { break }
            let pool = pools[p]
            if sizes[p] == nil {
                var n = [Int](repeating: 0, count: pool.item.lines.count)
                for w in words(of: pool.item) where w.seg < n.count { n[w.seg] += 1 }
                sizes[p] = n
            }
            guard let c = quranCard(pool.item, sizes[p]!, at: s, last: pool.last, length: length, middle: Bool.random()),
                  used[p, default: []].isDisjoint(with: s...c.segs.upperBound) else { continue }
            used[p, default: []].formUnion(s...c.segs.upperBound)
            cards.append(c)
        }
        return cards
    }

    /// The question at ayah `s` (a line of `item`), `sizes` being the words of each line.
    /// `middle`: a very long ayah may be asked from its half instead of its head.
    static func quranCard(_ item: TextItem, _ sizes: [Int], at s: Int, last: Int, length: Int, middle: Bool) -> QuizCard? {
        guard s >= 0, s < sizes.count, s <= last else { return nil }
        let ayah = arNum(item.marks.flatMap { s < $0.count ? $0[s] : nil } ?? s + 1)
        // In a juz' the surah is the last one named at or before this line.
        let surah = item.heads.flatMap { $0.prefix(s + 1).last { !$0.isEmpty } } ?? item.title
        if middle, sizes[s] >= 40 {
            return QuizCard(item: item, segs: s...s, prompt: sizes[s] / 2, label: "\(surah) · من وسط الآية \(ayah)")
        }
        var end = min(s + max(length, 1) - 1, last, sizes.count - 1)
        func hidden() -> Int { sizes[s...end].reduce(0, +) }
        while hidden() < 4, end < min(last, sizes.count - 1) { end += 1 }
        guard hidden() >= 4 else { return nil }
        return QuizCard(item: item, segs: (s > 0 ? s - 1 : s)...end, prompt: s > 0 ? sizes[s - 1] : 0,
                        label: "\(surah) · الآية \(ayah)")
    }

    /// `clear`: the opening words are found only once in the text, so there is one right way
    /// to go on. Many segments start alike («السلام عليك يا…»): the opening is made longer,
    /// up to eight words, until it tells them apart.
    private static func card(_ pool: QuizPool, _ words: [Word], at s: Int, length: Int) -> (QuizCard, clear: Bool)? {
        var end = min(s + length - 1, pool.last)
        guard s <= end else { return nil }
        guard let a = words.firstIndex(where: { $0.seg == s }) else { return nil }
        func count() -> Int { words[a...].prefix(while: { $0.seg <= end }).count }
        while count() < 6 && end < pool.last { end += 1 }
        let n = count()
        guard n >= 6, !words[a..<(a + 3)].contains(where: \.opt) else { return nil }
        let norms = words.map(\.n)
        var prompt = 3
        while true {
            let opening = norms[a..<(a + prompt)]
            let times = norms.indices.filter { $0 + prompt <= norms.count && norms[$0..<($0 + prompt)].elementsEqual(opening) }.count
            if times == 1 { return (QuizCard(item: pool.item, segs: s...end, prompt: prompt), true) }
            guard prompt < 8, prompt + 1 <= n - 3, !words[a + prompt].opt else { break }
            prompt += 1
        }
        return (QuizCard(item: pool.item, segs: s...end, prompt: prompt), false)
    }
}

/// How one question went.
struct QuizResult: Identifiable {
    let card: QuizCard
    /// Words read wrong or revealed.
    var mistakes: Int
    /// Words passed without being heard. The recogniser misses one now and then, so only
    /// several of them spoil an answer.
    let missed: Int
    let skipped: Bool
    var id: String { card.id }
    /// The recital and the reader's voice, for «راجع» after the test.
    var review: Session? = nil
    var voice: Voice? = nil
    var ok: Bool { !skipped && mistakes == 0 && missed < 3 }

    init(card: QuizCard, session: Session, skipped: Bool) {
        self.card = card
        self.skipped = skipped
        mistakes = session.words.filter { !$0.opt && !$0.prior && ($0.revealed || session.errAt.contains($0.id)) }.count
        missed = session.missedCount
    }

    /// «من القائل؟»: one name was picked.
    init(card: QuizCard, right: Bool) {
        self.card = card
        skipped = false
        mistakes = right ? 0 : 1
        missed = 0
    }
}
