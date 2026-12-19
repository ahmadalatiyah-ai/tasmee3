// pf <texts.json> <stream dir> <truth.json> [strict]: an Arabic phoneme model's letters through PhonemeFeed and Session.
import Foundation
LogFile.enabled = false; PhonemeFeed.debug = ProcessInfo.processInfo.environment["V"] != nil
let a = CommandLine.arguments
let items = try! JSONDecoder().decode([TextItem].self, from: Data(contentsOf: URL(fileURLWithPath: a[1])))
let dir = URL(fileURLWithPath: a[2])
let truth = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: a[3]))) as! [String: [String: Any]]
let strict = a.count > 4 && a[4] == "strict"
let title = ProcessInfo.processInfo.environment["TITLE"] ?? "دعاء العشرات"
let item = items.first { $0.title == title }!
for id in truth.keys.sorted() {
    var rows: [[Any]] = []
    if ProcessInfo.processInfo.environment["SYNTH"] != nil {
        // The text itself, read right: each word's sounds, a word every 0.4 s.
        let t = Session(); t.load(item)
        let skip = (ProcessInfo.processInfo.environment["SKIP"] ?? "").split(separator: "-").compactMap { Int($0) }
        for (i, w) in t.words.enumerated() where !w.opt {
            if skip.count == 3, i >= skip[0] && i < skip[1] || i >= skip[2] { continue }
            let next = i + 1 < t.words.count ? t.words[i + 1].txt : nil
            rows.append([NSNumber(value: Double(i) * 0.4), PhonemeFeed.sounds(w.txt, next: next).filter { !$0.may }.reduce(into: "") { $0 += ($0.last == $1.c ? "ا" : "") + String($1.c) }])
        }
    } else {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent(id + ".json")) else { continue }
        rows = try! JSONSerialization.jsonObject(with: data) as! [[Any]]
    }
    let s = Session(); s.strict = strict; s.exactInput = true
    s.load(item)
    // Where the reader began: the word, in the lines around `from`, whose sounds begin what was heard.
    let from = (truth[id]!["from"] as? Int ?? 1) - 1
    let probe = PhonemeFeed(words: s.words)
    var all = ""
    for r in rows { all += r[1] as! String }
    let head = Array(all.compactMap { PhonemeFeed.fold($0) }.reduce(into: [Character]()) { if $0.last != $1 { $0.append($1) } }.prefix(14))
    var start = 0, bestCost = 99
    for (i, w) in s.words.enumerated() where w.seg >= from - 2 && w.seg <= from {
        var t: [Character] = []
        var k = i
        while t.count < head.count, k < s.words.count { for x in PhonemeFeed.sounds(s.words[k].txt, next: nil) where !x.may || x.alt != nil { if t.last != x.c { t.append(x.c) } }; k += 1 }
        let c = AR.lev(String(t.prefix(head.count)), String(head))
        if c < bestCost { bestCost = c; start = i }
    }
    _ = probe
    if let st = truth[id]!["start"] as? Int, st >= 0 { start = st }
    if let e = ProcessInfo.processInfo.environment["START"], let v = Int(e) { start = v }
    if start > 0 { s.restore(start) }
    s.taskStarted()
    let f = PhonemeFeed(words: s.words)
    f.expected = { s.pos }
    f.onTaskStart = { s.taskStarted() }
    f.onWords = { w, fin in s.feed(w, final: fin) }
    f.held = { s.pos < s.words.count && s.words[s.pos].state == .bad }
    f.lenient = !strict
    f.onGoOn = { s.goOn(to: $0, read: $1) }
    f.onBegin = { s.begin(at: $0) }
    let t0 = Date(timeIntervalSince1970: 0)
    var tk = 0.0
    var seen = 0, seenS = 0
    func show(_ t: Double) {
        guard PhonemeFeed.debug else { return }
        for l in f.log.dropFirst(seen) { print(String(format: "%6.1f ", t) + l) }
        for l in s.log.dropFirst(seenS) { print(String(format: "%6.1f    ", t) + l) }
        seen = f.log.count; seenS = s.log.count
    }
    for r in rows {
        let t = (r[0] as! NSNumber).doubleValue
        while tk + 0.3 < t { tk += 0.3; f.tick(now: t0.addingTimeInterval(tk)); show(tk) }
        f.hear(r[1] as! String, now: t0.addingTimeInterval(t)); show(t)
    }
    f.tick(now: t0.addingTimeInterval(10_000)); f.finish(); show(9999)
    let marks = s.words.prefix(min(s.words.count, s.pos + 1)).filter { !$0.prior && ($0.state != .shown || $0.wrong) && $0.state != .hidden && $0.state != .skipped }
        .map { "\($0.txt)=\($0.wrong ? "RED" : "\($0.state)")" }
    let stop = s.pos < s.words.count ? "«\(s.words[s.pos].txt)» (\(s.pos))" : "النهاية"
    print("== \(id): من \(start) وقف عند \(stop)، أخطاء \(s.errs)\n   \(marks.joined(separator: "  "))")
}
