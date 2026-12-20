import Foundation
import AVFoundation

/// «ساهم بتسجيلاتك»: a reader who turns it on gives the sound of each recital, with the text and
/// what the app marked in it, to train an engine on ordinary readers' voices. Off until they
/// turn it on; nothing about the reader goes with it, and they can delete what they gave.
/// The other end is worker/worker.js. The same as android/…/Contribute.kt.
final class Contribute {
    static let key = "contribute"
    /// Empty until the worker is deployed: the setting is hidden and nothing is kept.
    private static let address = "https://tasmee3-recordings.ahmadalatiyah.workers.dev"
    static var base: String {
        #if DEBUG
        if let b = UserDefaults.standard.string(forKey: "contributeBase") { return b }
        #endif
        return address
    }
    static var offered: Bool { !base.isEmpty && Config.on("contribute") }
    static var on: Bool { offered && UserDefaults.standard.bool(forKey: key) }
    static let shared = Contribute()

    /// Made on this phone and tied to no name or account; knowing it is the right to delete.
    private static var install: String {
        if let i = UserDefaults.standard.string(forKey: "contributeId") { return i }
        let i = UUID().uuidString.lowercased()
        UserDefaults.standard.set(i, forKey: "contributeId")
        return i
    }

    private static var dir: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("contribute", isDirectory: true)
    }

    private let lock = NSLock()
    private var file: AVAudioFile?
    private var name = ""
    private var info: [String: Any] = [:]
    private var seconds = 0.0

    /// The microphone is about to open for `s`, reading `item`.
    func begin(_ format: AVAudioFormat, _ s: Session, _ item: TextItem?, tilawa: Bool) {
        end(s)
        guard Contribute.on else { return }
        try? FileManager.default.createDirectory(at: Contribute.dir, withIntermediateDirectories: true)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let n = f.string(from: Date())
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
                                       AVNumberOfChannelsKey: format.channelCount]
        let w = try? AVAudioFile(forWriting: Contribute.dir.appendingPathComponent(n + ".m4a"), settings: settings,
                                 commonFormat: format.commonFormat, interleaved: format.isInterleaved)
        lock.lock()
        file = w; name = n; seconds = 0
        lock.unlock()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        info = ["title": item?.title ?? "", "cat": item?.cat ?? "", "quran": s.quran, "strict": s.strict,
                "engine": tilawa ? "tilawa" : "apple", "startWord": s.pos, "app": "آيفون \(version)",
                "text": s.words.map(\.txt)]
    }

    /// From the microphone's own thread.
    func add(_ b: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard let f = file, (try? f.write(from: b)) != nil else { return }
        seconds += Double(b.frameLength) / b.format.sampleRate
    }

    /// The microphone closed: the sound is finished, what the app marked is written beside it, and both are sent.
    func end(_ s: Session) {
        lock.lock()
        let had = file != nil, n = name, secs = seconds
        file = nil
        lock.unlock()
        guard had else { return }
        let sound = Contribute.dir.appendingPathComponent(n + ".m4a")
        // Too short to teach anything.
        guard secs >= 5 else { try? FileManager.default.removeItem(at: sound); return }
        var i = info
        i["seconds"] = secs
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
        if let d = try? JSONSerialization.data(withJSONObject: i) {
            try? d.write(to: Contribute.dir.appendingPathComponent(n + ".json"))
        }
        Contribute.send()
    }

    private static var sending = false

    /// Sends what waits on the phone, and removes each recital once both its files arrived.
    /// What fails stays for the next recital or the next time the app opens.
    static func send() {
        Task { @MainActor in
            guard !sending else { return }
            sending = true
            defer { sending = false }
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
                .filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
            guard !names.isEmpty else { return }
            // Consent was taken back: what hasn't gone doesn't go.
            guard on else { try? FileManager.default.removeItem(at: dir); return }
            for n in names {
                guard await put(n + ".m4a"), await put(n + ".json") else { return }
                for e in [".m4a", ".json"] { try? FileManager.default.removeItem(at: dir.appendingPathComponent(n + e)) }
            }
        }
    }

    private static func put(_ f: String) async -> Bool {
        guard let u = URL(string: "\(base)/v1/\(install)/\(f)") else { return false }
        var q = URLRequest(url: u, timeoutInterval: 120)
        q.httpMethod = "PUT"
        guard let (_, a) = try? await URLSession.shared.upload(for: q, fromFile: dir.appendingPathComponent(f)) else { return false }
        return (a as? HTTPURLResponse)?.statusCode == 200
    }

    /// Removes everything this phone gave, there and what still waits here.
    static func deleteAll() async -> Bool {
        try? FileManager.default.removeItem(at: dir)
        guard let u = URL(string: "\(base)/v1/\(install)") else { return false }
        var q = URLRequest(url: u, timeoutInterval: 30)
        q.httpMethod = "DELETE"
        guard let (_, a) = try? await URLSession.shared.data(for: q) else { return false }
        return (a as? HTTPURLResponse)?.statusCode == 200
    }
}
