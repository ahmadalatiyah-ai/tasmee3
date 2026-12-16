#if DEBUG
import SwiftUI
import Speech
import AVFoundation

/// Measuring the recogniser on recitations (debug builds only, launched with `-bench YES`).
/// Reads Documents/bench/manifest.json, written by ios/tools/bench: for each recording, the
/// pieces to send as one recognition task each (as the app does, about a minute at a time,
/// cut where an ayah ends) and the hints for each. Writes, per mode and recording, everything
/// the recogniser said as it went to Documents/bench/out/<mode>/<id>.json, so the matcher can
/// be run on it again and again on the Mac.
final class Bench: ObservableObject {
    @Published var status = "…"
    @Published var done = 0
    @Published var total = 0

    struct Piece: Codable { let start: Double; let end: Double; let hints: [String] }
    struct Job: Codable { let id: String; let file: String; let pieces: [Piece] }
    struct Manifest: Codable { let jobs: [Job]; let modes: [String] }

    static var asked: Bool { UserDefaults.standard.bool(forKey: "bench") }
    private let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("bench")

    private var lm: Any?

    /// A custom language model for the on-device recogniser built from the whole Qur'an: every
    /// ayah (long ones in pieces of twelve words) as a phrase it should expect.
    @available(iOS 17, *)
    static func quranModel(_ dir: URL) async throws -> SFSpeechLanguageModel.Configuration {
        let base = dir.appendingPathComponent("lm")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let asset = base.appendingPathComponent("quran.bin")
        let config = SFSpeechLanguageModel.Configuration(languageModel: base.appendingPathComponent("LM"),
                                                         vocabulary: base.appendingPathComponent("Vocab"))
        if !FileManager.default.fileExists(atPath: asset.path) {
            let url = Bundle.main.url(forResource: "quran", withExtension: "json")!
            let doc = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
            let data = SFCustomLanguageModelData(locale: Locale(identifier: "ar-SA"), identifier: "com.ahmad.tasmee3.quran", version: "1.0")
            for item in doc["items"] as! [[String: Any]] {
                for line in item["lines"] as! [String] {
                    let w = line.replacingOccurrences(of: "[", with: " ").replacingOccurrences(of: "]", with: " ")
                        .split(separator: " ").map { AR.stripDiacritics(String($0)) }.filter { !$0.isEmpty }
                    for st in stride(from: 0, to: w.count, by: 12) {
                        data.insert(phraseCount: .init(phrase: w[st..<min(w.count, st + 12)].joined(separator: " "), count: 10))
                    }
                }
            }
            try await data.export(to: asset)
        }
        try await SFSpeechLanguageModel.prepareCustomLanguageModel(for: asset, clientIdentifier: "com.ahmad.tasmee3", configuration: config)
        return config
    }

    @MainActor func run() async {
        UIApplication.shared.isIdleTimerDisabled = true
        let ok = await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
        guard ok else { status = "لا إذن بالتعرف على الكلام"; return }
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
              let m = try? JSONDecoder().decode(Manifest.self, from: data) else { status = "لا يوجد manifest.json"; return }
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA")) else { status = "لا يوجد معرّف عربي"; return }
        if m.modes.contains(where: { $0.contains("lm") }) {
            status = "يُبنى نموذج لغة القرآن…"
            guard #available(iOS 17, *) else { status = "نموذج اللغة يحتاج iOS 17"; return }
            do { lm = try await Bench.quranModel(dir) } catch { status = "نموذج اللغة: \(error)"; return }
        }
        await Bench.writeLocales(dir)
        total = m.jobs.count * m.modes.count
        // Jobs first, modes inside: both modes move on together.
        for job in m.jobs {
            for mode in m.modes {
                let out = dir.appendingPathComponent("out/\(mode)/\(job.id).json")
                if FileManager.default.fileExists(atPath: out.path) { done += 1; continue }
                status = "\(mode) · \(job.id)"
                let began = Date()
                let events = await recognize(rec, job: job, mode: mode)
                let doc: [String: Any] = ["id": job.id, "mode": mode, "seconds": Date().timeIntervalSince(began), "events": events]
                try? FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let d = try? JSONSerialization.data(withJSONObject: doc) { try? d.write(to: out) }
                done += 1
            }
        }
        status = "انتهى"
        try? "done".write(to: dir.appendingPathComponent("done.txt"), atomically: true, encoding: .utf8)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Which languages Apple's newer recognisers take on this device (iOS 26).
    static func writeLocales(_ dir: URL) async {
        var lines = ["SFSpeechRecognizer: " + SFSpeechRecognizer.supportedLocales().map(\.identifier).filter { $0.hasPrefix("ar") }.sorted().joined(separator: " ")]
        if #available(iOS 26, *) {
            let st = await SpeechTranscriber.supportedLocales.map(\.identifier).sorted()
            let dt = await DictationTranscriber.supportedLocales.map(\.identifier).sorted()
            lines.append("SpeechTranscriber ar: " + st.filter { $0.hasPrefix("ar") }.joined(separator: " ") + " (all \(st.count))")
            lines.append("SpeechTranscriber installed: " + (await SpeechTranscriber.installedLocales).map(\.identifier).sorted().joined(separator: " "))
            lines.append("DictationTranscriber ar: " + dt.filter { $0.hasPrefix("ar") }.joined(separator: " ") + " (all \(dt.count))")
        }
        try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("locales.txt"), atomically: true, encoding: .utf8)
    }

    /// One task for each piece, the audio sent as fast as the recogniser takes it.
    @MainActor private func recognize(_ rec: SFSpeechRecognizer, job: Job, mode: String) async -> [[String: Any]] {
        var events: [[String: Any]] = []
        guard let f = try? AVAudioFile(forReading: dir.appendingPathComponent(job.file)) else {
            return [["error": "no file \(job.file)"]]
        }
        let fmt = f.processingFormat, sr = fmt.sampleRate
        // "device-hints-x2": twice as fast as it was read
        let pace = Double(mode.split(separator: "-").last.flatMap { $0.hasPrefix("x") ? String($0.dropFirst()) : nil } ?? "") ?? 1
        for (n, p) in job.pieces.enumerated() {
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            req.taskHint = .dictation
            if mode.contains("hints") { req.contextualStrings = p.hints }
            if #available(iOS 17, *), mode.contains("lm"), let lm = lm as? SFSpeechLanguageModel.Configuration {
                req.customizedLanguageModel = lm
            }
            if mode.hasPrefix("device") {
                guard rec.supportsOnDeviceRecognition else { return [["error": "no on-device recognition"]] }
                req.requiresOnDeviceRecognition = true
            }
            let got: [[String: Any]] = await withCheckedContinuation { c in
                var list: [[String: Any]] = []
                var over = false
                let began = Date()
                let task = rec.recognitionTask(with: req) { result, error in
                    guard !over else { return }
                    if let r = result {
                        let segs = r.bestTranscription.segments
                        var ev: [String: Any] = ["piece": n, "words": segs.map { $0.substring },
                                     "times": segs.map { p.start + $0.timestamp },
                                     "final": r.isFinal, "at": Date().timeIntervalSince(began)]
                        // "-alt" modes: what else the recogniser thought it heard.
                        if mode.contains("alt") {
                            ev["alts"] = segs.map { $0.alternativeSubstrings }
                            ev["conf"] = segs.map { $0.confidence }
                            ev["nbest"] = r.transcriptions.prefix(6).map { $0.segments.map { $0.substring } }
                        }
                        list.append(ev)
                        if r.isFinal { over = true; c.resume(returning: list); return }
                    }
                    if let e = error as NSError? {
                        list.append(["piece": n, "error": "\(e.domain) \(e.code) \(e.localizedDescription)"])
                        over = true; c.resume(returning: list)
                    }
                }
                _ = task
                // The piece's audio, in tenths of a second, at `pace` times the speed it was
                // read (all at once, the on-device recogniser keeps only the last words).
                f.framePosition = AVAudioFramePosition(p.start * sr)
                let end = min(f.length, AVAudioFramePosition(p.end * sr))
                let step = AVAudioFrameCount(sr / 10)
                var bufs: [AVAudioPCMBuffer] = []
                while f.framePosition < end {
                    let k = AVAudioFrameCount(min(Int64(step), end - f.framePosition))
                    guard let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: k), (try? f.read(into: b, frameCount: k)) != nil else { break }
                    bufs.append(b)
                }
                // Three seconds of quiet after the piece, as after a reader's last word: with none
                // the server leaves out the last words.
                if mode.contains("quiet"), let z = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: step) {
                    z.frameLength = step
                    if let ch = z.floatChannelData {
                        for c in 0..<Int(fmt.channelCount) { ch[c].update(repeating: 0, count: Int(step)) }
                    }
                    for _ in 0..<30 { bufs.append(z) }
                }
                let wait = UInt64(100_000_000 / pace)
                Task.detached {
                    for b in bufs { req.append(b); try? await Task.sleep(nanoseconds: wait) }
                    req.endAudio()
                }
            }
            events += got
            status = "\(mode) · \(job.id) · \(n + 1)/\(job.pieces.count)"
        }
        return events
    }
}

struct BenchView: View {
    @StateObject private var bench = Bench()
    var body: some View {
        VStack(spacing: 16) {
            Text("قياس التسميع").font(.title2.bold())
            Text(bench.status).multilineTextAlignment(.center)
            if bench.total > 0 { ProgressView(value: Double(bench.done), total: Double(bench.total)) }
            Text("\(bench.done) / \(bench.total)")
        }
        .padding(30)
        .task { await bench.run() }
    }
}
#endif
