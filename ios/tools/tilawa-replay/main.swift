// Replays Tilawa's events (dumped by the Node SDK on the Mac) through TilawaFeed and Session.
// swiftc -O -o replay tools/tilawa-replay/main.swift Tasmee3/{Session,Arabic,TilawaFeed}.swift
// ./replay Tasmee3/quran.json <dump dir> <truth.json> [strict]
import Foundation

LogFile.enabled = false
TilawaFeed.debug = ProcessInfo.processInfo.environment["V3"] != nil
let args = CommandLine.arguments
struct File: Decodable { let items: [TextItem] }
var surahs = try! JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: args[1]))).items
for k in surahs.indices { let b = k != 0 && k != 8; surahs[k].marks = surahs[k].lines.indices.map { b ? $0 : $0 + 1 } }
let dir = URL(fileURLWithPath: args[2])
let truth = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[3]))) as! [String: [String: Any]]
let strict = args.count > 4 && args[4] == "strict"
let verbose = ProcessInfo.processInfo.environment["V"] != nil

for f in try! FileManager.default.contentsOfDirectory(atPath: dir.path).filter({ $0.hasSuffix(".json") }).sorted() {
    let id = String(f.dropLast(5))
    guard let t = truth[id] else { continue }
    let n = t["surah"] as! Int
    let item = surahs[n - 1]
    let s = Session()
    s.strict = strict; s.exactInput = true
    s.load(item)
    let start = t["start"] as? Int ?? 0
    if start > 0 { s.restore(start) }
    s.taskStarted()
    let feed = TilawaFeed(words: s.words, refs: item.marks!.map { (n, $0) }, from: start)
    feed.onWords = { w, fin in s.feed(w, final: fin) }
    feed.onTaskStart = { s.taskStarted() }
    feed.expected = { s.pos }
    feed.onBack = { s.back(to: $0) }
    feed.onBegin = { s.begin(at: $0) }
    let events = try! JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent(f))) as! [[String: Any]]
    let t0 = Date(timeIntervalSince1970: 0)
    var firstErrAt: Int?
    var seenF = 0, lastP = -1
    for e in events {
        let ms = e["timeMs"] as! Double
        let now = t0.addingTimeInterval(ms / 1000)
        feed.tick(now: now)
        if e["type"] as? String == "position", let all = e["observed"] as? [[String: Any]],
           let o = (e["state"] as? String == "locked" ? all.first : all.first { ($0["word"] as? [String: Int]).map { $0["surah"] == 1 && $0["ayah"] == 1 } ?? false }),
           let w = o["word"] as? [String: Int] {
            let st = (o["span"] as? [String: Any])?["start"] as? [String: Int]
            feed.position(.init(surah: w["surah"]!, ayah: w["ayah"]!, word: w["word"]!), start: st.map { .init(surah: $0["surah"]!, ayah: $0["ayah"]!, word: $0["word"]!) }, locked: e["state"] as? String == "locked", timeMs: ms, now: now)
        } else if e["type"] as? String == "checker", let l = e["location"] as? [String: Int] {
            feed.checker(id: e["id"] as! String, .init(surah: l["surah"]!, ayah: l["ayah"]!, word: l["word"]!), state: e["state"] as! String, kind: e["errorClass"] as! String, expected: e["expected"] as? String, observed: e["observed"] as? String, now: now)
        }
        if firstErrAt == nil, s.errs > 0 { firstErrAt = s.pos }
        if ProcessInfo.processInfo.environment["V2"] != nil {
            for l in feed.log.dropFirst(seenF) { print(String(format: "%6.1f ", ms / 1000) + l) }
            if s.pos != lastP { print(String(format: "%6.1f ", ms / 1000) + "← \(s.pos)"); lastP = s.pos }
            seenF = feed.log.count
        }
    }
    feed.tick(now: t0.addingTimeInterval(10_000))
    feed.finish()
    if firstErrAt == nil, s.errs > 0 { firstErrAt = s.pos }
    let at = firstErrAt.map { "أول خطأ عند \($0) «\(s.words[$0].txt)» سطر \(s.words[$0].seg)" } ?? ""
    if verbose { print(s.log.joined(separator: "\n")); print(feed.log.joined(separator: "\n")) }
    print("\(id)\t\(s.pos)/\(s.words.count)\terrs \(s.errs)\tmissed \(s.missedCount)\t\(at)\tline \(t["line"] ?? "-")")
}
