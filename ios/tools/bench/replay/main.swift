// Runs what the recogniser heard on recitations (written by the app's benchmark mode,
// ios/Tasmee3/Bench.swift) through the app's matcher, as the app does, and measures it.
// The reciters read right, so every error the app marks is a false one, and the place the
// reciter has reached (from truth.json) says how far behind the app falls.
//
//   swiftc -O -o /tmp/benchreplay ios/tools/bench/replay/main.swift ios/Tasmee3/{Session,Arabic}.swift
//   /tmp/benchreplay <quran.json> <bench dir> [detail.txt]
import Foundation

LogFile.enabled = false
setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
struct File: Decodable { let items: [TextItem] }
var surahs = try! JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: args[1]))).items
for k in surahs.indices { let b = k != 0 && k != 8; surahs[k].marks = surahs[k].lines.indices.map { b ? $0 : $0 + 1 } }
let dir = URL(fileURLWithPath: args[2])
let truth = try! JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("truth.json"))) as! [String: [String: Any]]
var detail = ""

struct Score { var words = 0, reached = 0, errs = 0, missed = 0, stuck = 0.0, audio = 0.0, stalls = 0, done = 0, jobs = 0, recErr = 0 }
var totals: [String: Score] = [:]

let modes = ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("out").path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
for mode in modes {
    let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("out/\(mode)").path)) ?? []).filter { $0.hasSuffix(".json") }.sorted()
    for f in files {
        let doc = try! JSONSerialization.jsonObject(with: Data(contentsOf: dir.appendingPathComponent("out/\(mode)/\(f)"))) as! [String: Any]
        let id = doc["id"] as! String
        guard let t = truth[id] else { continue }
        let item = surahs[(t["surah"] as! Int) - 1]
        let ayahs = (t["ayahs"] as! [[Double]])
        let s = Session()
        s.load(item)
        s.taskStarted()
        // The word the reciter has reached at time x: the first word of the ayah being read
        // (so "behind" is counted generously, in whole ayahs).
        let firstWord: [Int: Int] = Dictionary(s.words.enumerated().map { ($0.element.seg, $0.offset) }, uniquingKeysWith: min)
        func reciterAt(_ x: Double) -> Int {
            var w = 0
            for a in ayahs where a[1] <= x { w = firstWord[Int(a[0])] ?? w }
            return w
        }
        let events = doc["events"] as! [[String: Any]]
        // Only the final result of a task has times; a partial one takes the time of its last
        // word in the final.
        var finalTimes: [Int: [Double]] = [:]
        for e in events where (e["final"] as? Bool) == true { finalTimes[e["piece"] as! Int] = e["times"] as? [Double] }
        var piece = -1, prev: [String] = []
        var lastT = 0.0, stuck = 0.0, stalls = 0, inStall = false, recErr = 0
        for e in events {
            if e["error"] != nil { recErr += 1; continue }
            let p = e["piece"] as! Int
            if p != piece { piece = p; prev = []; s.taskStarted() }
            let words = e["words"] as! [String]
            let final = e["final"] as! Bool
            let times = e["times"] as! [Double]
            // The phone gives partial results a few words at a time; read fast, they may jump.
            // Feed the new words one by one, as they would have come.
            var common = 0
            while common < min(prev.count, words.count) && prev[common] == words[common] { common += 1 }
            if words.count - max(common, prev.count) > 2 {
                for n in (max(common, prev.count) + 1)..<words.count { s.feed(Array(words.prefix(n)), final: false) }
            }
            s.feed(words, final: final)
            prev = words
            if final { s.taskStarted(); prev = [] }
            // How far behind the reciter, when this was heard.
            let ft = finalTimes[p] ?? times
            let x = ft.isEmpty || words.isEmpty ? lastT : ft[min(ft.count, words.count) - 1]
            let behind = reciterAt(x) - s.pos
            if behind > 0 && x > lastT, reciterAt(x) > 0 {
                // more than one ayah behind: stuck
                let ayahBehind = ayahs.filter { a in a[1] <= x }.count - 1 - (ayahs.lastIndex { a in (firstWord[Int(a[0])] ?? 0) <= s.pos } ?? 0)
                if ayahBehind >= 2 { stuck += x - lastT; if !inStall { stalls += 1; inStall = true } } else { inStall = false }
            } else { inStall = false }
            lastT = max(lastT, x)
        }
        let r = t["reciter"] as! String
        let key = "\(mode) · \(r)"
        var sc = totals[key] ?? Score()
        sc.words += s.words.count; sc.reached += s.pos; sc.errs += s.errs; sc.missed += s.missedCount
        sc.stuck += stuck; sc.audio += t["seconds"] as! Double; sc.stalls += stalls; sc.jobs += 1
        sc.done += s.pos >= s.words.count ? 1 : 0; sc.recErr += recErr
        totals[key] = sc
        detail += "\n=== \(mode) \(id) \(item.title): \(s.pos)/\(s.words.count) errs \(s.errs) missed \(s.missedCount) stuck \(Int(stuck))s\n"
        detail += s.log.joined(separator: "\n") + "\n"
    }
}
print("| الوضع · القارئ | سور | اكتملت | وصل | أخطاء خاطئة /100 | غير ملتقطة /100 | ثوانٍ عالق /دقيقة | مرات التعليق |")
print("|---|---|---|---|---|---|---|---|")
for (k, v) in totals.sorted(by: { $0.key < $1.key }) {
    let per100 = { (x: Int) in String(format: "%.1f", Double(x) * 100 / Double(max(1, v.words))) }
    print("| \(k) | \(v.jobs) | \(v.done) | \(per100(v.reached))% | \(per100(v.errs)) | \(per100(v.missed)) | \(String(format: "%.1f", v.stuck / max(1, v.audio / 60))) | \(v.stalls) |")
}
if args.count > 3 { try? detail.write(toFile: args[3], atomically: true, encoding: .utf8) }
