import AVFoundation

/// The soft notes heard when listening starts. Made here, so no sound files.
enum Tone {
    static let key = "startTone"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static let length = 0.42
    private static var player: AVAudioPlayer?

    /// Two soft notes, going up.
    private static let wav: Data = {
        let rate = 44_100.0, n = Int(rate * length)
        var pcm = Data(capacity: n * 2)
        for i in 0..<n {
            let t = Double(i) / rate
            var v = 0.0
            for (start, f) in [(0.0, 659.26), (0.13, 987.77)] where t >= start {
                let u = t - start
                let env = min(u / 0.012, 1) * exp(-u * 11)
                let w = 2 * Double.pi * f * u
                v += env * (sin(w) + 0.25 * sin(2 * w))
            }
            v *= min(1, (length - t) / 0.04) * 0.3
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
    }()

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
