// Tasmee3 replay: test the app's matching on the Mac without reading aloud.
//
// For each text it makes audio (the Mac's Arabic voice «Majed», or a recording you give
// it), runs it through Apple's speech recogniser (the same one the iPhone uses), and
// feeds the results, partial ones included, into the app's own Session.swift exactly
// like the app does. It reports every place where the app would mark an error or get
// stuck. When the app gets stuck it presses "reveal word" itself and goes on, so one
// run finds every problem in a text.
//
// Build and run with ./run.sh (see there for options).

import Foundation
import Speech
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)   // progress lines show up as each text finishes

LogFile.enabled = false

// MARK: options

var textsPath = ""
var titleFilter: String? = nil
var audioPath: String? = nil
var readOptional = true
var outDir = FileManager.default.currentDirectoryPath
var rate = 170
var chunkWords = 35   // longer pieces make the Mac recogniser give up mid-way ("No speech detected")
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--texts": textsPath = args.removeFirst()
    case "--title": titleFilter = args.removeFirst()
    case "--audio": audioPath = args.removeFirst()
    case "--skip-optional": readOptional = false
    case "--out": outDir = args.removeFirst()
    case "--rate": rate = Int(args.removeFirst()) ?? 170
    case "--chunk": chunkWords = Int(args.removeFirst()) ?? 35
    case "--trace": _ = args.removeFirst()   // read by traceFile
    default: FileHandle.standardError.write("unknown option \(a)\n".data(using: .utf8)!); exit(2)
    }
}

let items = try! JSONDecoder().decode([TextItem].self, from: Data(contentsOf: URL(fileURLWithPath: textsPath)))
let chosen = items.filter { t in titleFilter.map { f in t.title.contains(f) } ?? true }
guard !chosen.isEmpty else { print("no text matches"); exit(1) }

// MARK: speech

let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA"))!
do {
    let sem = DispatchSemaphore(value: 0)
    SFSpeechRecognizer.requestAuthorization { _ in sem.signal() }
    sem.wait()
}

/// Same hints as ContentView.hintStrings().
func hints(_ s: Session) -> [String] {
    let plain = s.words.dropFirst(s.pos).prefix(60).map { AR.stripDiacritics($0.txt) }
    var out: [String] = []
    var seen = Set<String>()
    for w in plain where !seen.contains(w) { seen.insert(w); out.append(w) }
    var i = 0
    while i + 2 < plain.count && out.count < 100 {
        out.append(plain[i...(i + 2)].joined(separator: " "))
        i += 2
    }
    return Array(out.prefix(100))
}

/// Recognise one audio file and feed it to the session like the app does.
/// Returns the final transcript.
/// --trace FILE: every partial result, with the position before and after feeding it.
let traceFile: FileHandle? = {
    guard let i = CommandLine.arguments.firstIndex(of: "--trace"), i + 1 < CommandLine.arguments.count else { return nil }
    let p = CommandLine.arguments[i + 1]
    FileManager.default.createFile(atPath: p, contents: nil)
    return FileHandle(forWritingAtPath: p)
}()

/// TASMEE3_PARTIALS=FILE: every result Apple gives, as JSON lines (one task per audio piece),
/// to feed the same results to Session again without Apple (tools/replay-partials).
let partialsFile: FileHandle? = {
    guard let p = ProcessInfo.processInfo.environment["TASMEE3_PARTIALS"] else { return nil }
    FileManager.default.createFile(atPath: p, contents: nil)
    return FileHandle(forWritingAtPath: p)
}()

func recognise(_ url: URL, into s: Session) -> String {
    partialsFile?.write("{\"task\":true}\n".data(using: .utf8)!)
    let req = SFSpeechURLRecognitionRequest(url: url)
    req.shouldReportPartialResults = true
    req.taskHint = .dictation
    req.contextualStrings = hints(s)
    var done = false
    var finalText = ""
    s.taskStarted()
    let task = recognizer.recognitionTask(with: req) { r, e in
        DispatchQueue.main.async {
            if let r = r {
                let words = r.bestTranscription.segments.map { $0.substring }
                if let pf = partialsFile, let d = try? JSONSerialization.data(withJSONObject: ["f": r.isFinal, "w": words]) {
                    pf.write(d); pf.write("\n".data(using: .utf8)!)
                }
                let before = s.pos, logN = s.log.count
                s.feed(words, final: r.isFinal)
                if let t = traceFile {
                    var line = "\(r.isFinal ? "F" : "p") \(before)->\(s.pos) | \(words.suffix(10).joined(separator: " "))\n"
                    for l in s.log[logN...] { line += "    \(l)\n" }
                    t.write(line.data(using: .utf8)!)
                }
                if r.isFinal { finalText = words.joined(separator: " "); done = true }
            }
            if let e = e { traceFile?.write("ERR \(e.localizedDescription)\n".data(using: .utf8)!) }
            if let e = e { if finalText.isEmpty { finalText = "‹خطأ تعرف: \(e.localizedDescription)›" }; done = true }
        }
    }
    let deadline = Date().addingTimeInterval(180)
    while !done && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    task.cancel()
    s.taskStarted()
    return finalText
}

// MARK: audio

let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tasmee3-replay-\(getpid())")
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

func sh(_ cmd: String, _ a: [String]) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: cmd)
    p.arguments = a
    try! p.run(); p.waitUntilExit()
}

/// TTS for one chunk of text, as 16 kHz WAV.
func speak(_ text: String, _ name: String) -> URL {
    let aiff = tmp.appendingPathComponent("\(name).aiff"), wav = tmp.appendingPathComponent("\(name).wav")
    sh("/usr/bin/say", ["-v", "Majed", "-r", String(rate), "-o", aiff.path, text])
    sh("/usr/bin/afconvert", ["-f", "WAVE", "-d", "LEI16@16000", aiff.path, wav.path])
    return wav
}

/// Splits a recording into ~45 s pieces (the app restarts recognition about every minute).
func pieces(of url: URL) -> [URL] {
    let file = try! AVAudioFile(forReading: url)
    let fmt = file.processingFormat
    let per = AVAudioFrameCount(fmt.sampleRate * 45)
    var out: [URL] = []
    var i = 0
    while file.framePosition < file.length {
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: per)!
        try! file.read(into: buf, frameCount: per)
        let u = tmp.appendingPathComponent("piece\(i).caf")
        let w = try! AVAudioFile(forWriting: u, settings: fmt.settings)
        try! w.write(from: buf)
        out.append(u); i += 1
    }
    return out
}

// MARK: run

struct Problem { let pos: Int; let word: String; let kind: String; let detail: String }

var report = "# تقرير اختبار التسميع\n\n"
report += "القراءة: \(audioPath == nil ? "صوت ماجد الآلي (سرعة \(rate))" : "تسجيل: \(audioPath!)")، "
report += readOptional ? "مع قراءة ما بين الأقواس\n\n" : "مع تجاوز ما بين الأقواس\n\n"
var summary: [(String, Int, Int, Int, Int)] = []

for (ti, item) in chosen.enumerated() {
    let s = Session()
    s.load(item)
    var problems: [Problem] = []
    var transcripts: [String] = []
    var seenLog = 0

    func collect() {
        // New log lines since last time: errors, not-caught words, bracket skips, corrections.
        while seenLog < s.log.count {
            let l = s.log[seenLog]; seenLog += 1
            let kind = l.hasPrefix("خطأ") ? "خطأ" : l.hasPrefix("لم يُلتقط") ? "لم يُلتقط"
                : l.hasPrefix("تجاوز") ? "تجاوز أقواس" : l.hasPrefix("تصحيح") ? "تصحيح" : "أخرى"
            problems.append(Problem(pos: s.pos, word: s.pos < s.words.count ? s.words[s.pos].txt : "", kind: kind, detail: l))
        }
    }

    /// At the end of a piece the reader has reached `upTo` (the word after the piece). If the
    /// app is on a red word, or clearly behind, it gets the next piece to catch up, as it would
    /// while the reader goes on. Still in the same place after that (or at the end of the text):
    /// press "reveal word" until it catches up, like a reader would; one stuck point.
    /// With a recording the reader's place isn't known, so only the red word is revealed.
    var waitingAt: Int? = nil
    func unstick(upTo: Int?, last: Bool) {
        guard s.pos < s.words.count else { return }
        let target = upTo ?? (s.pos + 1)
        let behind = target - s.pos
        guard s.words[s.pos].state == .bad || behind >= 3, behind > 0 else { waitingAt = nil; return }
        if !last && waitingAt != s.pos { waitingAt = s.pos; return }
        waitingAt = nil
        let from = s.pos
        while s.pos < min(target, s.words.count) { s.revealWord() }
        problems.append(Problem(pos: from, word: s.words[from].txt, kind: "علق",
            detail: "علق عند «\(s.words[from].txt)» (\(from)) — كُشفت \(s.pos - from) كلمة آلياً"))
        seenLog = s.log.count
    }

    if let a = audioPath {
        let ps = pieces(of: URL(fileURLWithPath: a))
        for (i, u) in ps.enumerated() {
            transcripts.append("[\(i)] " + recognise(u, into: s)); collect(); unstick(upTo: nil, last: i == ps.count - 1)
        }
    } else {
        // Group the text's lines into pieces of up to `chunkWords` words, read them one by one.
        var chunk: [String] = []
        var n = 0, ci = 0, chunkEnd = 0
        func flush(last: Bool = false) {
            guard !chunk.isEmpty else { return }
            let u = speak(chunk.joined(separator: " "), "t\(ti)c\(ci)")
            transcripts.append("[\(ci)] " + recognise(u, into: s)); collect(); unstick(upTo: chunkEnd, last: last)
            chunk = []; n = 0; ci += 1
        }
        var segWords: [Int: [Word]] = [:], segEnd: [Int: Int] = [:]
        for (i, w) in s.words.enumerated() { segWords[w.seg, default: []].append(w); segEnd[w.seg] = i + 1 }
        for seg in segWords.keys.sorted() {
            let ws = segWords[seg]!.filter { readOptional || !$0.opt }
            if ws.isEmpty { continue }
            if n + ws.count > chunkWords { flush() }
            chunk.append(ws.map { $0.txt }.joined(separator: " "))
            n += ws.count
            chunkEnd = segEnd[seg]!
        }
        flush(last: true)
    }

    let stuck = problems.filter { $0.kind == "علق" }.count
    // The app logs an error line for every heard word while stuck on one word: count each word once.
    func errPos(_ d: String) -> String {
        guard let r = d.range(of: #"\((\d+)\)"#, options: .regularExpression) else { return d }
        return String(d[r])
    }
    var seenErr = Set<String>()
    problems = problems.filter { $0.kind != "خطأ" || seenErr.insert(errPos($0.detail)).inserted }
    let errs = seenErr.count
    let missed = problems.filter { $0.kind == "لم يُلتقط" }.count
    summary.append((item.title, s.words.count, stuck, errs, missed))
    print("\(ti + 1)/\(chosen.count) \(item.title): علق \(stuck)، أخطاء \(errs)، لم يُلتقط \(missed)")

    report += "## \(item.title)\n\nالكلمات: \(s.words.count) — علق: \(stuck) — أخطاء: \(errs) — لم يُلتقط: \(missed)\n\n"
    for p in problems where p.kind != "تصحيح" && p.kind != "أخرى" { report += "- \(p.detail)\n" }
    report += "\n<details><summary>ما سمعه التعرف</summary>\n\n" + transcripts.joined(separator: "\n\n") + "\n\n</details>\n\n"
}

report += "## الملخص\n\n| النص | الكلمات | علق | أخطاء | لم يُلتقط |\n|---|---|---|---|---|\n"
for (t, w, st, e, m) in summary { report += "| \(t) | \(w) | \(st) | \(e) | \(m) |\n" }
let out = URL(fileURLWithPath: outDir).appendingPathComponent("replay-report.md")
try! report.write(to: out, atomically: true, encoding: .utf8)
print("report: \(out.path)")
try? FileManager.default.removeItem(at: tmp)
exit(0)
