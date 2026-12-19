// Writes recitals with the recogniser's usual slips, and what the iOS matcher makes of them,
// so the Android port can be checked against it (android/app/src/test/…/ParityTest.kt).
//
//   swiftc -O -o /tmp/parity ios/tools/parity/main.swift ios/Tasmee3/{Session,Arabic}.swift
//   /tmp/parity ios/Tasmee3/texts.json 150 > android/app/src/test/resources/parity.jsonl
import Foundation

struct RNG: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
var rng = RNG(s: CommandLine.arguments.count > 3 ? UInt64(CommandLine.arguments[3])! : 7)
func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &rng) < p }
func pick(_ n: Int) -> Int { Int.random(in: 0..<n, using: &rng) }

LogFile.enabled = false
let texts = try! JSONDecoder().decode([TextItem].self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))
let count = Int(CommandLine.arguments[2])!
let letters = Array("ابتثجحخدذرزسشصضطظعغفقكلمنهوي")

func slip(_ w: String) -> String {
    var c = Array(w)
    guard c.count > 1 else { return w }
    switch pick(3) {
    case 0: c[pick(c.count)] = letters[pick(letters.count)]
    case 1: c.remove(at: pick(c.count))
    default: c.insert(letters[pick(letters.count)], at: pick(c.count + 1))
    }
    return String(c)
}

for _ in 0..<count {
    let ti = pick(texts.count), t = texts[ti]
    let a = pick(t.lines.count), b = min(t.lines.count - 1, a + pick(4))
    let s = Session()
    s.autoSkip = chance(0.3)
    s.strict = chance(0.25)
    s.load(t, segs: Set(a...b))
    guard s.words.count > 3 else { continue }
    var ops: [[String: Any]] = [], trace: [[Int]] = []
    func did(_ o: [String: Any]) { ops.append(o); trace.append([s.pos, s.errs, s.cursor, s.missedCount]) }
    if chance(0.2) { let p = pick(s.words.count); s.restore(p); did(["restore": p]) }

    // what the reader says: the text with skips, repeats and wrong words
    var said: [String] = []
    let level = [0.0, 0.03, 0.08, 0.15][pick(4)]
    let skipOpt = chance(0.5)
    var i = s.pos
    while i < s.words.count {
        let w = s.words[i]
        if w.opt && skipOpt { i += 1; continue }
        if chance(level) { i += 1 + pick(3); continue }
        if chance(level * 0.7) { i = max(0, i - 1 - pick(4)); said.append(AR.stripDiacritics(s.words[i].txt)); i += 1; continue }
        if chance(level) { said.append(AR.stripDiacritics(s.words[pick(s.words.count)].txt)); i += 1; continue }
        said.append(AR.stripDiacritics(w.txt)); i += 1
    }
    // what the recogniser returns, in growing lists that it revises as it goes
    var at = 0
    while at < said.count {
        let end = min(said.count, at + 4 + pick(20))
        s.taskStarted(); did(["task": 1])
        var heard: [String] = [], k = at
        while k < end {
            k = min(end, k + 1 + pick(3))
            heard = []
            var j = at
            while j < k {
                var w = said[j]
                if chance(level) { w = slip(w) }
                if chance(level * 0.5) { j += 1; continue }
                if chance(level * 0.5), j + 1 < k { w += said[j + 1]; j += 1 }
                if chance(level * 0.5), w.count > 4 { let c = 2 + pick(w.count - 3); heard.append(String(w.prefix(c))); w = String(w.dropFirst(c)) }
                heard.append(w); j += 1
            }
            if k < end, chance(0.3), var l = heard.last, l.count > 3 { l.removeLast(); heard[heard.count - 1] = l }
            let final = k == end && chance(0.7)
            s.feed(heard, final: final)
            did(["heard": heard.joined(separator: " "), "final": final])
            if chance(0.02) { s.revealWord(); did(["reveal": 1]) }
            if chance(0.005) { s.revealSentence(); did(["sentence": 1]) }
        }
        at = end
    }
    let code: [WState: String] = [.hidden: "h", .shown: "s", .bad: "b", .skipped: "k", .missed: "m"]
    let out: [String: Any] = [
        "title": t.title, "from": a, "to": b, "autoSkip": s.autoSkip, "strict": s.strict, "ops": ops, "trace": trace,
        "states": s.words.map { $0.state == .shown && $0.wrong ? "r" : code[$0.state]! }.joined(), "errAt": s.errAt.sorted(), "weak": s.weakIDs,
        "weakSegs": s.weakSegs, "accuracy": s.accuracy ?? -1, "message": s.message, "log": s.log,
        "gids": s.words.map(\.gid), "norms": s.words.map(\.n).joined(separator: " "), "finished": s.finished,
    ]
    print(String(data: try! JSONSerialization.data(withJSONObject: out, options: [.sortedKeys, .withoutEscapingSlashes]), encoding: .utf8)!)
}
