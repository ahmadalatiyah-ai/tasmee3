package com.ahmad.tasmee3

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.WState
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.io.RandomAccessFile

/**
 * The reader's own voice, so a word marked wrong can be heard again in «مراجعة القراءة». Kept
 * on the phone only, in the cache folder: one file each time the microphone opens, and gone
 * when another recital starts or the app does. The same as ios/Tasmee3/Voice.swift.
 */
/** [folder]: in the cache folder; a test keeps one for each question. */
class Voice(context: Context, folder: String = "voice") {
    /** A moment in the recording, in bytes from the start of its file. */
    private data class Moment(val part: Int, val at: Long)
    /** When the cursor came to a word, when the word was marked wrong, and when it was passed. */
    private data class Mark(val came: Moment, val wrong: Moment? = null, val left: Moment? = null)

    /** First word of the run being played. */
    var playing by mutableStateOf<Int?>(null)
        private set

    private val dir = File(context.cacheDir, folder)
    private val lock = Any()
    private var out: OutputStream? = null
    private var written = 0L
    private var part = -1
    private val marks = mutableMapOf<Int, Mark>()
    private var lastPos = 0
    private var track: AudioTrack? = null
    private val main = Handler(Looper.getMainLooper())
    private val ends = Runnable { stopPlaying() }

    init { clear() }

    private fun file(p: Int) = File(dir, "$p.pcm")

    /** Forgets everything recorded. */
    fun clear() {
        stopPlaying()
        end()
        synchronized(lock) { written = 0; part = -1 }
        marks.clear(); lastPos = 0
        dir.deleteRecursively()
    }

    // region recording

    /** The microphone is about to open for [s]. */
    fun begin(s: Session) {
        stopPlaying()
        synchronized(lock) {
            part += 1
            written = 0
            out = try { dir.mkdirs(); file(part).outputStream() } catch (e: IOException) { null }
        }
        lastPos = s.pos
        now?.let { marks[s.pos] = Mark(it, marks[s.pos]?.wrong) }
    }

    /** From the microphone's own thread. */
    fun add(b: ByteArray, n: Int): Unit = synchronized(lock) {
        val o = out ?: return
        try { o.write(b, 0, n); written += n } catch (e: IOException) { out = null; Log.w("Tasmee3", "voice: $e") }
    }

    fun end() = synchronized(lock) {
        try { out?.close() } catch (_: IOException) {}
        out = null
    }

    private val now get() = synchronized(lock) { if (out == null) null else Moment(part, written) }

    /** After every change the matcher makes: which words were passed or marked wrong just now. */
    fun note(s: Session) {
        val n = now ?: return
        if (s.pos < lastPos) lastPos = s.pos
        if (s.pos > lastPos) {
            val came = marks[lastPos]?.came ?: n
            for (i in lastPos until s.pos) marks[i] = Mark(came, marks[i]?.wrong, n)
            lastPos = s.pos
            marks[s.pos] = Mark(n)
        }
        if (s.pos >= s.words.size) return
        val m = marks[s.pos] ?: return
        if (s.words[s.pos].state != WState.BAD) marks[s.pos] = m.copy(wrong = null)
        else if (m.wrong == null) marks[s.pos] = m.copy(wrong = n)
    }

    // endregion

    // region listening

    /**
     * [ids], in order, split where the recording of one ends and another's begins: words the
     * app jumped over together share one.
     */
    fun runs(ids: List<Int>): List<List<Int>> {
        val out = mutableListOf<MutableList<Int>>()
        for (i in ids) {
            val m = marks[i] ?: continue
            if (m.left == null && m.wrong == null) continue
            val p = out.lastOrNull()?.last()
            if (p == i - 1 && m.left != null && marks[p]?.left == m.left) out.last() += i else out += mutableListOf(i)
        }
        return out
    }

    /**
     * Plays the run, or stops it. The results come a moment after the voice, so the clip
     * starts before the cursor got to the word.
     */
    fun toggle(run: List<Int>) {
        val again = playing == run.first()
        stopPlaying()
        if (again) return
        val m = marks[run.first()] ?: return
        val e = (if (run.size == 1) m.wrong ?: m.left else m.left) ?: return
        val came = if (m.came.part == e.part) m.came.at else 0
        val from = maxOf(0, came - bytes(2.5), e.at - bytes(10.0))
        try {
            val pcm = RandomAccessFile(file(e.part), "r").use { f ->
                val b = ByteArray((minOf(f.length(), e.at + bytes(1.5)) - from).coerceAtLeast(0).toInt())
                f.seek(from); f.readFully(b); b
            }
            if (pcm.isEmpty()) return
            val t = AudioTrack.Builder()
                .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                .setAudioFormat(AudioFormat.Builder().setSampleRate(Mic.RATE).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(pcm.size).build()
            track = t
            t.write(pcm, 0, pcm.size)
            t.play()
            playing = run.first()
            main.postDelayed(ends, (pcm.size / Mic.BYTES * 1000).toLong() + 200)
            Log.d("Tasmee3", "clip $run part ${e.part}: ${from / Mic.BYTES}-${(from + pcm.size) / Mic.BYTES}")
        } catch (x: Exception) {
            Log.w("Tasmee3", "voice: $x")
            stopPlaying()
        }
    }

    fun stopPlaying() {
        main.removeCallbacks(ends)
        track?.release()
        track = null
        playing = null
    }

    // endregion

    /** Whole samples, so a clip never starts in the middle of one. */
    private fun bytes(seconds: Double) = (seconds * Mic.RATE).toLong() * 2
}
