import Foundation

// «حفّظني»: teaches a text not known yet, a part at a time. A long ayah is cut where a sentence
// ends (`quran`); each part is heard or read, said with words missing, then from memory, then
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

extension TextItem {
    /// Its lines are halves of verses, two by two.
    var isPoem: Bool { cat == "الرثاء والشعر" || cat == "الشعر الشعبي" }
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
    /// `joined`: the words written with the one before them, the letters of «الٓمٓ» after the first among them.
    struct Parts: Equatable { var all: [Range<Int>] = []; var starts: Set<Int> = []; var joined: Set<Int> = []; var verses = false }

    /// `ayah`: the surah and ayah of a line, in the Qur'an. `verses`: a poem, a verse to every two lines; a verse
    /// is one piece, or its two halves when it is long.
    static func parts(_ words: [Word], without: Set<Int> = [], verses: Bool = false, ayah: ((Int) -> (surah: Int, ayah: Int)?)? = nil) -> Parts {
        var out = Parts(), i = 0
        out.joined = Set(words.indices.filter { words[$0].glue })
        out.verses = verses
        while i < words.count {
            var j = i
            while j < words.count, words[j].seg == words[i].seg { j += 1 }
            if without.contains(words[i].seg) { i = j; continue }
            if verses {
                if words[i].seg % 2 == 1, let l = out.all.last, words[l.lowerBound].seg == words[i].seg - 1 {
                    if j - l.lowerBound <= most { out.all[out.all.count - 1] = l.lowerBound..<j } else { out.all.append(i..<j) }
                } else { out.starts.insert(out.all.count); out.all.append(i..<j) }
                i = j; continue
            }
            out.starts.insert(out.all.count)
            let line = Array(words[i..<j])
            out.all += (ayah?(words[i].seg).map { quran(line, cuts["\($0.surah):\($0.ayah)"] ?? []) } ?? cut(line)).map { $0.lowerBound + i ..< $0.upperBound + i }
            i = j
        }
        return out
    }

    /// An ayah, cut only where the mushaf marks a stop or at a place in `cuts`, so that each piece is a whole sentence;
    /// of these, the ones that make pieces of about a line. One with no such place is left long.
    private static func quran(_ w: [Word], _ more: Set<Int>) -> [Range<Int>] {
        guard w.count > most else { return [0..<w.count] }
        var best: [(at: Int, cost: Int, from: Int)] = [(0, 0, 0)], drawn = 0
        for k in 1...w.count {
            var extra = 0
            if k < w.count {
                guard !w[k].glue else { continue }
                drawn += 1
                if !(w[k - 1].shown + w[k - 1].txt).unicodeScalars.contains(where: marks.contains) {
                    guard more.contains(drawn) else { continue }
                    extra = 4
                }
            }
            let b = best.indices.min { cost($0) < cost($1) }!
            func cost(_ i: Int) -> Int { let n = k - best[i].at; return best[i].cost + (n - line) * (n - line) + (n < least ? 60 : 0) }
            best.append((k, cost(b) + extra, b))
        }
        var out: [Range<Int>] = [], i = best.count - 1
        while i > 0 { out.insert(best[best[i].from].at..<best[i].at, at: 0); i = best[i].from }
        return out
    }
    private static let marks = Set("ۖۗۚۘ".unicodeScalars)

    /// Where long ayat with no stop marked may be cut, a new sentence beginning there: «surah:ayah:words before the
    /// cut», as the mushaf writes words. Read one by one, 2026-12-30: none parts a condition from its answer, a
    /// speech from «قال», or a word from what it is joined to.
    static let cuts: [String: Set<Int>] = {
        var out: [String: Set<Int>] = [:]
        for x in table.split(separator: " ") {
            let p = x.split(separator: ":")
            out["\(p[0]):\(p[1])"] = Set(p[2].split(separator: "+").compactMap { Int($0) })
        }
        return out
    }()
    private static let table = """
    2:17:5 2:19:8 2:23:12 2:27:7+14 2:29:8 2:31:4 2:33:16 2:35:11 2:48:8 2:54:10 2:58:10 2:59:8 2:61:8 2:62:18 \
    2:63:10 2:71:9 2:75:11 2:76:6 2:79:5 2:83:15 2:84:6 2:85:14 2:89:9+16 2:91:12 2:113:6 2:123:8 2:126:8 \
    2:136:14+23 2:139:7 2:150:14+23 2:151:8 2:164:8+16+28+33 2:174:19 2:177:8+18+31+35 2:185:35 2:188:5 2:195:9 \
    2:205:7 2:213:4+9 2:222:6 2:225:6 2:246:10 2:247:16 2:248:13 2:249:14 2:253:34 2:258:12 2:260:23 2:262:6+18 \
    2:264:13 2:265:18 2:266:20 2:273:16 2:277:13 2:282:102 3:15:16 3:23:14 3:26:4+12 3:30:9 3:31:8 3:39:7 3:45:14 \
    3:49:10 3:55:12 3:61:20 3:64:13 3:65:6 3:67:6 3:73:7 3:75:9+30 3:77:14 3:78:9+13+18 3:79:18 3:83:4 3:84:14+21 \
    3:103:19 3:104:6 3:112:13 3:114:6 3:118:11+14+19 3:119:8 3:135:11 3:146:7+14 3:147:13 3:153:6+10 3:156:23 \
    3:164:14 3:170:6 3:173:12 3:187:9 3:188:6 3:191:7 3:194:6 3:195:29+35 3:199:13 4:5:12 4:7:6+12 4:17:8 4:18:14 \
    4:23:11+19+28+36+41 4:26:4 4:36:12 4:43:12+40 4:46:7+30 4:51:11 4:60:10 4:63:10 4:65:9 4:75:12+21+26 4:77:12 \
    4:94:9 4:102:22 4:109:7 4:127:7+21 4:134:10 4:135:8 4:141:13 4:142:6 4:150:11+16 4:154:9 4:157:9 4:162:10 \
    4:173:17 4:175:11 5:2:18 5:3:6+15+21 5:6:12+42 5:12:30 5:14:12 5:16:8+14 5:19:11 5:20:9+15 5:21:8 5:22:6 5:24:9 \
    5:27:6 5:32:7+21 5:33:6 5:41:19 5:43:7 5:49:6 5:54:13 5:68:10 5:71:6 5:77:9 5:91:11 5:93:12 5:95:26+34 5:101:11 \
    5:103:11 5:106:19+39 5:107:14+20 5:110:11+15 5:114:11 6:6:15+19+26 6:27:9 6:31:17 6:43:5 6:44:10 6:59:18 6:60:8 \
    6:65:17 6:70:24 6:71:10+23 6:81:4 6:93:15 6:99:11+18 6:111:19 6:119:9 6:122:4 6:130:10 6:138:11+14 6:140:8 \
    6:145:21 7:11:9 7:19:9 7:20:10 7:33:14+22 7:44:12 7:53:17 7:59:5+14 7:64:6 7:70:10 7:77:6 7:79:10 7:86:5 7:95:7 \
    7:96:12 7:145:11 7:146:9+16+23 7:157:14+23 7:161:6 7:163:17 7:165:10 7:169:10+13 7:171:6 7:179:12 7:185:6 8:7:7 \
    8:11:5 8:16:16 8:19:20 8:26:11 8:29:9 8:37:10 8:41:15+23 8:42:15+21 8:44:7 8:48:5+21+25+30 8:53:14 8:60:14 \
    8:63:13 8:70:19 9:2:5 9:4:13 9:5:10 9:12:12 9:24:8 9:25:6+15 9:26:8 9:29:14 9:36:15 9:37:11 9:40:15 9:46:11 \
    9:47:7 9:51:10 9:54:11 9:60:8 9:69:10+20 9:74:8 9:79:14 9:81:6 9:91:14 9:94:20 9:100:13 9:109:9 9:114:10 \
    9:117:12 9:118:22 9:120:13+30+35 9:121:6 9:122:15 9:126:10 10:2:11 10:12:10 10:22:20+34 10:24:16+32 10:31:10+19 \
    10:37:9+16 10:38:7 10:46:9 10:71:4+19 10:75:10 10:78:7 10:90:24 10:98:9 10:104:16 11:7:8 11:13:9 11:14:8 \
    11:15:10 11:20:6 11:27:11+20 11:28:15 11:31:6+9+13 11:42:9 11:45:9 11:52:10 11:53:5 11:61:20 11:94:10+14 \
    11:113:7 12:3:10 12:6:10 12:8:8 12:9:9 12:42:9 12:46:16 12:80:17 12:81:8 12:100:25 13:4:12+15 13:13:12 13:22:7 \
    13:25:7 14:6:16 14:9:24 14:21:11 14:31:6 14:37:12+15+21 14:45:6 15:88:9 16:26:10+15 16:35:15 16:75:9 16:76:10+19 \
    16:80:6+17 16:81:6+11 16:92:9 16:94:9 16:106:12 16:110:9 16:111:7 16:112:13+16 17:12:15 17:18:11 17:23:19 \
    17:47:8 17:69:15 17:88:14 17:93:10 17:98:5 17:99:13+19 17:102:11 17:111:7+13 18:10:5 18:14:5 18:16:14 18:17:9 \
    18:19:20+34 18:31:14 18:42:13 18:49:7 18:50:5 18:63:9 18:77:11 18:79:10 18:82:11 18:94:9 18:109:14 19:8:9 19:9:7 \
    19:58:18 20:10:9 20:53:9+13 20:73:6 20:77:13 20:87:5 20:96:12 20:113:4 21:73:4 21:81:10 21:87:10 21:97:9 22:2:12 \
    22:5:12+34 22:15:14 22:18:12+18 22:23:12 22:52:15+20 22:61:7 22:62:5 22:65:14 23:14:13 23:24:15+20 23:27:7 \
    23:33:18 23:109:10 24:4:11 24:6:9 24:15:10 24:21:26 24:31:7+28+33+41+47+54 24:35:25 24:37:13 24:39:14 \
    24:43:17+29 24:47:5 24:55:15+21 24:61:12+22+28+34+40 24:62:6 25:2:5+14 25:3:9+15 25:7:6 25:18:12+18 25:45:7 \
    25:68:7 27:18:12 27:19:4+15+19 27:25:9 27:49:5 27:60:9+14 28:13:6 28:20:13 28:38:10+15+23 28:46:6 28:61:11 \
    28:75:8 29:12:9 29:17:23 29:25:18 29:36:8 29:40:8 30:33:8 30:42:4 30:48:11 30:54:5+11 31:30:5 31:33:4 32:3:8 \
    32:20:12 33:5:24 33:10:7 33:16:10 33:35:8+16+20 33:37:13+31 33:50:9+16+27+38 33:52:12 33:53:16 33:55:15 33:60:13 \
    34:2:5 34:3:22 34:22:16+21 34:31:23 34:37:19 34:42:8 34:43:17 35:32:12 35:35:10 35:40:8+21 36:15:6 36:47:18 \
    38:22:17 38:26:10 39:3:16 39:8:8+20 39:21:12 39:23:13 39:38:23 39:56:10 39:71:11 39:74:6 40:7:22 40:21:23 \
    40:28:14 40:42:10 40:43:13 40:47:12 40:66:15 40:67:5+11+14 41:5:7 41:6:11 41:9:8 41:22:11 41:25:10 41:30:10+14 \
    41:50:11+15 42:16:13 42:52:13 43:13:10 43:23:17 45:5:10 45:8:5 45:10:9 45:12:9 45:23:9+17 45:26:5 45:32:15 \
    45:34:10 46:5:14 46:15:31+35 46:17:8+13 46:20:6+13 46:21:7+15+19 46:25:5 46:26:6+11+26 46:30:13 46:31:4 46:32:9 \
    47:2:9 47:4:11 47:15:11+17+22 47:19:6 48:12:10 48:14:7 48:18:9 48:20:8+12 48:26:9 49:2:9 49:7:12+20 49:11:13 \
    49:14:6 49:15:9 52:21:8 57:4:17 57:14:9 57:16:13 57:28:5 57:29:11 58:1:8 58:7:19+24 58:8:7 58:14:14 58:22:12 \
    59:6:13 59:7:16 59:8:11 59:9:10+17 59:10:12+19 59:11:16+21 59:16:6 60:1:11+24 60:4:9+20+32+38 60:11:8 \
    60:12:12+19+26 60:13:9 61:6:17 62:2:10 62:10:6 63:10:10 64:4:8 64:9:15 65:2:8 65:11:9 66:3:7 66:6:10 \
    66:8:8+14+20 66:10:22 66:11:7+16 67:9:5 67:15:6 73:20:35+43 74:31:21 78:40:10 85:10:5
    """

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
        var out = Parts(joined: p.joined, verses: p.verses), short = false   // whether the last one holds only whole, very short ayat
        for k in day {
            let r = p.all[k], starts = p.starts.contains(k) || k == day.lowerBound
            let small = !p.verses && r.count <= least && p.starts.contains(k) && (k + 1 == p.all.count || p.starts.contains(k + 1))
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

    /// The same place in pieces cut another way, or the start of the piece it is now inside.
    static func moved(_ k: Int, from old: Parts, to new: Parts) -> Int {
        guard k < old.all.count else { return new.all.count }
        return new.all.lastIndex { $0.lowerBound <= old.all[k].lowerBound } ?? 0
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
            // (One word, or letters such as «الٓمٓصٓ», cannot be half covered: from hearing to memory.)
            let drawn = w.filter { !p.joined.contains($0) }.count
            if drawn >= least { out.append(HafzStep(kind: .fade(1), words: w)) }
            if drawn > 1 { out.append(HafzStep(kind: .fade(2), words: w)) }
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
    static func covered(_ s: HafzStep, joined: Set<Int> = []) -> Set<Int> {
        switch s.kind {
        case .listen: return []
        case .fade(let n):
            var k = -1
            return Set(s.words.filter { if !joined.contains($0) || k < 0 { k += 1 }; return k % 3 >= 3 - n })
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
