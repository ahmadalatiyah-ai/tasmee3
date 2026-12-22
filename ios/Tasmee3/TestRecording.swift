#if DEBUG
import Foundation
import AVFoundation

/// For now, while the listening is being tested: each time the microphone opens, the reading is
/// kept in Documents/test-recordings (a .caf and a .json of the text and what the app marked),
/// to be taken off the device and replayed on the Mac. Off unless the reader turns it on; to be
/// removed when the tests are done.
final class TestRecording {
    static let key = "testRecording"
    static var on: Bool { UserDefaults.standard.bool(forKey: key) }
    static let shared = TestRecording()

    private let lock = NSLock()
    private var file: AVAudioFile?
    private var name = ""
    private var info: [String: Any] = [:]
    private var seconds = 0.0
    private var began = Date()
    private var stream: [[Any]] = []

    static var dir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("test-recordings", isDirectory: true)
    }

    /// The microphone is about to open for `s`, reading `item`.
    func begin(_ format: AVAudioFormat, _ s: Session, _ item: TextItem?, tilawa: Bool) {
        end(s)
        guard TestRecording.on else { return }
        try? FileManager.default.createDirectory(at: TestRecording.dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let title = (item?.title ?? "").replacingOccurrences(of: "/", with: "-")
        let n = "\(f.string(from: Date()))_\(title)"
        // Plain 16-bit samples: a CAF of these stays readable up to the last buffer even if the
        // app is closed before the file is (a compressed one doesn't).
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate,
                                       AVNumberOfChannelsKey: format.channelCount, AVLinearPCMBitDepthKey: 16,
                                       AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        let w = try? AVAudioFile(forWriting: TestRecording.dir.appendingPathComponent(n + ".caf"), settings: settings,
                                 commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        lock.lock()
        file = w; name = n; seconds = 0; began = Date(); stream = []
        lock.unlock()
        info = ["title": item?.title ?? "", "cat": item?.cat ?? "", "quran": s.quran, "strict": s.strict,
                "engine": tilawa ? (!s.quran && ArabicEar.enabled ? "arabic-ear" : "tilawa") : "apple", "startWord": s.pos, "started": n,
                "text": s.words.map(\.txt)]
        write(n, info)
        LogFile.write("تسجيل للاختبار: بدأ \(n)")
    }

    /// From the microphone's own thread.
    func add(_ b: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let f = file, (try? f.write(from: b)) != nil else { return }
        seconds += Double(b.frameLength) / b.format.sampleRate
    }

    /// The letters the Arabic model wrote, with when (seconds from the start): what `tools/phoneme-replay` reads.
    func letters(_ s: String) {
        lock.lock(); defer { lock.unlock() }
        if file != nil { stream.append([(Date().timeIntervalSince(began) * 100).rounded() / 100, s]) }
    }

    /// The microphone closed: the file is finished, and what the app marked is written beside it.
    func end(_ s: Session) {
        lock.lock()
        let had = file != nil, n = name, secs = seconds
        file = nil
        lock.unlock()
        guard had else { return }
        var i = info
        i["seconds"] = secs
        lock.lock(); i["stream"] = stream; stream = []; lock.unlock()
        i["endWord"] = s.pos
        i["marked"] = s.words.map { w -> String in
            switch w.state {
            case .hidden: return "-"
            case .shown: return w.revealed ? "revealed" : w.wrong ? "wrong" : "ok"
            case .bad: return "bad"
            case .skipped: return "skipped"
            case .missed: return "missed"
            }
        }
        write(n, i)
        LogFile.write("تسجيل للاختبار: انتهى \(n) (\(Int(secs)) ثانية)")
    }

    private func write(_ n: String, _ i: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: i, options: [.prettyPrinted]) {
            try? d.write(to: TestRecording.dir.appendingPathComponent(n + ".json"))
        }
    }

    /// How many readings are kept.
    static var count: Int {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".caf") }.count
    }
}
#endif
