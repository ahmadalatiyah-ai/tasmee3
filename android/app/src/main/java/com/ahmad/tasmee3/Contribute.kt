package com.ahmad.tasmee3

import android.content.Context
import android.content.pm.ApplicationInfo
import android.util.Log
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.WState
import com.ahmad.tasmee3.core.Word
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

/** What the app made of each word, as it is sent with a recital. The same words as ios/Tasmee3/Contribute.swift. */
fun marked(words: List<Word>): List<String> = words.map { w ->
    when (w.state) {
        WState.HIDDEN -> "-"
        WState.SHOWN -> if (w.revealed) "revealed" else if (w.wrong) "wrong" else "ok"
        WState.BAD -> "bad"
        WState.SKIPPED -> "skipped"
        WState.MISSED -> "missed"
    }
}

/**
 * «ساهم بتسجيلاتك»: when the reader has agreed, the sound of each recital and what the app marked
 * in it go to worker/worker.js, under a random id that is tied to no name or account. Nothing is
 * kept or sent without that consent, and the reader can have all of it deleted.
 */
class Contribute(context: Context, private val scope: CoroutineScope, private val settings: Settings,
                 private val version: String, private val off: () -> Boolean) {
    private val dir = File(context.filesDir, "contribute")
    /** Debug builds can be pointed at `node worker/local.mjs` (SayReceiver, `--es contribute URL`). */
    private val base = (if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0)
        context.getSharedPreferences("debug", Context.MODE_PRIVATE).getString("contributeBase", null) else null) ?: BASE
    /** Shown in the settings at all. */
    val offered get() = base.isNotEmpty() && !off()
    private val on get() = offered && settings.contribute
    /** Worth opening the microphone for. */
    val wanted get() = on

    private val id: String get() = settings.contributeId.ifEmpty { UUID.randomUUID().toString().also { settings.contributeId = it } }

    private val lock = Any()
    private var out: OutputStream? = null
    private var written = 0L
    private var name = ""
    private var info = JSONObject()
    private val sending = Mutex()

    init {
        // A recital cut short by the app closing has no .json: it was never finished.
        dir.listFiles()?.forEach { f -> if (f.extension == "wav" && !File(dir, f.nameWithoutExtension + ".json").exists()) f.delete() }
        send()
    }

    /** The microphone is about to open for a recital of [item]. */
    fun begin(s: Session, item: TextItem?, engine: String) {
        if (!on) return
        val n = SimpleDateFormat("yyyy-MM-dd_HH-mm-ss", Locale.US).format(Date())
        info = JSONObject().put("title", item?.title.orEmpty()).put("cat", item?.cat.orEmpty()).put("quran", s.quran)
            .put("strict", s.strict).put("engine", engine).put("startWord", s.pos).put("app", "أندرويد $version")
        synchronized(lock) {
            name = n; written = 0
            out = try { dir.mkdirs(); File(dir, "$n.wav").outputStream().buffered().also { it.write(ByteArray(44)) } } catch (e: IOException) { null }
        }
    }

    /** From the microphone's own thread. */
    fun add(b: ByteArray, n: Int): Unit = synchronized(lock) {
        val o = out ?: return
        if (written + n > MOST) return
        try { o.write(b, 0, n); written += n } catch (e: IOException) { out = null; Log.w("Tasmee3", "contribute: $e") }
    }

    /** The microphone closed: the file is finished, and what the app marked is written beside it. */
    fun end(s: Session) {
        val (n, bytes) = synchronized(lock) {
            val o = out ?: return
            out = null
            try { o.close() } catch (_: IOException) {}
            name to written
        }
        val wav = File(dir, "$n.wav")
        if (bytes < 5 * Mic.BYTES) { wav.delete(); return }
        try {
            RandomAccessFile(wav, "rw").use { it.write(header(bytes.toInt())) }
            File(dir, "$n.json").writeText(info.put("endWord", s.pos).put("seconds", bytes / Mic.BYTES)
                .put("text", JSONArray(s.words.map { it.txt })).put("marked", JSONArray(marked(s.words))).toString())
        } catch (e: IOException) { wav.delete(); return }
        send()
    }

    /** Sends what waits: the sound, then what was marked. A pair leaves the phone only when both were kept. */
    private fun send() {
        if (!on) return
        scope.launch(Dispatchers.IO) {
            sending.withLock {
                for (j in dir.listFiles { f -> f.extension == "json" }.orEmpty()) {
                    if (!on) break
                    val wav = File(dir, j.nameWithoutExtension + ".wav")
                    if (!wav.exists() || wav.length() > MOST + 44) { wav.delete(); j.delete(); continue }
                    if (!put(wav) || !put(j)) break
                    wav.delete(); j.delete()
                }
            }
        }
    }

    private fun put(f: File): Boolean = runCatching {
        val c = URL("$base/v1/$id/${f.name}").openConnection() as HttpURLConnection
        try {
            c.requestMethod = "PUT"; c.doOutput = true; c.connectTimeout = 20_000; c.readTimeout = 60_000
            c.setFixedLengthStreamingMode(f.length())
            f.inputStream().use { i -> c.outputStream.use { i.copyTo(it) } }
            c.responseCode == 200
        } finally { c.disconnect() }
    }.getOrElse { Log.w("Tasmee3", "contribute: $it"); false }

    /** The reader took the consent back: what still waits here is never sent. */
    fun stop() { synchronized(lock) { try { out?.close() } catch (_: IOException) {}; out = null }; dir.deleteRecursively() }

    /** Deletes all that this phone sent, and what waits here. False when the server wasn't reached. */
    suspend fun forget(): Boolean = withContext(Dispatchers.IO) {
        val gone = sending.withLock {
            dir.listFiles()?.forEach { it.delete() }
            // Nothing was ever sent under an id that was never made.
            settings.contributeId.isEmpty() || runCatching {
                val c = URL("$base/v1/$id").openConnection() as HttpURLConnection
                try { c.requestMethod = "DELETE"; c.connectTimeout = 20_000; c.readTimeout = 60_000; c.responseCode == 200 } finally { c.disconnect() }
            }.getOrDefault(false)
        }
        gone
    }

    companion object {
        /** Where worker/worker.js runs; empty until it does, and then nothing of this shows. */
        private const val MOST = 25L * 1024 * 1024 - 44
        const val BASE = "https://tasmee3-recordings.ahmadalatiyah.workers.dev"

        /** The start of a 16 kHz mono 16-bit WAV with [bytes] of sound after it. */
        fun header(bytes: Int): ByteArray = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
            .put("RIFF".toByteArray()).putInt(36 + bytes).put("WAVEfmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
            .putInt(Mic.RATE).putInt(Mic.RATE * 2).putShort(2).putShort(16).put("data".toByteArray()).putInt(bytes).array()
    }
}
