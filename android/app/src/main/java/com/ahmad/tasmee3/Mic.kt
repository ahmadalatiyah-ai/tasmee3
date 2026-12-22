package com.ahmad.tasmee3

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.LinkedBlockingDeque
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.math.abs

/**
 * The microphone, opened by the app itself so the reading can be kept, and passed on to the
 * recogniser through a pipe (Android 13 and later). Without this the recogniser holds the
 * microphone and the app never gets the sound.
 */
class Mic(private val onLost: () -> Unit = {}, private val onAudio: (ByteArray, Int) -> Unit) {
    private var record: AudioRecord? = null
    private var file: InputStream? = null
    @Volatile private var open = false
    /** Heard but not yet passed on; what is said between two tasks waits here for the next. */
    private val waiting = LinkedBlockingDeque<ByteArray>()
    private var ends: Array<ParcelFileDescriptor>? = null
    /** Seconds with a voice in them since the last [quiet]. */
    @Volatile var voiced = 0.0
        private set

    fun quiet() { voiced = 0.0 }

    @SuppressLint("MissingPermission")
    fun open(): Boolean {
        val test = testFile?.let { File(it) }?.takeIf { it.canRead() }
        if (test != null) file = test.inputStream() else {
            val size = maxOf(AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT), RATE * 2)
            val r = try {
                AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, size)
            } catch (e: RuntimeException) { return false }
            if (r.state != AudioRecord.STATE_INITIALIZED) { r.release(); return false }
            r.startRecording()
            if (r.recordingState != AudioRecord.RECORDSTATE_RECORDING) { r.release(); return false }
            record = r
        }
        open = true
        thread(name = "mic") { run() }
        return true
    }

    private fun run() {
        val r = record
        val f = file
        val b = ByteArray(CHUNK)
        while (open) {
            val n = if (f != null) { SystemClock.sleep(100); b.fill(0); f.read(b); CHUNK } else r!!.read(b, 0, CHUNK)
            if (n <= 0) {
                // (The system took it; [onLost] on the main thread, unless it was closed meanwhile.)
                Handler(Looper.getMainLooper()).post { if (open) onLost() }
                break
            }
            onAudio(b, n)
            var sum = 0L
            for (i in 0 until n - 1 step 2) sum += abs((b[i + 1].toInt() shl 8) or (b[i].toInt() and 0xFF))
            if (sum / (n / 2) > 500) voiced += n / BYTES
            waiting.add(b.copyOf(n))
            while (waiting.size > 100) waiting.poll()   // ten seconds
        }
        r?.run { try { stop() } catch (_: IllegalStateException) {}; release() }
        f?.close()
    }

    /** What the recogniser reads from, for one task. */
    fun begin(): ParcelFileDescriptor {
        endTask()
        val p = ParcelFileDescriptor.createPipe()
        ends = p
        thread(name = "mic-pipe") {
            val out = ParcelFileDescriptor.AutoCloseOutputStream(p[1])
            try {
                while (open && ends === p) {
                    val c = waiting.pollFirst(200, TimeUnit.MILLISECONDS) ?: continue
                    try { out.write(c) } catch (e: IOException) { waiting.putFirst(c); throw e }
                }
            } catch (_: IOException) {
                // The recogniser has finished with this task.
            } finally {
                try { out.close() } catch (_: IOException) {}
            }
        }
        return p[0]
    }

    private fun endTask() {
        val p = ends ?: return
        ends = null
        try { p[0].close() } catch (_: IOException) {}
    }

    fun close() {
        open = false
        endTask()
        waiting.clear()
    }

    companion object {
        const val RATE = 16_000
        /** Bytes in a second. */
        const val BYTES = RATE * 2.0
        private const val CHUNK = RATE / 5
        /** Debug builds: 16 kHz mono PCM read instead of the microphone. */
        var testFile: String? = null
    }
}
