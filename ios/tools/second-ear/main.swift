// What `SecondEar` flags in Apple's results for a recording (the JSON lines the replay tool
// writes with TASMEE3_PARTIALS), with the reader taken to be where Apple has got to.
// swiftc -O -o second tools/second-ear/main.swift Tasmee3/{Session,Arabic,SecondEar}.swift
// ./second Tasmee3/quran.json <surah> <start word> <partials.jsonl>…
import Foundation

LogFile.enabled = false
let args = CommandLine.arguments
struct File: Decodable { let items: [TextItem] }
let surahs = try! JSONDecoder().decode(File.self, from: Data(contentsOf: URL(fileURLWithPath: args[1]))).items
var total = 0, words = 0
var k = 2
while k + 2 < args.count {
    let n = Int(args[k])!, start = Int(args[k + 1])!, path = args[k + 2]; k += 3
    var item = surahs[n - 1]; item.marks = item.lines.indices.map { $0 }
    let s = Session(); s.load(item)
    let ear = SecondEar(words: s.words)
    var pos = start, got: [String] = [], said = 0
    ear.pos = { pos }
    ear.onWrong = { i, x in got.append("\(i) «\(s.words[i].txt)» سُمعت «\(x)»"); return true }
    var now = Date(timeIntervalSince1970: 0)
    ear.taskStarted()
    for line in try! String(contentsOfFile: path).split(separator: "\n") {
        guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
        if o["task"] != nil { said = pos; ear.taskStarted(); continue }
        guard let w = o["w"] as? [String] else { continue }
        now += 0.15
        // (The reader is about as many words on as Apple has heard in this task.)
        pos = max(pos, min(s.words.count, said + w.joined(separator: " ").split(separator: " ").count))
        ear.heard(w, final: o["f"] as? Bool ?? false, now: now)
    }
    total += got.count; words += pos - start
    print((path as NSString).lastPathComponent, got.isEmpty ? "-" : got.joined(separator: "؛ "))
}
print("flags \(total) in \(words) words")
