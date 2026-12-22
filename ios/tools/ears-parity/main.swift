// ears-parity <Tasmee3 folder> <out.jsonl> <how many> [seed]: made-up recitals (words left out, said wrong, read again,
// begun further on) through PhonemeFeed, PhonemeSecond and TilawaFeed, with what Session made of each step, for the
// Android app's EarsParityTest to do the same. Compile with PhonemeFeed, PhonemeSecond, TilawaFeed, Session and Arabic.swift.
import Foundation
LogFile.enabled = false
let a = CommandLine.arguments, dir = URL(fileURLWithPath: a[1])
struct Rng: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; var x = s; x ^= x >> 33; x = x &* 0xff51afd7ed558ccd; x ^= x >> 33; return x } }
var g = Rng(s: UInt64(a.count > 4 ? a[4] : "7")!)
func p(_ x: Double) -> Bool { Double.random(in: 0..<1, using: &g) < x }
func n(_ r: ClosedRange<Int>) -> Int { Int.random(in: r, using: &g) }
struct Items: Decodable { let items: [TextItem] }
func load(_ f: String) -> [TextItem] { let d = try! Data(contentsOf: dir.appendingPathComponent(f)); return (try? JSONDecoder().decode([TextItem].self, from: d)) ?? (try! JSONDecoder().decode(Items.self, from: d)).items }
let duas = (load("texts.json") + load("haqiba.json")).filter { $0.lines.count > 6 }, surahs = load("quran.json").enumerated().map { k, t in
    // (Each line an ayah, after the basmala: Catalog.quran.)
    var t = t; t.marks = t.lines.indices.map { k != 0 && k != 8 ? $0 : $0 + 1 }; return t
}
FileManager.default.createFile(atPath: a[2], contents: nil)
let out = FileHandle(forWritingAtPath: a[2])!
func write(_ o: [String: Any]) { out.write(try! JSONSerialization.data(withJSONObject: o)); out.write(Data("\n".utf8)) }
func states(_ s: Session) -> String { s.words.map { $0.state == .shown && $0.wrong ? "r" : [.hidden: "h", .shown: "s", .bad: "b", .skipped: "k", .missed: "m"][$0.state]! }.joined() }
func date(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }
/// The words a reader says from `from` on, with their slips: indexes into the text, or -1 for a word that isn't there.
func recital(_ w: [Word], from: Int, count: Int) -> [Int] {
    var out: [Int] = [], i = from
    while i < w.count, out.count < count {
        if w[i].opt { i += 1; continue }
        if p(0.02) { i += n(1...4); continue }                       // left out
        if p(0.03) { out.append(-1) ; if p(0.7) { i += 1 }; continue }   // said wrong, or added
        if p(0.02), i > 6 { i -= n(1...6); continue }                // read again
        out.append(i); i += 1
    }
    return out
}
func said(_ w: [Word], _ i: Int, quran: Bool) -> String {
    let k = i >= 0 ? i : n(0...(w.count - 1))
    return PhonemeFeed.sounds(w[k].txt, next: k + 1 < w.count ? w[k + 1].txt : nil, quran: quran).filter { !$0.may || p(0.4) }.map { p(0.03) ? "بتكلمن".randomElement(using: &g)! : $0.alt != nil && p(0.5) ? $0.alt! : $0.c }.map(String.init).joined(separator: p(0.3) ? "ا" : "")
}
for c in 0..<Int(a[3])! {
    let kind = c % 3, item = kind == 0 ? duas.randomElement(using: &g)! : surahs.randomElement(using: &g)!
    let s = Session(); s.load(item)
    guard s.words.count > 25 else { continue }
    var ops: [[String: Any]] = [], trace: [[Int]] = [], t = 100.0   // (Its steps are never exactly a rule's wait: the two count time from different years.)
    if kind == 0 {
        s.strict = p(0.4); s.exactInput = true
        let f = PhonemeFeed(words: s.words)
        f.expected = { s.pos }; f.held = { s.pos < s.words.count && s.words[s.pos].state == .bad }; f.lenient = !s.strict
        f.onWords = { w, x in s.feed(w, final: x) }; f.onTaskStart = { s.taskStarted() }
        f.onGoOn = { s.goOn(to: $0, read: $1) }; f.onBegin = { s.begin(at: $0) }
        s.taskStarted()
        let from = p(0.3) ? n(0...(s.words.count - 20)) : 0
        let text = Array(recital(s.words, from: from, count: 60).map { said(s.words, $0, quran: false) }.joined())
        var i = 0
        while i < text.count {
            if p(0.05) { t += n(1...3) == 1 ? 1.3037 : 0.3037; f.tick(now: date(t)); ops.append(["tick": t]) }
            else { let e = min(text.count, i + n(1...7)); let x = String(text[i..<e]); t += 0.5037; f.hear(x, now: date(t)); ops.append(["hear": x, "t": t]); i = e }
            trace.append([s.pos, s.errs, s.cursor])
        }
        f.finish(); ops.append(["finish": 1]); trace.append([s.pos, s.errs, s.cursor])
        s.restart(); ops.append(["restart": 1]); trace.append([s.pos, s.errs, s.cursor])
        write(["kind": "sounds", "title": item.title, "strict": s.strict, "ops": ops, "trace": trace, "states": states(s)])
    } else if kind == 1 {
        // The second opinion: the reader's place moves on (as Tilawa has it) while the model writes what was said.
        var pos = 0, held = false, wrong: [Int] = []
        let e = PhonemeSecond(words: s.words); e.pos = { pos }; e.held = { held }
        let takes = p(0.5); e.onWrong = { wrong.append($0); if takes { pos = $0 }; return takes }
        for i in recital(s.words, from: 0, count: 60) {
            let x = said(s.words, i, quran: true); t += 0.5
            if i >= 0 { pos = max(pos, i + 1) } else if p(0.5) { pos += 1 }
            if p(0.03) { held.toggle() }
            ops.append(["hear": x, "t": t, "pos": pos, "held": held]); e.hear(x, now: date(t)); trace.append(wrong)
            if p(0.1) { t += 1.4037; ops.append(["tick": t, "pos": pos, "held": held]); e.tick(now: date(t)); trace.append(wrong) }
        }
        write(["kind": "second", "title": item.title, "takes": takes, "ops": ops, "trace": trace])
    } else {
        s.strict = p(0.4); s.exactInput = true
        let no = surahs.firstIndex { $0.title == item.title }! + 1, refs = item.marks!.map { (surah: no, ayah: $0) }
        let start = p(0.3) ? n(1...(s.words.count - 10)) : 0
        if start > 0 { s.restore(start) }
        let f = TilawaFeed(words: s.words, refs: refs, from: start)
        f.expected = { s.pos }; f.held = { s.pos < s.words.count && s.words[s.pos].state == .bad }
        f.onWords = { w, x in s.feed(w, final: x) }; f.onTaskStart = { s.taskStarted() }
        f.onBack = { s.back(to: $0) }; f.onBegin = { s.begin(at: $0) }
        s.taskStarted()
        // Where each Uthmani word is, as Tilawa counts them.
        var places: [TilawaFeed.Ref] = [], k = 0, seg = -1
        for w in s.words { if w.seg != seg { seg = w.seg; k = 0 }; if !w.glue || k == 0 { k += 1; if refs[w.seg].ayah > 0 { places.append(.init(surah: no, ayah: refs[w.seg].ayah, word: k)) } } }
        var i = start > 0 ? min(places.count - 1, start) : p(0.2) ? n(0...(places.count - 1)) : 0, run = i, ids = 0, open: [(String, TilawaFeed.Ref, String)] = [], ms = 0.0
        if start == 0, i == 0 { for b in 1...4 { t += 0.4037; ms += 400; let r = TilawaFeed.Ref(surah: 1, ayah: 1, word: b); f.position(r, start: r, locked: false, timeMs: ms, now: date(t)); ops.append(["at": [1, 1, b], "from": [1, 1, b], "locked": false, "ms": ms, "t": t]); trace.append([s.pos, s.errs, s.cursor]) } }
        for _ in 0..<90 {
            t += Double(n(1...9)) / 10 + 0.0037; ms += Double(n(100...900))
            if p(0.12) { f.tick(now: date(t)); ops.append(["tick": t]) }
            else if p(0.10) {
                let at = places[max(0, min(places.count - 1, i - n(-1...2)))], kindOf = ["wrong_word", "wrong_word", "omitted_word", "skipped_passage", "added_word"].randomElement(using: &g)!
                var id = "e\(ids)", ref = at, kd = kindOf, st = "suspected"
                if !open.isEmpty, p(0.6) { let o = open.randomElement(using: &g)!; id = o.0; ref = o.1; kd = o.2; st = ["confirmed", "resolved", "uncertain"].randomElement(using: &g)! } else { ids += 1; open.append((id, ref, kd)) }
                let x = ["xaʃiʕatun", "xaʃiʕah", "بتن", "بت"].randomElement(using: &g)!, y = ["xaʃiʕah", "بته", "بت", "قل"].randomElement(using: &g)!
                f.checker(id: id, ref, state: st, kind: kd, expected: x, observed: y, now: date(t))
                ops.append(["id": id, "at": [ref.surah, ref.ayah, ref.word], "state": st, "kind": kd, "said": x, "heard": y, "t": t])
            } else {
                if p(0.05) { i += n(2...7); if p(0.5) { run = i } } else if p(0.07) { i -= n(1...5); run = i } else if p(0.05) { run = i } else { i += 1 }
                i = max(0, min(places.count - 1, i)); run = max(0, min(run, i))
                let r = places[i], b = places[run]
                f.position(r, start: b, locked: true, timeMs: ms, now: date(t))
                ops.append(["at": [r.surah, r.ayah, r.word], "from": [b.surah, b.ayah, b.word], "locked": true, "ms": ms, "t": t])
            }
            trace.append([s.pos, s.errs, s.cursor])
            if p(0.02), s.pos > 3 { let w = s.pos - n(1...3); _ = f.wrong(word: w, by: "x"); ops.append(["wrong": w]); trace.append([s.pos, s.errs, s.cursor]) }
        }
        f.finish(); ops.append(["finish": 1]); trace.append([s.pos, s.errs, s.cursor])
        write(["kind": "tilawa", "title": item.title, "surah": no, "strict": s.strict, "start": start, "ops": ops, "trace": trace, "states": states(s), "log": f.log])
    }
}
