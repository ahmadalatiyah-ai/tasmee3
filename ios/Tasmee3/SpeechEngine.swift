import Foundation
import Speech
import AVFoundation

/// Wraps Apple's SFSpeechRecognizer (Arabic) with automatic restarts.
final class SpeechEngine: NSObject, ObservableObject {
    @Published var listening = false
    @Published var status = ""
    /// Between the tap and the microphone opening, while the start note plays.
    @Published private(set) var starting = false

    /// Called on the main thread: words heard so far in the current task, and whether the task is final.
    var onWords: (([String], Bool) -> Void)?
    /// Called at the start of every recognition task; returns hint phrases (the expected text).
    var hints: (() -> [String])?
    /// Called at the start of every recognition task (reset the consumed-word counter here).
    var onTaskStart: (() -> Void)?
    var useHints = true
    /// The microphone opened with this format / gave a buffer (on its own thread) / closed.
    var onOpen: ((AVAudioFormat) -> Void)?
    var onAudio: ((AVAudioPCMBuffer) -> Void)?
    var onClose: (() -> Void)?
    var onDeviceOnly = false
    var localeID = "ar-SA"
    /// Apple's recogniser hears the words; off when another (Tilawa) takes the audio from `onAudio`.
    var recognize = true
    /// While another takes the audio, Apple's recogniser hears it too, as a second opinion
    /// (`SecondEar`): its words go to `onSecond`, never to `onWords`. Set in `beforeStart`.
    var wantSecond = false
    var onSecond: (([String], Bool) -> Void)?
    var onSecondTask: (() -> Void)?
    /// Called as the microphone is asked for: set `recognize` here.
    var beforeStart: (() -> Void)?
    /// What listening waits for before it starts (Tilawa loading), as the words to show
    /// meanwhile; nil once there is nothing to wait for.
    var waitingFor: (() -> String?)?

    private var recognizer: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let lock = NSLock()
    private var generation = 0
    /// Recognition tasks in a row that failed before hearing anything.
    private var failStreak = 0

    override init() {
        super.init()
        // A call or a headset coming or going stops the audio engine by itself: say so, rather
        // than go on showing that we listen.
        let n = NotificationCenter.default
        n.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { self?.cutOff() }
        }
        n.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let why = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init)
            if why == .newDeviceAvailable || why == .oldDeviceUnavailable { self?.cutOff() }
        }
        n.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            if self?.engine.isRunning == false { self?.cutOff() }
        }
    }

    private func cutOff() {
        // (Only while listening: stop() also lets go of the audio session, which may be the reciter's.)
        guard listening else { return }
        stop()
        status = "توقف الاستماع. اضغط للمتابعة."
    }

    func authorize(_ done: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { auth in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async { done(auth == .authorized && granted) }
            }
        }
    }

    func toggle() {
        if listening || starting { stop() } else { start() }
    }

    func start() {
        guard !listening, !starting else { return }
        beforeStart?()
        starting = true
        let asked = generation
        // Asked again in a moment, until what it waits for is ready (or the reader stops it).
        if let wait = waitingFor?() {
            status = wait
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self = self, self.starting, !self.listening, asked == self.generation else { return }
                self.starting = false
                self.start()
            }
            return
        }
        if status.hasPrefix("يُ") { status = "" }
        if !recognize {
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, !self.listening, asked == self.generation else { return }
                    self.starting = false
                    guard granted else { self.status = "لم يُسمح بالميكروفون. فعّله من الإعدادات."; return }
                    self.open()
                }
            }
            return
        }
        authorize { [weak self] ok in
            // Stopped (screen closed, next question) before the permission answer came.
            guard let self = self, !self.listening, asked == self.generation else { return }
            guard ok else {
                self.starting = false
                self.status = "لم يُسمح بالميكروفون أو التعرف على الكلام. فعّلهما من الإعدادات."
                return
            }
            self.recognizer = SFSpeechRecognizer(locale: Locale(identifier: self.localeID))
            guard let rec = self.recognizer, rec.isAvailable else {
                self.starting = false
                self.status = "التعرف على الكلام غير متاح الآن (تحقق من الإنترنت)."
                return
            }
            self.starting = false
            self.open()
        }
    }

    private func open() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            // Off by default while recording: without it a wrong word neither buzzes nor sounds.
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let input = self.engine.inputNode
            let format = input.outputFormat(forBus: 0)
            // (The second opinion: only if the reader has already allowed it, and it is there.)
            if !recognize {
                recognizer = wantSecond && SFSpeechRecognizer.authorizationStatus() == .authorized
                    ? SFSpeechRecognizer(locale: Locale(identifier: localeID)) : nil
                if recognizer?.isAvailable != true { recognizer = nil }
            }
            #if DEBUG
            // `-micFile reading.wav`: reads from a file instead of the microphone, for testing.
            if let path = UserDefaults.standard.string(forKey: "micFile") { try play(path); return }
            #endif
            self.onOpen?(format)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let self = self else { return }
                self.heard(buffer)
            }
            self.failStreak = 0
            self.engine.prepare()
            try self.engine.start()
            self.listening = true
            LogFile.write("تشغيل الميكروفون" + (self.onDeviceOnly ? " (على الجهاز فقط)" : ""))
            self.status = "اقرأ الآن…"
            if !self.recognize { self.onTaskStart?() }
            self.beginTask()
            Tone.ready()
        } catch {
            self.status = "تعذّر تشغيل الميكروفون: \(error.localizedDescription)"
            self.stop()
        }
    }

    private func heard(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        request?.append(buffer)
        lock.unlock()
        onAudio?(buffer)
    }

    #if DEBUG
    private func play(_ path: String) throws {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let f = try AVAudioFile(forReading: path.hasPrefix("/") ? URL(fileURLWithPath: path) : docs.appendingPathComponent(path))
        onOpen?(f.processingFormat)
        failStreak = 0
        listening = true
        status = "اقرأ الآن…"
        // `-micWords "…"`: what was heard, spread over the file; the simulator has no recogniser.
        let words = UserDefaults.standard.string(forKey: "micWords")?.split(separator: " ").map(String.init) ?? []
        if words.isEmpty { beginTask() } else { onTaskStart?() }
        var fed = 0
        let step = AVAudioFrameCount(f.processingFormat.sampleRate / 10)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] t in
            guard let self, self.listening, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: step) else { t.invalidate(); return }
            if f.framePosition < f.length { try? f.read(into: b, frameCount: step) }
            else { b.frameLength = step }   // silence
            self.heard(b)
            let due = min(words.count, Int(Double(f.framePosition) / Double(f.length) * Double(words.count + 1)))
            if due > fed { fed = due; self.onWords?(Array(words.prefix(due)), false) }
        }
    }
    #endif

    func stop() {
        if listening { LogFile.write("إيقاف الميكروفون") }
        generation += 1
        listening = false
        starting = false
        if status == "اقرأ الآن…" { status = "" }
        lock.lock()
        request?.endAudio()
        request = nil
        lock.unlock()
        task?.cancel()
        task = nil
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        onClose?()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func beginTask() {
        guard listening, recognize || wantSecond, let rec = recognizer else { return }
        generation += 1
        let gen = generation

        if recognize { onTaskStart?() } else { onSecondTask?() }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.taskHint = .dictation
        if useHints, let h = hints?() { req.contextualStrings = h }
        if onDeviceOnly && rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }

        lock.lock()
        request?.endAudio()
        request = req
        lock.unlock()

        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, gen == self.generation else { return }
                var finished = false
                if let result = result {
                    let words = result.bestTranscription.segments.map { $0.substring }
                    if !words.isEmpty { self.failStreak = 0 }
                    if self.recognize { self.onWords?(words, result.isFinal) } else { self.onSecond?(words, result.isFinal) }
                    if result.isFinal { finished = true }
                }
                if let error = error {
                    finished = true
                    NSLog("Tasmee3 speech task error: %@", String(describing: error))
                    let e = error as NSError
                    LogFile.write("انقطع التعرف (\(e.domain) \(e.code)): \(e.localizedDescription)")
                    // A recogniser that can't start fails at once, forever: don't restart it
                    // in a silent loop, stop and say why.
                    if result == nil {
                        self.failStreak += 1
                        if self.failStreak >= 3 {
                            // (The second opinion goes quiet; the reading goes on.)
                            if !self.recognize { self.wantSecond = false; return }
                            self.stop()
                            self.status = "التعرف على الكلام لا يعمل على هذا الجهاز الآن."
                            return
                        }
                    }
                }
                if finished && self.listening {
                    // the task ends after about a minute or a long pause: start a new one
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                        guard let self = self, self.listening, gen == self.generation else { return }
                        LogFile.write("استئناف الاستماع")
                        self.beginTask()
                    }
                }
            }
        }
    }
}
