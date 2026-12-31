import Foundation
import UIKit
import AVFoundation

/// A reciter's recordings of the Qur'an, a file for each ayah («089005.mp3»), brought from the internet the
/// first time it is wanted and kept. `qari-<id>.z`, in the app: when each word of each ayah is said
/// (cpfair/quran-align, CC BY 4.0), as [first word, word after the last, ms, ms].
struct Qari: Identifiable, Equatable {
    let id: String, name: String
    /// Its folder at everyayah.com.
    let remote: String
    /// Megabytes a minute of recitation takes, the silences the recordings end with included.
    let weight: Double

    static let all = [Qari(id: "husary", name: "محمود خليل الحصري (معلّم)", remote: "Husary_Muallim_128kbps", weight: 1.6),
                      Qari(id: "minshawi", name: "محمد صديق المنشاوي", remote: "Minshawy_Murattal_128kbps", weight: 1.05)]

    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("qari")

    func url(_ key: String) -> URL { Self.folder.appendingPathComponent("\(id)/\(key).mp3") }
    func has(_ key: String) -> Bool { FileManager.default.fileExists(atPath: url(key).path) }

    func times() -> [String: [[Int]]] {
        guard let u = Bundle.main.url(forResource: "qari-" + id, withExtension: "z"), let d = try? Data(contentsOf: u),
              let j = try? (d as NSData).decompressed(using: .zlib) as Data else { return [:] }
        return (try? JSONDecoder().decode([String: [[Int]]].self, from: j)) ?? [:]
    }

    /// Brings one ayah's recording and keeps it: from our own copy (`qari/`), or where that was taken from.
    func fetch(_ key: String) async throws {
        if has(key) { return }
        let tmp: URL
        do { tmp = try await Self.bring("https://tasmee3-qari.ahmadalatiyah.workers.dev/\(id)/\(key).mp3") }
        catch { try Task.checkCancellation(); tmp = try await Self.bring("https://everyayah.com/data/\(remote)/\(key).mp3") }
        var dir = Self.folder
        try FileManager.default.createDirectory(at: url(key).deletingLastPathComponent(), withIntermediateDirectories: true)
        var v = URLResourceValues(); v.isExcludedFromBackup = true
        try? dir.setResourceValues(v)
        if !has(key) { try FileManager.default.moveItem(at: tmp, to: url(key)) }
    }

    private static func bring(_ from: String) async throws -> URL {
        let (tmp, r) = try await URLSession.shared.download(from: URL(string: from)!)
        // (A page that answers in place of the file, as a hotel's sign-in does, is no recording.)
        guard (r as? HTTPURLResponse)?.statusCode == 200, isMP3(tmp) else {
            try? FileManager.default.removeItem(at: tmp)
            throw URLError(.badServerResponse)
        }
        return tmp
    }

    private static func isMP3(_ u: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: u), let d = try? h.read(upToCount: 3), d.count == 3 else { return false }
        return d == Data("ID3".utf8) || d[0] == 0xFF && d[1] & 0xE0 == 0xE0
    }

    /// What the recordings take of the phone, in megabytes.
    static func kept() -> Int {
        let e = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        return ((e?.compactMap { ($0 as? URL).flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } }.reduce(0, +) ?? 0) + 500_000) / 1_000_000
    }
    static func clear() { try? FileManager.default.removeItem(at: folder) }
}

/// Brings a list of ayat, four at a time.
@MainActor final class QariDownload: ObservableObject {
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var failed = false
    private var task: Task<Void, Never>?
    var running: Bool { task != nil }

    func start(_ qari: Qari, _ keys: [String]) {
        stop()
        let list = keys.filter { !qari.has($0) }
        done = 0; total = list.count; failed = false
        guard !list.isEmpty else { return }
        task = Task {
            let ok = await Self.fetch(qari, list) { self.done += 1 }
            if !Task.isCancelled { failed = !ok; task = nil }
        }
    }
    func stop() { task?.cancel(); task = nil; total = 0 }

    /// Whether all of them came.
    static func fetch(_ qari: Qari, _ keys: [String], each: @escaping @MainActor () -> Void = {}) async -> Bool {
        await withTaskGroup(of: Bool.self) { g in
            var next = keys.makeIterator(), ok = true
            func add() { if let k = next.next() { g.addTask { (try? await qari.fetch(k)) != nil } } }
            for _ in 0..<4 { add() }
            for await r in g {
                if r { each() } else { ok = false }
                // (With no connection the rest would only fail as well.)
                if ok, !Task.isCancelled { add() }
            }
            return ok
        }
    }
}

/// Plays some words of the Qur'an in a reciter's voice, over and over, with a silence after each time
/// for the reader to say them.
final class QariPlayer: NSObject, ObservableObject {
    /// One ayah's share of the words: its file, from when to when, and when each word begins.
    /// `whole`: up to the end of the ayah, where the voice itself ends (`to` is only when its last word is marked to).
    struct Clip { let qari: Qari; let key: String; let from: Double; var to: Double; let whole: Bool; let words: [(at: Double, word: Int)]; var url: URL { qari.url(key) } }

    @Published private(set) var playing = false
    /// The word being said (its place in the whole text), and which time this is.
    @Published private(set) var word: Int?
    @Published private(set) var time = 0
    /// The reader's turn: the silence after the words.
    @Published private(set) var turn = false
    @Published private(set) var paused = false
    /// The recordings are on their way.
    @Published private(set) var loading = false
    /// They could not be brought: no connection.
    @Published private(set) var failed = false
    private var bringing: Task<Void, Never>?
    private var left = 0.0

    var rate: Float = 1 { didSet { player?.rate = rate } }
    /// The reader's turn, as so many times what the reciter took.
    var stretch = 1.0
    private var player: AVAudioPlayer?

    override init() {
        super.init()
        // A call, or the headphones taken off: wait where it is, for the reader to press on.
        let n = NotificationCenter.default
        n.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue { self?.hold() }
        }
        n.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue { self?.hold() }
        }
    }

    private func hold() { if playing && !paused { pause() } }
    private var timer: Timer?
    private var clips: [Clip] = []
    /// How many of the clips, at the front, are heard the first time only.
    private var once = 0
    private var at = 0, times = 1, silence = false
    private var turnEnds: Date?
    private var done: (() -> Void)?

    /// What to play for the words `r`, or nil when it is not known when they are said.
    static func clips(_ qari: Qari, _ times: [String: [[Int]]], _ words: [Word], _ r: Range<Int>, _ refs: [(surah: Int, ayah: Int)]) -> [Clip]? {
        var out: [Clip] = [], i = words.firstIndex { $0.gid >= r.lowerBound } ?? words.count
        while i < words.count, words[i].gid < r.upperBound {
            let seg = words[i].seg
            guard seg < refs.count, let first = words.firstIndex(where: { $0.seg == seg }) else { return nil }
            let basmala = refs[seg].ayah == 0
            let key = basmala ? "001001" : String(format: "%03d%03d", refs[seg].surah, refs[seg].ayah)
            guard let t = times[key], !t.isEmpty else { return nil }
            // Words are counted as the mushaf writes them: one joined to the word before it is not another.
            var n = words[first..<i].filter { !$0.glue }.count
            let from = n
            var starts: [(at: Double, word: Int)] = []
            while i < words.count, words[i].seg == seg, words[i].gid < r.upperBound {
                if !words[i].glue {
                    if let s = t.first(where: { $0[0] <= n && n < $0[1] }) { starts.append((Double(s[2]) / 1000, words[i].gid)) }
                    n += 1
                }
                i += 1
            }
            guard let a = t.first(where: { $0[1] > from }), let b = t.last(where: { $0[0] < n }) else { return nil }
            let whole = i == words.count || words[i].seg != seg
            out.append(Clip(qari: qari, key: key, from: max(0, Double(a[2]) / 1000 - (from == 0 ? 0.15 : 0.05)), to: Double(b[3]) / 1000 + (whole ? 0 : 0.05), whole: whole, words: starts))
        }
        return out.isEmpty ? nil : out
    }

    private static var ends: [URL: Double] = [:]

    /// When the voice in a recording ends: some have seconds of silence after it, and the word timings
    /// (`marked`) end up to two seconds too soon.
    static func voiceEnd(_ url: URL, marked: Double) -> Double {
        if let e = ends[url] { return e }
        guard let f = try? AVAudioFile(forReading: url) else { return marked }
        let rate = f.processingFormat.sampleRate, start = AVAudioFramePosition(max(0, marked - 1) * rate)
        guard f.length > start, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length - start)) else { return marked }
        f.framePosition = start
        guard (try? f.read(into: b)) != nil, let x = b.floatChannelData?[0], b.frameLength > 0 else { return marked }
        let hop = Int(rate / 50)
        let loud = stride(from: 0, to: Int(b.frameLength), by: hop).map { i in (i..<min(i + hop, Int(b.frameLength))).reduce(Float(0)) { max($0, abs(x[$1])) } }
        let last = loud.lastIndex { $0 > (loud.max() ?? 0) * 0.06 } ?? 0
        let e = max(marked, Double(start) / rate + Double(last + 1) / 50)
        ends[url] = e
        return e
    }

    /// `intro`: heard once, before the first time (the basmala).
    func play(_ c: [Clip], intro: [Clip] = [], times: Int, silence: Bool, rate: Float, done: @escaping () -> Void) {
        stop()
        failed = false
        let missing = (intro + c).filter { !$0.qari.has($0.key) }
        if let q = missing.first?.qari {
            loading = true
            bringing = Task { @MainActor [weak self] in
                let ok = await QariDownload.fetch(q, missing.map(\.key))
                guard let self, !Task.isCancelled else { return }
                self.loading = false
                if ok { self.play(c, intro: intro, times: times, silence: silence, rate: self.rate, done: done) } else { self.failed = true }
            }
            self.rate = rate
            return
        }
        clips = (intro + c).map { var x = $0; if x.whole { x.to = Self.voiceEnd(x.url, marked: x.to) + 0.15 }; return x }
        once = intro.count; at = 0; self.times = times; self.silence = silence; self.done = done; self.rate = rate
        time = 1
        // Heard even when the phone is on silent: the reader asked for it.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        playing = true
        UIApplication.shared.isIdleTimerDisabled = true
        begin()
        timer = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        player?.stop(); player = nil
        paused = false; loading = false
        bringing?.cancel(); bringing = nil
        guard playing else { return }
        playing = false; word = nil; turn = false; turnEnds = nil; done = nil
        UIApplication.shared.isIdleTimerDisabled = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Stops where it is, or goes on from there.
    func pause() {
        guard playing else { return }
        paused.toggle()
        if paused {
            left = turnEnds?.timeIntervalSinceNow ?? 0
            player?.pause()
        } else if turnEnds != nil { turnEnds = Date().addingTimeInterval(left) } else { player?.play() }
    }

    private func begin() {
        guard let p = try? AVAudioPlayer(contentsOf: clips[at].url) else { let d = done; stop(); d?(); return }
        p.enableRate = true
        p.rate = rate
        p.currentTime = clips[at].from
        p.play()
        player = p
    }

    private func tick() {
        guard !paused else { return }
        if let e = turnEnds {
            if Date() >= e { turnEnds = nil; turn = false; again() }
            return
        }
        guard let p = player else { return }
        let c = clips[at]
        if let w = c.words.last(where: { $0.at <= p.currentTime + 0.05 })?.word, w != word { word = w }
        guard !p.isPlaying || p.currentTime >= c.to else { return }
        p.stop()
        if at + 1 < clips.count { at += 1; begin(); return }
        word = nil
        guard silence else { again(); return }
        // As long as the reciter took, or longer for a reader who asked.
        turn = true
        turnEnds = Date().addingTimeInterval(clips[once...].reduce(0) { $0 + $1.to - $1.from } / Double(rate) * stretch)
    }

    private func again() {
        guard time < times else { let d = done; stop(); d?(); return }
        time += 1; at = once
        begin()
    }
}
