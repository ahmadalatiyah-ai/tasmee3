import Foundation

// «Tasmee3»: not part of Tilawa. A streaming Arabic phoneme model (zipformer_p-arabic-v2, free for
// apps that are free, see ArabicModel/README.md), run with the ONNX Runtime this package carries:
// sound in, half a second at a time, and the letters it hears out. Here because `OrtModel` is.

/// Kaldi's filterbank features, as the model was trained on them (80 mel bins from 20 Hz to 400 Hz
/// under the top, 25 ms frames every 10 ms, Povey window, no dither, frames centred on their time).
/// Samples are in [-1, 1], at 16 kHz.
public struct KaldiFbank {
    public static let rate = 16000, length = 400, shift = 160, fft = 512
    public let bins: Int
    private let window: [Float]
    /// For each mel bin: the first FFT bin it takes from, and its weights from there.
    private let filters: [(first: Int, weights: [Float])]
    private let cosT: [Float], sinT: [Float]
    private let reversed: [Int]

    public init(bins: Int = 80, low: Float = 20, high: Float = -400) {
        self.bins = bins
        let n = Self.length
        window = (0..<n).map { powf(0.5 - 0.5 * cosf(2 * .pi * Float($0) / Float(n - 1)), 0.85) }
        func mel(_ f: Float) -> Float { 1127 * logf(1 + f / 700) }
        let top = high > 0 ? high : Float(Self.rate) / 2 + high
        let lo = mel(low), hi = mel(top), delta = (hi - lo) / Float(bins + 1)
        let half = Self.fft / 2
        var f: [(Int, [Float])] = []
        for b in 0..<bins {
            let left = lo + Float(b) * delta, centre = left + delta, right = centre + delta
            var first = -1
            var w: [Float] = []
            for i in 0..<half {
                let m = mel(Float(i) * Float(Self.rate) / Float(Self.fft))
                guard m > left, m < right else { continue }
                if first < 0 { first = i }
                w.append(m <= centre ? (m - left) / (centre - left) : (right - m) / (right - centre))
            }
            f.append((max(first, 0), w))
        }
        filters = f
        let N = Self.fft
        cosT = (0..<N / 2).map { cosf(2 * .pi * Float($0) / Float(N)) }
        sinT = (0..<N / 2).map { sinf(2 * .pi * Float($0) / Float(N)) }
        var bits = 0
        while (1 << bits) < N { bits += 1 }
        reversed = (0..<N).map { i in
            var r = 0
            for b in 0..<bits where i & (1 << b) != 0 { r |= 1 << (bits - 1 - b) }
            return r
        }
    }

    /// Frames that can be made from `count` samples heard so far (more may come).
    public static func frames(_ count: Int) -> Int {
        var n = (count + shift / 2) / shift
        while n > 0, (n - 1) * shift + shift / 2 - length / 2 + length > count { n -= 1 }
        return n
    }

    /// Frame `t` of `samples`, whose first sample is sample `offset` of all that was heard.
    public func frame(_ t: Int, of samples: [Float], offset: Int = 0) -> [Float] {
        let n = Self.length, N = Self.fft
        let start = t * Self.shift + Self.shift / 2 - n / 2
        var x = [Float](repeating: 0, count: n)
        var sum: Float = 0
        for i in 0..<n {
            var s = start + i
            if s < 0 { s = -s - 1 }
            let v = samples[s - offset]
            x[i] = v; sum += v
        }
        let mean = sum / Float(n)
        for i in 0..<n { x[i] -= mean }
        for i in stride(from: n - 1, to: 0, by: -1) { x[i] -= 0.97 * x[i - 1] }
        x[0] -= 0.97 * x[0]
        var re = [Float](repeating: 0, count: N), im = [Float](repeating: 0, count: N)
        for i in 0..<n { re[reversed[i]] = x[i] * window[i] }
        var size = 2
        while size <= N {
            let half = size / 2, step = N / size
            var i = 0
            while i < N {
                for k in 0..<half {
                    let c = cosT[k * step], s = -sinT[k * step]
                    let a = i + k, b = a + half
                    let tr = re[b] * c - im[b] * s, ti = re[b] * s + im[b] * c
                    re[b] = re[a] - tr; im[b] = im[a] - ti
                    re[a] += tr; im[a] += ti
                }
                i += size
            }
            size *= 2
        }
        var out = [Float](repeating: 0, count: bins)
        for (b, f) in filters.enumerated() {
            var e: Float = 0
            for (k, w) in f.weights.enumerated() {
                let i = f.first + k
                e += w * (re[i] * re[i] + im[i] * im[i])
            }
            out[b] = logf(max(e, Float.ulpOfOne))
        }
        return out
    }
}

/// The model, fed as the sound comes. Not thread-safe: one queue feeds it.
public final class ArabicPhonemes {
    private struct Spec: Decodable {
        struct State: Decodable { let name: String; let type: String; let dims: [Int64] }
        let input: String; let frames: Int; let step: Int; let bins: Int; let blank: Int
        let states: [State]; let units: [String]
    }

    private let spec: Spec
    private let model: OrtModel
    private let fbank: KaldiFbank
    /// The model's memory of what it heard, given back to it with each piece.
    private var states: [UnsafeMutableRawBufferPointer]
    /// Sound not yet made into frames (from sample `offset` of all that was heard), and frames not
    /// yet given to the model.
    private var samples: [Float] = []
    private var offset = 0
    private var made = 0
    private var frames: [[Float]] = []
    /// The unit heard last: one that goes on is written once.
    private var last: Int

    /// `folder` holds `model.json` and the model named in `file`.
    public init(folder: URL, file: String, threads: Int = 2) throws {
        spec = try JSONDecoder().decode(Spec.self, from: Data(contentsOf: folder.appendingPathComponent("model.json")))
        model = try OrtModel(path: folder.appendingPathComponent(file).path, threads: threads)
        fbank = KaldiFbank(bins: spec.bins)
        states = spec.states.map { s in
            let size = Int(s.dims.reduce(1, *)) * (s.type == "int64" ? 8 : 4)
            let p = UnsafeMutableRawBufferPointer.allocate(byteCount: max(size, 8), alignment: 8)
            p.initializeMemory(as: UInt8.self, repeating: 0)
            return UnsafeMutableRawBufferPointer(rebasing: p[0..<size])
        }
        last = spec.blank
    }

    deinit { states.forEach { UnsafeMutableRawPointer($0.baseAddress)?.deallocate() } }

    /// Forgets what was heard: a new recital.
    public func reset() {
        for s in states { s.initializeMemory(as: UInt8.self, repeating: 0) }
        samples = []; offset = 0; made = 0; frames = []; last = spec.blank
    }

    /// More sound (16 kHz, mono, in [-1, 1]): the letters heard in it, if any yet.
    public func push(_ more: [Float]) throws -> String {
        samples += more
        let ready = KaldiFbank.frames(offset + samples.count)
        while made < ready { frames.append(fbank.frame(made, of: samples, offset: offset)); made += 1 }
        // (What the next frames still need: from 120 samples before the next frame's time.)
        let keepFrom = max(0, made * KaldiFbank.shift - 200)
        if keepFrom > offset { samples.removeFirst(min(samples.count, keepFrom - offset)); offset = keepFrom }
        var out = ""
        while frames.count >= spec.frames {
            var x: [Float] = []
            x.reserveCapacity(spec.frames * spec.bins)
            for f in frames[0..<spec.frames] { x += f }
            frames.removeFirst(spec.step)
            var heard: [Int] = []
            var pending: [(Int, Data)] = []
            try x.withUnsafeBytes { xb in
                var feeds = [Tensor(name: spec.input, type: "float32", dims: [1, Int64(spec.frames), Int64(spec.bins)], bytes: xb)]
                for (s, b) in zip(spec.states, states) { feeds.append(Tensor(name: s.name, type: s.type, dims: s.dims, bytes: UnsafeRawBufferPointer(b))) }
                var k = 0
                try model.run(feeds) { t in
                    defer { k += 1 }
                    if k == 0 {
                        let v = t.bytes.bindMemory(to: Float.self)
                        let units = Int(t.dims.last ?? 1)
                        for row in 0..<(v.count / units) {
                            var best = 0
                            for u in 1..<units where v[row * units + u] > v[row * units + best] { best = u }
                            heard.append(best)
                        }
                    } else if k - 1 < states.count, t.bytes.count == states[k - 1].count {
                        // (Copied after the run, not during it: the model reads these while it runs.)
                        pending.append((k - 1, Data(t.bytes)))
                    }
                }
            }
            for (i, d) in pending { d.copyBytes(to: states[i]) }
            for u in heard {
                if u != last, u != spec.blank, u < spec.units.count { out += spec.units[u] }
                last = u
            }
        }
        return out
    }
}
