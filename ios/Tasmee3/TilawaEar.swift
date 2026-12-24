import Foundation
import AVFoundation
import Tilawa

/// Recognition of the Qur'an with Tilawa (tilawa.dev: code MIT, model CC BY 4.0, credited in
/// the settings), on the device, in place of Apple's recogniser, which gets a third of the
/// Qur'an's words wrong. The model (about 25 MB, with the Qur'an's text about 33 MB) is
/// downloaded once, the first time a surah is read, and kept; after that no internet is needed.
/// Nothing is sent to Tilawa (its usage counts are turned off).
@MainActor
final class TilawaEar: ObservableObject {
    static let shared = TilawaEar()

    enum State: Equatable { case none, loading(Double), ready, failed(String) }
    @Published private(set) var state: State = .none

    /// Read in the settings: Tilawa for the Qur'an (on by default).
    nonisolated static var enabled: Bool { UserDefaults.standard.object(forKey: "tilawaQuran") as? Bool ?? true }
    /// Read in the settings: Tilawa for du'a and ziyarat too (on trial, on by default).
    nonisolated static var duaEnabled: Bool { UserDefaults.standard.object(forKey: "tilawaDua") as? Bool ?? true }

    /// The text besides the Qur'an that Tilawa was given with it (TilawaText), if any: one at a
    /// time, since many ziyarat share their phrases and Tilawa loses its place among them.
    private var dua: TextItem?
    /// What Tilawa is wanted for, while it loads: to load again if that changed meanwhile.
    private var wanted: TextItem?

    private var tilawa: Tilawa?
    private var session: TilawaSession?
    private var feed: TilawaFeed?
    private var events: Task<Void, Never>?
    private var timer: Timer?
    private var surah = 0
    private var loggedLine = -1
    /// Where `Session` has been waiting, since when, and how many words Tilawa has put the
    /// reader on meanwhile: reading on and on at a word that doesn't move is Tilawa having lost
    /// the reader's place, and it finds it again when started afresh there.
    private var waitPos = -1, waitSince = Date(), waitMoves = 0, waitTries = 0
    private var lastWord: WordRef?
    private var lastState = ""
    private var wentBack = false
    private var loggedPos = -1
    // (Off, `lostTries` 0: on the phone it fired just as the reader went back to say the word
    // they were stopped at, and a word said alone to a session just started is never found:
    // "as if the microphone were off". The feed's own rules now take the word read again.)
    static let lostAfter = 8.0, lostMoves = 5, lostTries = 0
    private weak var reading: Session?
    private var item: TextItem?
    private var onWords: (([String], Bool) -> Void)?
    private var onTaskStart: (() -> Void)?
    /// The session audio goes to, read from the microphone's thread.
    private nonisolated(unsafe) var sink: TilawaSession?
    private let lock = NSLock()

    var ready: Bool { state == .ready }

    /// Loads the model (downloading it the first time), in the background: with `item`'s text
    /// when it is a du'a or ziyara Tilawa is to hear; loaded again for another one.
    func prepare(_ item: TextItem? = nil) {
        let want = item.flatMap { $0.marks == nil && Self.duaEnabled ? $0 : nil }
        wanted = want
        if let t = tilawa {
            guard let want, want.title != dua?.title || want.lines != dua?.lines, session == nil else { return }
            tilawa = nil; dua = nil; state = .none
            Task { await t.dispose() }
        }
        guard !isLoading else { return }
        state = .loading(0)
        LogFile.write("تلاوة: تحميل المحرك" + (want.map { " مع «\($0.title)»" } ?? ""))
        var options = TilawaOptions(tier: .lite, telemetry: false) { p in
            Task { @MainActor in TilawaEar.shared.progress(p.fraction) }
        }
        // The model comes inside the app (the TilawaModel folder); downloaded only if it isn't there.
        let shipped = Bundle.main.bundleURL.appendingPathComponent("TilawaModel")
        options.cacheDirectory = FileManager.default.fileExists(atPath: shipped.appendingPathComponent("reference/ref-v3.json").path)
            ? shipped
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("tilawa")
        if let want { options.extraAyahs = TilawaText.ayahs([want]) }
        Task {
            do {
                let t = try await Tilawa.create(options)
                self.dua = want
                self.tilawa = t
                self.state = .ready
                LogFile.write("تلاوة: جاهز (\(t.model.id))")
                if let w = self.wanted, w.title != want?.title { self.prepare(w) }
            } catch {
                self.state = .failed(error.localizedDescription)
                LogFile.write("تلاوة: تعذّر التحميل: \(error.localizedDescription)")
            }
        }
    }

    private var isLoading: Bool { if case .loading = state { return true } else { return false } }
    private func progress(_ f: Double) { if isLoading { state = .loading(f) } }

    /// For each line of a text Tilawa follows: its surah and ayah (0 for a basmala).
    func refs(_ item: TextItem) -> [(surah: Int, ayah: Int)]? {
        if item.marks == nil, let d = dua, d.title == item.title, d.lines == item.lines {
            return d.lines.indices.map { (TilawaText.firstSurah, $0 + 1) }
        }
        return Self.quranRefs(item)
    }

    /// For each line of a Qur'an text: its surah and ayah (0 for a basmala).
    static func quranRefs(_ item: TextItem) -> [(surah: Int, ayah: Int)]? {
        guard let marks = item.marks else { return nil }
        let surahs = Catalog.quran().filter { $0.part == nil }
        if item.part == nil {
            guard let n = surahs.firstIndex(where: { $0.title == item.title }) else { return nil }
            return marks.map { (n + 1, $0) }
        }
        var n = 0
        var out: [(Int, Int)] = []
        for (i, m) in marks.enumerated() {
            if let h = item.heads?[i], !h.isEmpty, let k = surahs.firstIndex(where: { $0.title == h }) { n = k + 1 }
            out.append((n, m))
        }
        return n == 0 ? nil : out
    }

    /// Starts following the reader of `item` from where `reading` is.
    func start(_ reading: Session, _ item: TextItem, onWords: @escaping ([String], Bool) -> Void, onTaskStart: @escaping () -> Void) {
        self.reading = reading; self.item = item
        self.onWords = onWords; self.onTaskStart = onTaskStart
        reading.exactInput = true
        secondEar = nil
        if item.marks != nil, SecondEar.enabled, ArabicEar.secondEnabled, ArabicEar.shared.ready {
            // (On trial: the Arabic phoneme model's, where this build has it, not Apple's.)
            ArabicEar.shared.startSecond(reading) { [weak self] i in
                guard let self, let f = self.feed, f.wrong(word: i, by: "محرك الأصوات سمعها كلمة أخرى") else { return false }
                LogFile.write("رأي ثانٍ (أصوات): «\(reading.words[i].txt)»")
                return true
            }
        } else if item.marks != nil, SecondEar.enabled {
            let e = SecondEar(words: reading.words)
            e.pos = { [weak reading] in reading?.pos ?? 0 }
            e.held = { [weak reading] in
                guard let r = reading, r.pos < r.words.count else { return false }
                return r.words[r.pos].state == .bad
            }
            e.onWrong = { [weak self] i, x in
                guard let self, let f = self.feed, f.wrong(word: i) else { return false }
                LogFile.write("رأي ثانٍ: «\(reading.words[i].txt)» سُمعت «\(x)»")
                return true
            }
            secondEar = e
        }
        lock.lock(); recent = []; recentFrames = 0; lock.unlock()
        begin()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { _ in
            Task { @MainActor in TilawaEar.shared.tick() }
        }
    }

    /// `again`: started afresh at the word the reader is stopped at.
    /// Apple's recogniser, hearing the Qur'an as a second opinion (see `SecondEar`).
    private var secondEar: SecondEar?
    func second(_ words: [String], _ final: Bool) {
        #if DEBUG
        LogFile.write("آبل\(final ? " (نهائي)" : ""): \(words.suffix(7).joined(separator: " "))")
        #endif
        secondEar?.heard(words, final: final)
    }
    func secondTask() { secondEar?.taskStarted() }

    /// `heard`: what the microphone heard so far is given to Tilawa again (the reader began at
    /// an ayah further on: Tilawa checks their words only in a passage that starts there).
    private func begin(again: Bool = false, heard: Bool = false) {
        guard let t = tilawa, let reading, let item, let refs = refs(item), !reading.words.isEmpty else { return }
        let at = min(reading.pos, reading.words.count - 1)
        let line = reading.words[at].seg
        guard line < refs.count else { return }
        let s = refs[line].surah
        let ayahs = refs.filter { $0.surah == s && $0.ayah > 0 }.map(\.ayah)
        guard let last = ayahs.max(), let first = ayahs.min() else { return }
        let from = max(first, refs[line].ayah)
        surah = s
        let f = TilawaFeed(words: reading.words, refs: refs, from: at, stopped: again || reading.words[at].state == .bad)
        if !again { waitTries = 0 }
        waitPos = reading.pos; waitSince = Date(); waitMoves = 0; lastWord = nil; wentBack = again
        f.onWords = { [weak self] w, fin in self?.onWords?(w, fin) }
        f.onTaskStart = { [weak self] in self?.onTaskStart?() }
        f.expected = { [weak reading] in reading?.pos ?? -1 }
        f.onBack = { [weak reading] p in reading?.back(to: p) }
        // (A du'a, not in strict recitation: a word said wrong is marked, and the reader goes on.)
        f.lenient = s > 114 && !reading.strict
        f.onGoOn = { [weak reading] p, read in reading?.goOn(to: p, read: read) }
        f.onMark = { [weak reading] w in reading?.markWrong(w) }
        f.held = { [weak reading] in reading.map { $0.pos < $0.words.count && $0.words[$0.pos].state == .bad } ?? false }
        f.onBegin = { [weak self, weak reading] p in
            guard let reading, let self else { return }
            reading.begin(at: p)
            guard reading.pos == p else { return }
            Task { @MainActor in
                guard self.feed === f else { return }
                self.end(flush: false)
                self.begin(heard: true)
            }
        }
        feed = f
        onTaskStart?()
        LogFile.write(s > 114 ? "تلاوة: بدء «\(item.title)» من السطر \(from) إلى \(last)" : "تلاوة: بدء سورة \(s) من الآية \(from) إلى \(last)")
        Task {
            do {
                // (The Qur'an: a slip is decided as the next word begins, not 2.5 s later, when the
                // reader is five words on.)
                let ts = try await t.startMemorization(Passage(surah: s, fromAyah: from, toAyah: last),
                                                       policy: s > 114 ? nil : SessionPolicy(confirm: .nextWord))
                guard self.feed === f else { ts.dispose(); return }
                self.session = ts
                self.lock.lock()
                if heard { for b in self.recent { ts.pushAudio(b) } }
                self.sink = ts
                self.lock.unlock()
                self.events = Task { [weak self] in
                    do {
                        for try await e in ts.events { self?.handle(e, f) }
                    } catch {
                        LogFile.write("تلاوة: انقطع: \(error.localizedDescription)")
                    }
                }
            } catch {
                LogFile.write("تلاوة: تعذّر البدء: \(error.localizedDescription)")
            }
        }
    }

    private func handle(_ e: TilawaEvent, _ f: TilawaFeed) {
        guard f === feed else { return }
        let before = f.log.count
        switch e {
        case .position(let p):
            #if DEBUG
            // (Each place Tilawa puts the reader, for reading the log of a recital that went wrong.)
            if let o = p.observed.first, o.word != lastWord || p.state.rawValue != lastState {
                LogFile.write("تلاوة: \(p.state.rawValue) \(o.word.ayah):\(o.word.word) من \(o.span.start.ayah):\(o.span.start.word)")
            }
            lastState = p.state.rawValue
            #endif
            // (Not yet sure where the reader is: only the basmala, which it hears as al-Fatiha's.)
            if p.state == .locked, let w = p.observed.first?.word, w != lastWord {
                if let l = lastWord, l.surah == w.surah, (w.ayah, w.word) < (l.ayah, l.word) { wentBack = true }
                lastWord = w
                // (Counted once the reader has gone back, to any word, since the place stopped
                // moving: reading on past a stop they haven't noticed yet isn't being stuck.)
                if f.atOrPast(.init(surah: w.surah, ayah: w.ayah, word: w.word)) { if wentBack { waitMoves += 1 } } else { wentBack = true }
            }
            if let o = p.state == .locked ? p.observed.first : (p.observed.first(where: { $0.word.surah == 1 && $0.word.ayah == 1 }) ?? p.observed.first(where: { $0.word.surah > 114 })) {
                let w = o.word, s = o.span.start
                f.position(.init(surah: w.surah, ayah: w.ayah, word: w.word), start: .init(surah: s.surah, ayah: s.ayah, word: s.word),
                           locked: p.state == .locked, timeMs: p.timeMs)
            }
        case .checker(let c):
            f.checker(id: c.id, .init(surah: c.location.surah, ayah: c.location.ayah, word: c.location.word),
                      state: c.state.rawValue, kind: c.errorClass.rawValue, expected: c.expected, observed: c.observed)
        default: break
        }
        for line in f.log.dropFirst(before) { LogFile.write("تلاوة: \(line)") }
        #if DEBUG
        if let r = reading, r.pos != loggedPos { loggedPos = r.pos; LogFile.write("تلاوة: ← \(r.pos)") }
        #endif
        if let r = reading, r.pos < r.words.count, r.words[r.pos].seg != loggedLine {
            loggedLine = r.words[r.pos].seg
            LogFile.write("تلاوة: الموضع \(r.pos)، السطر \(loggedLine)، أخطاء \(r.errs)")
        }
        nextSurah()
    }

    /// In a juz': the reader reached the next surah, which Tilawa follows in a session of its own.
    private func nextSurah() {
        guard let reading, let item, let refs = refs(item), reading.pos < reading.words.count else { return }
        let seg = reading.words[reading.pos].seg
        guard seg < refs.count, refs[seg].surah != surah, refs[seg].surah != 0 else { return }
        end()
        begin()
    }

    private func tick() {
        guard let f = feed else { return }
        let before = f.log.count
        // («دقيق» can be turned on or off while the reader recites.)
        if let r = reading { f.lenient = surah > 114 && !r.strict }
        f.tick()
        for line in f.log.dropFirst(before) { LogFile.write("تلاوة: \(line)") }
        guard let r = reading, session != nil else { return }
        if r.pos != waitPos {
            waitPos = r.pos; waitSince = Date(); waitMoves = 0; waitTries = 0; wentBack = false
        } else if f.begun, Date().timeIntervalSince(waitSince) >= Self.lostAfter, waitMoves >= Self.lostMoves, waitTries < Self.lostTries, r.pos < r.words.count {
            waitTries += 1
            LogFile.write("تلاوة: القارئ يقرأ والموضع \(r.pos) لا يتحرك: بدء جديد منه")
            end(flush: false)
            begin(again: true)
        }
    }

    /// The last seconds the microphone heard (guarded by `lock`).
    nonisolated(unsafe) private var recent: [AVAudioPCMBuffer] = []
    nonisolated(unsafe) private var recentFrames = 0.0
    static let keep = 15.0
    private func setSink(_ s: TilawaSession?) { lock.lock(); sink = s; lock.unlock() }

    /// From the microphone's thread.
    nonisolated func push(_ buffer: AVAudioPCMBuffer) {
        // (Kept for a while: see `begin(heard:)`. The tap's buffer is the engine's to use again.)
        let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength)
        if let copy {
            copy.frameLength = buffer.frameLength
            let n = Int(buffer.frameLength) * Int(buffer.format.streamDescription.pointee.mBytesPerFrame)
            for (a, b) in zip(UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList), UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)) {
                if let d = a.mData, let s = b.mData { memcpy(d, s, min(n, Int(b.mDataByteSize))) }
            }
        }
        lock.lock()
        if let copy {
            recent.append(copy); recentFrames += Double(copy.frameLength) / copy.format.sampleRate
            while recentFrames > Self.keep, let f = recent.first { recentFrames -= Double(f.frameLength) / f.format.sampleRate; recent.removeFirst() }
        }
        let s = sink
        s?.pushAudio(buffer)
        lock.unlock()
    }

    private func end(flush: Bool = true) {
        setSink(nil)
        if flush { feed?.finish() }
        feed = nil
        events?.cancel(); events = nil
        if let s = session { session = nil; Task { _ = try? await s.end(); s.dispose() } }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        end()
        reading?.exactInput = false
        reading = nil; item = nil; secondEar = nil
    }
}
