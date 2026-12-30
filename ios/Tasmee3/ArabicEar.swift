import Foundation
import AVFoundation
import Tilawa

/// On trial: du'a and ziyarat heard by an Arabic phoneme model (zipformer_p-arabic-v2: free for
/// apps that are free, credited in ArabicModel/README.md), on the device, in place of Tilawa and of
/// Apple's recogniser. It writes the sounds said, whatever the words are, so a word said for
/// another is heard as what it was; `PhonemeFeed` lays its letters against the text for `Session`.
/// The model (73 MB) comes inside the app; nothing is sent anywhere.
@MainActor
final class ArabicEar {
    static let shared = ArabicEar()

    nonisolated static let file = "zipformer_p_arabic_v2.int8.onnx"
    nonisolated static var folder: URL { Bundle.main.bundleURL.appendingPathComponent("ArabicModel") }
    /// The model is in this build (it isn't in the public repository).
    nonisolated static var shipped: Bool { FileManager.default.fileExists(atPath: folder.appendingPathComponent(file).path) }
    /// Read in the settings (on by default where the model is).
    nonisolated static var enabled: Bool { shipped && (UserDefaults.standard.object(forKey: "arabicEar") as? Bool ?? true) }

    /// The Qur'an's second opinion is this model's, not Apple's (`PhonemeSecond`; on by default where the model is).
    nonisolated static var secondEnabled: Bool { shipped && (UserDefaults.standard.object(forKey: "arabicSecond") as? Bool ?? true) }

    private(set) var ready = false
    private var loading = false
    /// Used on `queue` only.
    private nonisolated(unsafe) var model: ArabicPhonemes?
    private let queue = DispatchQueue(label: "arabic-ear", qos: .userInitiated)

    private var feed: PhonemeFeed?
    private var second: PhonemeSecond?
    private weak var reading: Session?
    private var timer: Timer?
    private var seen = 0

    /// Whether audio is wanted, and the converter to the model's 16 kHz (guarded by `lock`).
    private let lock = NSLock()
    private nonisolated(unsafe) var active = false
    private nonisolated(unsafe) var converter: AVAudioConverter?
    private nonisolated let wanted = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

    /// Loads the model, in the background (about a second).
    func prepare() {
        guard Self.shipped, !ready, !loading else { return }
        loading = true
        LogFile.write("أصوات: تحميل المحرك")
        queue.async {
            let m = try? ArabicPhonemes(folder: Self.folder, file: Self.file)
            self.model = m
            DispatchQueue.main.async {
                self.loading = false
                self.ready = m != nil
                LogFile.write(m != nil ? "أصوات: جاهز" : "أصوات: تعذّر التحميل")
            }
        }
    }

    /// Starts following the reader of a du'a from where `reading` is.
    func start(_ reading: Session, atOnce: Bool = false, onWords: @escaping ([String], Bool) -> Void, onTaskStart: @escaping () -> Void) {
        self.reading = reading
        reading.exactInput = true
        let f = PhonemeFeed(words: reading.words, quran: reading.quran)
        f.expected = { [weak reading] in reading?.pos ?? 0 }
        f.held = { [weak reading] in reading.map { $0.pos < $0.words.count && $0.words[$0.pos].state == .bad } ?? false }
        f.lenient = !reading.strict
        f.onGoOn = { [weak reading] p, read in reading?.goOn(to: p, read: read) }
        f.onBegin = { [weak reading] p in reading?.begin(at: p) }
        f.onFound = { [weak reading] p in reading?.found(at: p) }
        f.atOnce = atOnce
        f.onWords = onWords
        f.onTaskStart = onTaskStart
        #if DEBUG
        PhonemeFeed.debug = true
        #endif
        feed = f; seen = 0
        onTaskStart()
        queue.async { self.model?.reset() }
        lock.lock(); active = true; converter = nil; lock.unlock()
        LogFile.write("أصوات: بدء من الموضع \(reading.pos)\(reading.strict ? " (دقيق)" : "")")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
            Task { @MainActor in ArabicEar.shared.tick() }
        }
    }

    /// The Qur'an, while Tilawa follows `reading`: `onWrong` for a word heard as another word.
    func startSecond(_ reading: Session, onWrong: @escaping (Int) -> Bool) {
        let e = PhonemeSecond(words: reading.words)
        e.pos = { [weak reading] in reading?.pos ?? 0 }
        e.held = { [weak reading] in reading.map { $0.pos < $0.words.count && $0.words[$0.pos].state == .bad } ?? false }
        e.onWrong = onWrong
        #if DEBUG
        PhonemeFeed.debug = true
        #endif
        second = e; seen = 0
        queue.async { self.model?.reset() }
        lock.lock(); active = true; converter = nil; lock.unlock()
        LogFile.write("أصوات: رأي ثانٍ من الموضع \(reading.pos)")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
            Task { @MainActor in ArabicEar.shared.tick() }
        }
    }

    private func tick() {
        if let e = second { e.tick(); flushLog(e.log) }
        guard let f = feed else { return }
        // («دقيق» can be turned on or off while the reader recites.)
        if let r = reading { f.lenient = !r.strict }
        f.tick()
        flushLog(f)
    }

    private func flushLog(_ f: PhonemeFeed) { flushLog(f.log) }
    private func flushLog(_ log: [String]) {
        for line in log.dropFirst(seen) { LogFile.write("أصوات: \(line)") }
        seen = log.count
    }

    /// From the microphone's thread.
    nonisolated func push(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        guard active else { lock.unlock(); return }
        if converter == nil || converter?.inputFormat != buffer.format { converter = AVAudioConverter(from: buffer.format, to: wanted) }
        let c = converter
        lock.unlock()
        // (Converted here: the tap's buffer is the engine's to use again.)
        guard let c, buffer.frameLength > 0,
              let out = AVAudioPCMBuffer(pcmFormat: wanted, frameCapacity: AVAudioFrameCount(Double(buffer.frameLength) * 16000 / buffer.format.sampleRate) + 64) else { return }
        var given = false
        var error: NSError?
        c.convert(to: out, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, out.frameLength > 0, let data = out.floatChannelData else { return }
        let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(out.frameLength)))
        queue.async {
            guard let s = try? self.model?.push(samples), !s.isEmpty else { return }
            DispatchQueue.main.async {
                #if DEBUG
                if self.feed != nil || self.second != nil { LogFile.write("أصوات: سُمع \(s)") }
                #endif
                if let e = self.second { e.hear(s); self.flushLog(e.log) }
                guard let f = self.feed else { return }
                TestRecording.shared.letters(s)
                f.hear(s)
                self.flushLog(f)
            }
        }
    }

    func stop() {
        lock.lock(); active = false; lock.unlock()
        timer?.invalidate(); timer = nil
        if let f = feed { f.finish(); flushLog(f) }
        feed = nil; second = nil
        reading?.exactInput = false
        reading = nil
    }
}
