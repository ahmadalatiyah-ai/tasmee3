// Joins a reciter's ayah recordings (everyayah.com layout, SSSAAA.mp3) into one file a surah,
// with the basmala (001001) before every surah but al-Fatiha and al-Tawba, and writes the
// manifest the app's benchmark mode reads (see ios/Tasmee3/Bench.swift).
//
//   swiftc -O -o /tmp/prep ios/tools/bench/prep.swift
//   /tmp/prep <quran.json> <audio dir with one folder a reciter> <out dir> <surah numbers…>
//
// Out: <out>/audio/<reciter>-<sss>.m4a, <out>/manifest.json, <out>/truth.json (where each
// ayah starts, for measuring). Recordings stay on this Mac and the phone, never in the repo.
import Foundation
import AVFoundation

let args = CommandLine.arguments
guard args.count >= 5 else { print("usage: prep quran.json audio out surahs…"); exit(1) }
let quran = try! JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[1]))) as! [String: Any]
let items = quran["items"] as! [[String: Any]]
let audio = URL(fileURLWithPath: args[2]), out = URL(fileURLWithPath: args[3])
let surahs = args[4...].compactMap { Int($0) }
try? FileManager.default.createDirectory(at: out.appendingPathComponent("audio"), withIntermediateDirectories: true)

let rate = 16000.0
let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!

func stripDiacritics(_ s: String) -> String {
    String(String.UnicodeScalarView(s.unicodeScalars.filter { !((0x064B...0x065F).contains($0.value) || $0.value == 0x0670 || (0x06D6...0x06ED).contains($0.value)) }))
}

/// The recording, as 16 kHz mono.
func load(_ url: URL) -> AVAudioPCMBuffer? {
    guard let f = try? AVAudioFile(forReading: url) else { return nil }
    guard let src = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
          (try? f.read(into: src)) != nil else { return nil }
    let conv = AVAudioConverter(from: f.processingFormat, to: mono)!
    let cap = AVAudioFrameCount(Double(src.frameLength) * rate / f.processingFormat.sampleRate) + 1024
    let dst = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: cap)!
    var given = false
    var err: NSError?
    conv.convert(to: dst, error: &err) { _, status in
        if given { status.pointee = .endOfStream; return nil }
        given = true; status.pointee = .haveData; return src
    }
    return err == nil ? dst : nil
}

var jobs: [[String: Any]] = []
var truth: [String: Any] = [:]
let reciters = (try! FileManager.default.contentsOfDirectory(atPath: audio.path)).filter { !$0.hasPrefix(".") }.sorted()
for r in reciters {
    for s in surahs {
        let item = items[s - 1]
        let lines = item["lines"] as! [String]
        // line 0 is the basmala (an ayah of its own only in al-Fatiha)
        var parts: [(line: Int, file: String)] = []
        if s != 1 && s != 9 { parts.append((0, "001001.mp3")) }
        let first = (s == 1 || s == 9) ? 0 : 1
        for (k, i) in (first..<lines.count).enumerated() { parts.append((i, String(format: "%03d%03d.mp3", s, k + 1))) }
        let id = "\(r)-\(String(format: "%03d", s))"
        let file = out.appendingPathComponent("audio/\(id).m4a")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32000]
        try? FileManager.default.removeItem(at: file)
        guard let w = try? AVAudioFile(forWriting: file, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false) else { print("can't write \(id)"); continue }
        var starts: [[Double]] = []   // [line, start, end] in seconds
        var t = 0.0, missing = 0
        for p in parts {
            guard let b = load(audio.appendingPathComponent("\(r)/\(p.file)")) else { missing += 1; continue }
            try! w.write(from: b)
            let d = Double(b.frameLength) / rate
            starts.append([Double(p.line), t, t + d]); t += d
        }
        // Pieces as the app's tasks: about a minute, cut where an ayah ends; a longer ayah is cut
        // every 55 seconds, wherever that falls.
        var pieces: [[String: Any]] = []
        var a = 0
        while a < starts.count {
            let st = starts[a][1]
            var b = a
            while b + 1 < starts.count && starts[b + 1][2] - st <= 55 { b += 1 }
            var cuts: [(Double, Double)] = []
            if starts[b][2] - st > 55 {   // one long ayah
                var x = st
                while x < starts[b][2] { cuts.append((x, min(starts[b][2], x + 55))); x += 55 }
            } else { cuts = [(st, starts[b][2])] }
            // the hints the app gives: the next sixty words, each once, then three-word phrases
            let words = (Int(starts[a][0])..<lines.count).flatMap { lines[$0].split(separator: " ").map { stripDiacritics(String($0)) } }
                .filter { !$0.isEmpty && $0 != "[" && $0 != "]" }.prefix(60)
            var hints: [String] = [], seen = Set<String>()
            for x in words where !seen.contains(x) { seen.insert(x); hints.append(x) }
            let plain = Array(words); var i = 0
            while i + 2 < plain.count && hints.count < 100 { hints.append(plain[i...(i + 2)].joined(separator: " ")); i += 2 }
            for c in cuts { pieces.append(["start": c.0, "end": c.1, "hints": Array(hints.prefix(100))]) }
            a = b + 1
        }
        jobs.append(["id": id, "file": "audio/\(id).m4a", "pieces": pieces])
        truth[id] = ["surah": s, "title": item["title"] as! String, "reciter": r, "ayahs": starts, "seconds": t]
        print(id, String(format: "%.0fs", t), "\(pieces.count) pieces", missing > 0 ? "MISSING \(missing)" : "")
    }
}
// Short surahs first, so every surah gets a result early.
jobs.sort { (($0["pieces"] as! [Any]).count, $0["id"] as! String) < (($1["pieces"] as! [Any]).count, $1["id"] as! String) }
let manifest: [String: Any] = ["jobs": jobs, "modes": ["server-hints", "device-hints"]]
try! JSONSerialization.data(withJSONObject: manifest).write(to: out.appendingPathComponent("manifest.json"))
try! JSONSerialization.data(withJSONObject: truth).write(to: out.appendingPathComponent("truth.json"))
print("jobs", jobs.count)
