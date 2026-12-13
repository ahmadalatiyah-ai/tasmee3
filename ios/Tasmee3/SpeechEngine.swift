import Foundation
import Speech
import AVFoundation

/// Wraps Apple's SFSpeechRecognizer (Arabic) with automatic restarts.
final class SpeechEngine: NSObject, ObservableObject {
    @Published var listening = false
    @Published var status = ""
    /// Between the tap and the microphone opening, while the start note plays.
    private var starting = false

    /// Called on the main thread: words heard so far in the current task, and whether the task is final.
    var onWords: (([String], Bool) -> Void)?
    /// Called at the start of every recognition task; returns hint phrases (the expected text).
    var hints: (() -> [String])?
    /// Called at the start of every recognition task (reset the consumed-word counter here).
    var onTaskStart: (() -> Void)?
    var useHints = true
    var onDeviceOnly = false
    var localeID = "ar-SA"

    private var recognizer: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let lock = NSLock()
    private var generation = 0
    /// Recognition tasks in a row that failed before hearing anything.
    private var failStreak = 0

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
        starting = true
        let asked = generation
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
            Tone.start { [weak self] in
                guard let self = self, asked == self.generation else { return }
                self.starting = false
                self.open()
            }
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
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
                guard let self = self else { return }
                self.lock.lock()
                self.request?.append(buffer)
                self.lock.unlock()
            }
            self.failStreak = 0
            self.engine.prepare()
            try self.engine.start()
            self.listening = true
            self.status = "اقرأ الآن…"
            self.beginTask()
        } catch {
            self.status = "تعذّر تشغيل الميكروفون: \(error.localizedDescription)"
            self.stop()
        }
    }

    func stop() {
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
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func beginTask() {
        guard listening, let rec = recognizer else { return }
        generation += 1
        let gen = generation

        onTaskStart?()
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
                    self.onWords?(words, result.isFinal)
                    if result.isFinal { finished = true }
                }
                if let error = error {
                    finished = true
                    NSLog("Tasmee3 speech task error: %@", String(describing: error))
                    // A recogniser that can't start fails at once, forever: don't restart it
                    // in a silent loop, stop and say why.
                    if result == nil {
                        self.failStreak += 1
                        if self.failStreak >= 3 {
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
                        self.beginTask()
                    }
                }
            }
        }
    }
}
