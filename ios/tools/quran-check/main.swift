// The whole Qur'an, text only: every surah read right (with a break every 18 words) must end
// with no errors; and a reader who jumps from a phrase to the same phrase later in the surah
// (the memoriser's slip between similar passages) must be told, with or without a break.
//
//   swiftc -O -o /tmp/qc ios/tools/quran-check/main.swift ios/Tasmee3/{Session,Arabic}.swift
//   /tmp/qc ios/Tasmee3/quran.json
import Foundation
LogFile.enabled = false
let doc = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))) as! [String: Any]
let items = try! JSONDecoder().decode([TextItem].self, from: JSONSerialization.data(withJSONObject: doc["items"]!))
let breakEvery = 18

func read(_ s: Session, _ said: [String], breakAt: Set<Int> = []) {
    var chunk: [String] = []
    s.taskStarted()
    for (i, w) in said.enumerated() {
        if breakAt.contains(i) || chunk.count >= breakEvery {
            if !chunk.isEmpty { s.feed(chunk, final: true) }
            chunk = []; s.taskStarted()
        }
        chunk.append(w); s.feed(chunk, final: false)
        if s.finished { return }
    }
    if !chunk.isEmpty { s.feed(chunk, final: true) }
}

var okFin = 0, okErr = 0, okTot = 0
var rows: [String: [String: Int]] = [:]
var examples: [String] = []
for (si, item) in items.enumerated() {
    let s = Session(); s.load(item, segs: nil)
    let said = s.words.map { AR.stripDiacritics($0.txt) }
    read(s, said)
    okTot += 1; if s.finished { okFin += 1 }; okErr += s.errs
    if !s.finished || s.errs > 0 { examples.append("CORRECT \(si + 1) \(item.title): pos \(s.pos)/\(s.words.count) errs \(s.errs)") }

    // similar passages: a 4-word phrase met again later in the surah
    let n = s.words.map { AR.norm($0.txt) }
    var seen: [String: Int] = [:], pairs: [(Int, Int)] = []
    if n.count > 8 {
        for p in 0...(n.count - 4) {
            let k = n[p..<p + 4].joined(separator: " ")
            if let q = seen[k], p - q >= 8, !pairs.contains(where: { $0.0 == q }) { pairs.append((q, p)) } else if seen[k] == nil { seen[k] = p }
        }
    }
    for (p1, p2) in pairs.prefix(6) {
        let resume = p2 + 4
        guard resume + 6 < n.count else { continue }
        let gap = resume - (p1 + 4)
        let band = gap <= 10 ? "≤10" : gap <= 40 ? "11–40" : ">40"
        for brk in [false, true] {
            let t = Session(); t.load(item, segs: nil)
            let st = max(0, p1 - 10)
            if st > 0 { t.restore(st) }
            let words = Array(said[st..<(p1 + 4)]) + Array(said[resume..<min(n.count, resume + 15)])
            read(t, words, breakAt: brk ? [p1 + 4 - st] : [])
            let caught = t.errs > 0
            let followed = t.pos >= resume
            let key = "\(band) \(brk ? "بعد توقف" : "بلا توقف")"
            let out = caught ? "نُبّه (أحمر)" : followed ? "تابع بصمت (برتقالي)" : "انتظر بلا تنبيه"
            rows[key, default: [:]][out, default: 0] += 1
            if !caught && followed && examples.count < 60 {
                examples.append("SILENT \(item.title) gap \(gap) \(brk ? "break" : ""): «\(n[p1..<p1+4].joined(separator: " "))» \(p1)→\(p2)")
            }
        }
    }
}
print("قراءة صحيحة: اكتملت \(okFin)/\(okTot)، أخطاء خاطئة \(okErr)")
for k in rows.keys.sorted() { print(k, rows[k]!.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: "، ")) }
examples.forEach { print($0) }
