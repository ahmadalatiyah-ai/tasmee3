package com.ahmad.tasmee3.core

import ai.onnxruntime.OnnxJavaType
import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.pow
import kotlin.math.sin

/**
 * Kaldi's filterbank features, as the sounds model was trained on them (80 mel bins from 20 Hz to 400 Hz
 * under the top, 25 ms frames every 10 ms, Povey window, no dither, frames centred on their time).
 * Samples are in [-1, 1], at 16 kHz. As KaldiFbank in ios/Vendor/Tilawa/Sources/Tilawa/ArabicPhonemes.swift.
 */
class KaldiFbank(val bins: Int = 80, low: Float = 20f, high: Float = -400f) {
    private val window = FloatArray(LENGTH) { (0.5 - 0.5 * cos(2 * PI * it / (LENGTH - 1))).pow(0.85).toFloat() }
    /** For each mel bin: the first FFT bin it takes from, and its weights from there. */
    private val first = IntArray(bins)
    private val weights: Array<FloatArray>
    private val cosT = FloatArray(FFT / 2) { cos(2 * PI * it / FFT).toFloat() }
    private val sinT = FloatArray(FFT / 2) { sin(2 * PI * it / FFT).toFloat() }
    private val reversed = IntArray(FFT) { Integer.reverse(it) ushr (32 - Integer.numberOfTrailingZeros(FFT)) }

    init {
        fun mel(f: Double) = 1127 * ln(1 + f / 700)
        val top = if (high > 0) high.toDouble() else RATE / 2.0 + high
        val lo = mel(low.toDouble()); val delta = (mel(top) - lo) / (bins + 1)
        weights = Array(bins) { b ->
            val left = lo + b * delta; val centre = left + delta; val right = centre + delta
            val w = ArrayList<Float>()
            for (i in 0 until FFT / 2) {
                val m = mel(i * RATE.toDouble() / FFT)
                if (m <= left || m >= right) continue
                if (w.isEmpty()) first[b] = i
                w.add((if (m <= centre) (m - left) / (centre - left) else (right - m) / (right - centre)).toFloat())
            }
            w.toFloatArray()
        }
    }

    private val x = FloatArray(LENGTH)
    private val re = FloatArray(FFT)
    private val im = FloatArray(FFT)

    /** Frame [t] of [samples], whose first sample is sample [offset] of all that was heard. */
    fun frame(t: Int, samples: FloatArray, offset: Int, out: FloatArray, at: Int) {
        val start = t * SHIFT + SHIFT / 2 - LENGTH / 2
        var sum = 0f
        for (i in 0 until LENGTH) {
            var s = start + i
            if (s < 0) s = -s - 1
            x[i] = samples[s - offset]; sum += x[i]
        }
        val mean = sum / LENGTH
        for (i in 0 until LENGTH) x[i] -= mean
        for (i in LENGTH - 1 downTo 1) x[i] -= 0.97f * x[i - 1]
        x[0] -= 0.97f * x[0]
        re.fill(0f); im.fill(0f)
        for (i in 0 until LENGTH) re[reversed[i]] = x[i] * window[i]
        var size = 2
        while (size <= FFT) {
            val half = size / 2; val step = FFT / size
            for (i in 0 until FFT step size) for (k in 0 until half) {
                val c = cosT[k * step]; val s = -sinT[k * step]
                val a = i + k; val b = a + half
                val tr = re[b] * c - im[b] * s; val ti = re[b] * s + im[b] * c
                re[b] = re[a] - tr; im[b] = im[a] - ti
                re[a] += tr; im[a] += ti
            }
            size *= 2
        }
        for (b in 0 until bins) {
            var e = 0f
            val w = weights[b]; val f = first[b]
            for (k in w.indices) { val i = f + k; e += w[k] * (re[i] * re[i] + im[i] * im[i]) }
            out[at + b] = ln(max(e, 1.1920929e-7f))
        }
    }

    companion object {
        const val RATE = 16000
        const val LENGTH = 400
        const val SHIFT = 160
        const val FFT = 512

        /** Frames that can be made from [count] samples heard so far (more may come). */
        fun frames(count: Int): Int {
            var n = (count + SHIFT / 2) / SHIFT
            while (n > 0 && (n - 1) * SHIFT + SHIFT / 2 - LENGTH / 2 + LENGTH > count) n -= 1
            return n
        }
    }
}

/**
 * A streaming Arabic phoneme model (zipformer_p-arabic-v2, free for apps that are free, see
 * ios/ArabicModel/README.md): sound in, half a second at a time, and the letters it hears out. Not
 * thread-safe: one thread feeds it. [spec] is model.json; [open] opens the model with the options given.
 */
class ArabicModel(spec: String, open: (OrtEnvironment, OrtSession.SessionOptions) -> OrtSession) : AutoCloseable {
    private class State(val name: String, val int64: Boolean, val dims: LongArray)

    private val input: String
    private val frames: Int
    private val step: Int
    private val bins: Int
    private val blank: Int
    private val units: List<String>
    private val states: List<State>
    private val env = OrtEnvironment.getEnvironment()
    private val session: OrtSession
    private val fbank: KaldiFbank

    /** What the model remembers of what it heard: its last outputs, given back to it with the next piece. */
    private var memory: List<OnnxTensor> = emptyList()
    private var result: OrtSession.Result? = null

    /** Sound not yet made into frames (from sample [offset] of all that was heard), and frames not yet given to the model. */
    private var samples = FloatArray(0)
    private var offset = 0
    private var made = 0
    private var waiting = FloatArray(0)
    /** The unit heard last: one that goes on is written once. */
    private var last: Int
    private val feed: FloatBuffer

    init {
        val o = JSONObject(spec)
        input = o.getString("input"); frames = o.getInt("frames"); step = o.getInt("step"); bins = o.getInt("bins"); blank = o.getInt("blank")
        units = o.getJSONArray("units").let { a -> List(a.length()) { a.getString(it) } }
        states = o.getJSONArray("states").let { a -> List(a.length()) { i ->
            val s = a.getJSONObject(i); val d = s.getJSONArray("dims")
            State(s.getString("name"), s.getString("type") == "int64", LongArray(d.length()) { d.getLong(it) })
        } }
        last = blank
        fbank = KaldiFbank(bins)
        feed = ByteBuffer.allocateDirect(frames * bins * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()
        session = OrtSession.SessionOptions().use { options ->
            options.setIntraOpNumThreads(2)
            options.setOptimizationLevel(OrtSession.SessionOptions.OptLevel.ALL_OPT)
            open(env, options)
        }
        reset()
    }

    /** Forgets what was heard: a new recital. */
    fun reset() {
        forget()
        memory = states.map { s ->
            val n = s.dims.fold(1L) { a, b -> a * b }.toInt()
            val b = ByteBuffer.allocateDirect(maxOf(n, 1) * (if (s.int64) 8 else 4)).order(ByteOrder.nativeOrder())
            OnnxTensor.createTensor(env, b, s.dims, if (s.int64) OnnxJavaType.INT64 else OnnxJavaType.FLOAT)
        }
        samples = FloatArray(0); offset = 0; made = 0; waiting = FloatArray(0); last = blank
    }

    private fun forget() {
        if (result != null) result?.close() else memory.forEach { it.close() }
        result = null; memory = emptyList()
    }

    /** More sound (16 kHz, mono, in [-1, 1]): the letters heard in it, if any yet. */
    fun push(more: FloatArray): String {
        samples += more
        val ready = KaldiFbank.frames(offset + samples.size)
        if (ready > made) {
            val old = waiting.size
            waiting = waiting.copyOf(old + (ready - made) * bins)
            for (k in made until ready) fbank.frame(k, samples, offset, waiting, old + (k - made) * bins)
            made = ready
        }
        // (What the next frames still need: from 120 samples before the next frame's time.)
        val keepFrom = max(0, made * KaldiFbank.SHIFT - 200)
        if (keepFrom > offset) { samples = samples.copyOfRange(minOf(samples.size, keepFrom - offset), samples.size); offset = keepFrom }
        val out = StringBuilder()
        while (waiting.size >= frames * bins) {
            feed.clear(); feed.put(waiting, 0, frames * bins); feed.flip()
            waiting = waiting.copyOfRange(step * bins, waiting.size)
            hear(out)
        }
        return out.toString()
    }

    private fun hear(out: StringBuilder) {
        val r = OnnxTensor.createTensor(env, feed, longArrayOf(1, frames.toLong(), bins.toLong())).use { x ->
            val feeds = HashMap<String, OnnxTensor>()
            feeds[input] = x
            states.forEachIndexed { i, s -> feeds[s.name] = memory[i] }
            session.run(feeds)
        }
        val logits = r.get(0) as OnnxTensor
        val n = logits.info.shape.last().toInt()
        val v = logits.floatBuffer
        for (row in 0 until v.remaining() / n) {
            var best = 0
            for (u in 1 until n) if (v.get(row * n + u) > v.get(row * n + best)) best = u
            if (best != last && best != blank && best < units.size) out.append(units[best])
            last = best
        }
        // (Its outputs after the first are its memory, in the order of `states`.)
        val next = states.indices.map { r.get(it + 1) as OnnxTensor }
        forget()
        memory = next; result = r
    }

    override fun close() { forget(); session.close() }
}
