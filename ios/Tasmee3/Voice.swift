import Foundation
import AVFoundation

/// The reader's own voice, so a word marked wrong can be heard again in «مراجعة القراءة».
/// Kept on the phone only, in the temporary folder: one file each time the microphone opens,
/// and gone when another recital starts or the app does.
final class Voice: NSObject, ObservableObject, AVAudioPlayerDelegate {
    static let key = "keepVoice"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// A moment in the recording.
    private struct Moment { let part: Int; let at: Double }
    /// When the cursor came to a word, when the word was marked wrong, and when it was passed.
    private struct Mark { var came: Moment; var wrong: Moment?; var left: Moment? }
    private struct Clip { let part: Int; let from: Double; let to: Double }

    /// First word of the run being played.
    @Published private(set) var playing: Int?

    private let lock = NSLock()
    private var file: AVAudioFile?
    private var seconds = 0.0
    private var part = -1
    private var marks: [Int: Mark] = [:]
    private var lastPos = 0
    private var player: AVAudioPlayer?
    private var ends: Timer?

    private let dir: URL
    private func url(_ part: Int) -> URL { dir.appendingPathComponent("\(part).m4a") }

    /// `folder`: in the temporary folder; a test keeps one for each question.
    init(folder: String = "voice") {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(folder, isDirectory: true)
        super.init()
        clear()
    }

    /// Forgets everything recorded.
    func clear() {
        stopPlaying()
        lock.lock()
        file = nil; seconds = 0; part = -1
        lock.unlock()
        marks = [:]; lastPos = 0
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: recording

    /// The microphone is about to open for `s`.
    func begin(_ format: AVAudioFormat, _ s: Session) {
        stopPlaying()
        guard Voice.on else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
                                       AVNumberOfChannelsKey: format.channelCount]
        lock.lock()
        part += 1
        seconds = 0
        file = try? AVAudioFile(forWriting: url(part), settings: settings,
                                commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        lock.unlock()
        lastPos = s.pos
        if let n = now { marks[s.pos] = Mark(came: n, wrong: marks[s.pos]?.wrong, left: nil) }
    }

    /// From the microphone's own thread.
    func add(_ b: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let f = file, (try? f.write(from: b)) != nil else { return }
        seconds += Double(b.frameLength) / b.format.sampleRate
    }

    /// The microphone closed: the file can only be played once it is finished.
    func end() {
        lock.lock()
        file = nil
        lock.unlock()
    }

    private var now: Moment? {
        lock.lock()
        defer { lock.unlock() }
        return file == nil ? nil : Moment(part: part, at: seconds)
    }

    /// After every change the matcher makes: which words were passed or marked wrong just now.
    func note(_ s: Session) {
        guard let n = now, s.pos <= s.words.count else { return }
        if s.pos < lastPos { lastPos = s.pos }
        if s.pos > lastPos {
            let came = marks[lastPos]?.came ?? n
            for i in lastPos..<s.pos { marks[i] = Mark(came: came, wrong: marks[i]?.wrong, left: n) }
            lastPos = s.pos
            marks[s.pos] = Mark(came: n, wrong: nil, left: nil)
        }
        guard s.pos < s.words.count else { return }
        if s.words[s.pos].state != .bad { marks[s.pos]?.wrong = nil }
        else if marks[s.pos]?.wrong == nil { marks[s.pos]?.wrong = n }
    }

    // MARK: listening

    /// `ids`, in order, split where the recording of one ends and another's begins: words the
    /// app jumped over together share one.
    func runs(_ ids: [Int]) -> [[Int]] {
        var out: [[Int]] = []
        for i in ids where marks[i]?.left != nil || marks[i]?.wrong != nil {
            if let p = out.last?.last, p == i - 1, let a = marks[p]?.left, let b = marks[i]?.left,
               a.part == b.part, a.at == b.at { out[out.count - 1].append(i) } else { out.append([i]) }
        }
        return out
    }

    /// The results come a moment after the voice (the Arabic sounds engine, some seconds), so the clip
    /// starts well before the cursor got to the word.
    private func clip(_ run: [Int]) -> Clip? {
        guard let i = run.first, let m = marks[i],
              let e = run.count == 1 ? (m.wrong ?? m.left) : m.left else { return nil }
        let came = m.came.part == e.part ? m.came.at : 0
        return Clip(part: e.part, from: max(0, came - 5, e.at - 10), to: e.at + 1.5)
    }

    func toggle(_ run: [Int]) {
        if playing == run.first { stopPlaying(); return }
        stopPlaying()
        guard let c = clip(run) else { return }
        #if DEBUG
        NSLog("Tasmee3 clip %@ part %d: %.1f-%.1f", String(describing: run), c.part, c.from, c.to)
        #endif
        do {
            // Heard even when the phone is on silent: the reader asked for it.
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let p = try AVAudioPlayer(contentsOf: url(c.part))
            p.delegate = self
            p.currentTime = min(c.from, max(0, p.duration - 0.5))
            guard p.play() else { return }
            player = p
            playing = run.first
            ends = Timer.scheduledTimer(withTimeInterval: max(1, c.to - c.from), repeats: false) { [weak self] _ in self?.stopPlaying() }
        } catch {
            NSLog("Tasmee3 voice: %@", String(describing: error))
        }
    }

    func stopPlaying() {
        ends?.invalidate(); ends = nil
        guard player != nil else { return }
        player?.stop(); player = nil
        playing = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        if p === player { stopPlaying() }
    }
}
