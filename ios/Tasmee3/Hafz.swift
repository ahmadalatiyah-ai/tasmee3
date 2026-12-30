import Foundation

// «حفّظني»: teaches a text not known yet, a part at a time. A long ayah is cut where the mushaf
// marks a pause; each part is heard or read, said with words missing, then from memory, then
// joined to what came before it.

/// One thing the reader is asked to do, over some words of the text (counted in the whole text).
struct HafzStep: Equatable {
    enum Kind: Equatable {
        /// Heard from the reciter, or read from the open text when there is no recording.
        case listen
        /// Said with some of the words covered: 1 a third of them, 2 two thirds.
        case fade(Int)
        /// From memory.
        case recall
        /// From memory, with the parts or the ayah before it.
        case join
        /// All of the day's words, or all of the last day's.
        case whole
    }
    let kind: Kind
    let words: Range<Int>
}

enum Hafz {
    /// A part is no longer than this many words where the text allows it, and no shorter than `least`.
    static let most = 12, least = 4
    /// How many words very short ayat learnt together may hold.
    static let together = 8
    /// About how many words a line of the mushaf holds.
    static let line = 9

    /// The pieces of a text, in order, each a range of words in it; `starts`: which of them begin a line.
    /// (A basmala that is no ayah is in none: it is shown and heard once, not learnt.)
    struct Parts: Equatable { var all: [Range<Int>] = []; var starts: Set<Int> = [] }

    static func parts(_ words: [Word], without: Set<Int> = []) -> Parts {
        var out = Parts(), i = 0
        while i < words.count {
            var j = i
            while j < words.count, words[j].seg == words[i].seg { j += 1 }
            if without.contains(words[i].seg) { i = j; continue }
            out.starts.insert(out.all.count)
            out.all += cut(Array(words[i..<j])).map { $0.lowerBound + i ..< $0.upperBound + i }
            i = j
        }
        return out
    }

    /// Pause marks at which the reader may stop («ۙ», do not stop, is not one), and the stops of other texts.
    private static let stops = Set("ۖۗۚۘ،؛.:؟!".unicodeScalars)

    private static func cut(_ w: [Word]) -> [Range<Int>] {
        guard w.count > most else { return [0..<w.count] }
        var ends: [Int] = []
        for k in 1..<w.count where !w[k].glue && (w[k - 1].shown + w[k - 1].txt).unicodeScalars.contains(where: stops.contains) { ends.append(k) }
        var pieces: [Range<Int>] = [], from = 0
        for e in ends + [w.count] { pieces.append(from..<e); from = e }
        pieces = pieces.flatMap { halve($0, w) }
        // A piece of a word or two goes with the shorter of its neighbours.
        while pieces.count > 1, let k = pieces.firstIndex(where: { $0.count < least }) {
            let back = k > 0 ? pieces[k - 1].count : .max, next = k + 1 < pieces.count ? pieces[k + 1].count : .max
            let a = back <= next ? k - 1 : k
            pieces.replaceSubrange(a...a + 1, with: [pieces[a].lowerBound..<pieces[a + 1].upperBound])
        }
        return pieces
    }

    /// A new clause begins at such a word; none is cut from a word before it that leans on it.
    private static let openers: Set<String> = Set(["ثم", "إذ", "إذا", "إن", "إنا", "إنه", "إنما", "يا", "قال", "قالوا", "بل", "كلا", "حتى", "لعلكم", "لعلهم", "أولئك", "ذلك", "إلا", "لئلا", "كما"].map(AR.norm))
    private static let leaning: Set<String> = Set(["من", "في", "على", "إلى", "عن", "ما", "لا", "أن", "إن", "هل", "لو", "لم", "لن", "قد", "الذين", "الذي", "التي", "أو", "كل", "بعد", "قبل", "بين", "عند", "كان", "كانوا", "قال", "قالوا", "يا", "ثم", "إلا", "حتى", "إذا", "إذ"].map(AR.norm))

    /// shortcut: with no pause marked in it, a long piece is cut before the clause nearest its middle, or
    /// left long when there is none; by the reciters' own pauses if these cuts prove wrong.
    private static func halve(_ r: Range<Int>, _ w: [Word]) -> [Range<Int>] {
        guard r.count > most + 3 else { return [r] }
        let mid = r.lowerBound + r.count / 2
        func good(_ k: Int) -> Bool {
            // («أن» leans on what is before it, and is written as «إن» once the hamza is dropped.)
            guard !w[k].glue, !leaning.contains(w[k - 1].n), !w[k].n.hasPrefix("فيه") else { return false }
            if w[k].n == "او" || w[k].n == "ام" { return true }
            if w[k].txt.hasPrefix("أ") { return false }
            return openers.contains(w[k].n) || w[k].n.count > 2 && (w[k].n.hasPrefix("و") || w[k].n.hasPrefix("ف"))
        }
        guard let at = (r.lowerBound + least ... r.upperBound - least).filter(good).min(by: { abs($0 - mid) < abs($1 - mid) }) else { return [r] }
        return halve(r.lowerBound..<at, w) + halve(at..<r.upperBound, w)
    }

    /// A day's pieces, the very short ayat among them put together: «وَالْفَجْرِ وَلَيَالٍ عَشْرٍ وَالشَّفْعِ وَالْوَتْرِ».
    static func grouped(_ p: Parts, _ day: Range<Int>) -> Parts {
        var out = Parts(), short = false   // whether the last one holds only whole, very short ayat
        for k in day {
            let r = p.all[k], starts = p.starts.contains(k) || k == day.lowerBound
            let small = r.count <= least && p.starts.contains(k) && (k + 1 == p.all.count || p.starts.contains(k + 1))
            if small, short, let l = out.all.last, l.upperBound == r.lowerBound, l.count + r.count <= together {
                out.all[out.all.count - 1] = l.lowerBound..<r.upperBound
                continue
            }
            if starts { out.starts.insert(out.all.count) }
            out.all.append(r); short = small
        }
        return out
    }

    /// The words of some pieces, in stretches with nothing left out between them (a basmala is).
    static func runs(_ p: Parts, _ r: Range<Int>) -> [Range<Int>] {
        var out: [Range<Int>] = []
        for w in p.all[r] { if let l = out.last, l.upperBound == w.lowerBound { out[out.count - 1] = l.lowerBound..<w.upperBound } else { out.append(w) } }
        return out
    }

    /// The parts of a day that starts at part `from`: so many ayat.
    static func day(_ p: Parts, from: Int, ayat: Int) -> Range<Int> {
        var to = from, n = 0
        while to < p.all.count { if to > from, p.starts.contains(to) { n += 1; if n == ayat { break } }; to += 1 }
        return from..<to
    }

    /// The parts of a day that starts at part `from`: about `lines` lines of the mushaf. A little left
    /// over at the end of the text goes with it.
    static func day(_ p: Parts, from: Int, lines: Int) -> Range<Int> {
        let want = lines * line
        var to = from, n = 0
        while to < p.all.count, n < want { n += p.all[to].count; to += 1 }
        if p.all[to...].reduce(0, { $0 + $1.count }) < want / 3 { to = p.all.count }
        return from..<to
    }

    /// How many days are left from part `from`.
    static func days(_ p: Parts, from: Int, _ day: (Int) -> Range<Int>) -> Int {
        var n = 0, at = from
        while at < p.all.count { at = day(at).upperBound; n += 1 }
        return n
    }

    /// The piece learning goes on from, when the day is ended before step `i`: past the parts said from memory.
    static func learnt(_ p: Parts, _ day: Range<Int>, _ steps: [HafzStep], before i: Int) -> Int {
        guard let w = steps.prefix(i).last(where: { $0.kind == .recall })?.words else { return day.lowerBound }
        return day.first { p.all[$0].lowerBound >= w.upperBound } ?? day.upperBound
    }

    /// The day's steps. `before`: the parts of the last day, said first.
    static func steps(_ whole: Parts, _ pieces: Range<Int>, before: Range<Int>?) -> [HafzStep] {
        let p = grouped(whole, pieces), day = p.all.indices
        func span(_ r: Range<Int>) -> Range<Int> { p.all[r.lowerBound].lowerBound..<p.all[r.upperBound - 1].upperBound }
        var out = runs(whole, before ?? 0..<0).map { HafzStep(kind: .whole, words: $0) }
        guard !day.isEmpty else { return out }
        var line = day.lowerBound   // where the ayah being learnt begins
        var last: Int?              // the part the ayah before it ends with
        for k in day {
            if p.starts.contains(k), k > day.lowerBound { last = p.all[k - 1].upperBound == p.all[k].lowerBound ? k - 1 : nil; line = k }
            let w = p.all[k]
            out.append(HafzStep(kind: .listen, words: w))
            if w.count >= least { out.append(HafzStep(kind: .fade(1), words: w)) }
            out.append(HafzStep(kind: .fade(2), words: w))
            out.append(HafzStep(kind: .recall, words: w))
            if k > line { out.append(HafzStep(kind: .join, words: span(line..<k + 1))) }
            let ends = k + 1 == day.upperBound || p.starts.contains(k + 1)
            if ends, let l = last { out.append(HafzStep(kind: .join, words: span(l..<k + 1))) }
        }
        let all = runs(whole, pieces)
        if all.count == 1, let l = out.last, l.words == all[0] { out.removeLast() }   // (said just now under another name)
        return out + all.map { HafzStep(kind: .whole, words: $0) }
    }

    /// The words covered in a step. The same ones each time a step is done again; more of them in the second.
    static func covered(_ s: HafzStep) -> Set<Int> {
        switch s.kind {
        case .listen: return []
        case .fade(let n): return Set(s.words.filter { ($0 - s.words.lowerBound) % 3 >= 3 - n })
        default: return Set(s.words)
        }
    }

    /// The step after `i`. Not said right, it is done again; not right a second time, the one before
    /// it is gone back to (never past where the part began).
    static func next(_ steps: [HafzStep], _ i: Int, right: Bool, tries: Int) -> Int {
        if right { return i + 1 }
        guard tries >= 2, i > 0, steps[i].kind != .whole, steps[i - 1].kind != .whole else { return i }
        return i - 1
    }
}
