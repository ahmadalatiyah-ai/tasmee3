import AVFoundation
import AudioToolbox
import UIKit

/// The soft notes heard when listening starts, and after a wrong word. Made here, so no sound files.
enum Tone {
    static let key = "startTone"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static let length = 0.42
    private static var player: AVAudioPlayer?

    /// Two soft notes, going up.
    private static let wav = make([(0.0, 659.26), (0.13, 987.77)], level: 0.3)

    private static func make(_ notes: [(Double, Double)], level: Double) -> Data {
        let rate = 44_100.0, n = Int(rate * length)
        var pcm = Data(capacity: n * 2)
        for i in 0..<n {
            let t = Double(i) / rate
            var v = 0.0
            for (start, f) in notes where t >= start {
                let u = t - start
                let env = min(u / 0.012, 1) * exp(-u * 11)
                let w = 2 * Double.pi * f * u
                v += env * (sin(w) + 0.25 * sin(2 * w))
            }
            v *= min(1, (length - t) / 0.04) * level
            withUnsafeBytes(of: Int16(max(-1, min(1, v)) * 32_767).littleEndian) { pcm.append(contentsOf: $0) }
        }
        func le<T: FixedWidthInteger>(_ x: T) -> Data { withUnsafeBytes(of: x.littleEndian) { Data($0) } }
        var out = Data("RIFF".utf8)
        out += le(UInt32(36 + pcm.count))
        out += Data("WAVEfmt ".utf8)
        out += le(UInt32(16)); out += le(UInt16(1)); out += le(UInt16(1))
        out += le(UInt32(44_100)); out += le(UInt32(88_200))
        out += le(UInt16(2)); out += le(UInt16(16))
        out += Data("data".utf8); out += le(UInt32(pcm.count))
        return out + pcm
    }

    static let errorKey = "errorTone"
    /// Two low notes, going down. A system sound, because the microphone is open and the
    /// recording audio session plays nothing else; it keeps quiet on silent.
    private static let errorSound: SystemSoundID = {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("error.wav")
        var id: SystemSoundID = 0
        guard (try? make([(0.0, 329.63), (0.12, 246.94)], level: 0.4).write(to: url)) != nil else { return 0 }
        AudioServicesCreateSystemSoundID(url as CFURL, &id)
        return id
    }()

    /// A wrong word: a buzz and a sound, each if the reader wants it.
    static func error(haptics: Bool) {
        if haptics { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        if UserDefaults.standard.bool(forKey: errorKey), errorSound != 0 { AudioServicesPlaySystemSound(errorSound) }
    }

    /// Plays before the microphone opens, so it is never taken for the reader's voice. The
    /// ambient category keeps it silent when the phone is on silent.
    static func start(then go: @escaping () -> Void) {
        guard on else { go(); return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        player = try? AVAudioPlayer(data: wav)
        player?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + length) { player = nil; go() }
    }
}
