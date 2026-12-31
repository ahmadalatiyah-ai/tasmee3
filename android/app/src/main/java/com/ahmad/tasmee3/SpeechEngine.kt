package com.ahmad.tasmee3

import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * What listens to the reader: an engine of the app's own ([Ear]) when there is one for the text, else
 * Android's speech recogniser (Arabic), kept listening: it ends after each pause, so a new task is
 * started every time until the reader stops.
 */
class SpeechEngine(private val context: Context) {
    var listening by mutableStateOf(false)
        private set
    var status by mutableStateOf("")
        private set

    /** Words heard so far in the current task, and whether the task is final. */
    var onWords: ((List<String>, Boolean) -> Unit)? = null
    /** Start of every task: the word list begins again from zero. */
    var onTaskStart: (() -> Unit)? = null
    /** Expected words, offered to the recogniser at the start of every task. */
    var hints: (() -> List<String>)? = null

    /** The engine to hear the text being read, if any; and what sets it going. */
    var ear: (() -> Ear?)? = null
    var onEar: ((Ear) -> Unit)? = null
    /** The engine listening now. */
    private var hearing: Ear? = null
    private var kept = false

    /** Whether the reading should be kept this time, and who keeps it. */
    var keep: (() -> Boolean)? = null
    var onOpen: (() -> Unit)? = null
    var onAudio: ((ByteArray, Int) -> Unit)? = null
    var onClose: (() -> Unit)? = null
    /** The app holds the microphone and passes the sound on; null when the recogniser holds it. */
    private var mic: Mic? = null
    private val prefs = context.getSharedPreferences("speech", Context.MODE_PRIVATE)
    /** This phone's recogniser has heard sound passed on by the app. */
    private var takesSound
        get() = prefs.getBoolean(TAKES, false)
        set(v) = prefs.edit().putBoolean(TAKES, v).apply()
    /** Readings in which it didn't. One may be a noisy room, so it takes three to give up. */
    private var refused
        get() = prefs.getInt(REFUSED, 0)
        set(v) = prefs.edit().putInt(REFUSED, v).apply()
    /** The reading can't be kept on this phone. */
    val cantKeep get() = Build.VERSION.SDK_INT < 33 || (!takesSound && refused >= 3)
    /** Tasks in a row that heard nothing although someone was reading. */
    private var deaf = 0

    private val main = Handler(Looper.getMainLooper())
    var useHints = true
    var offline = false
    var tone = true
    private var toneDue = false
    private var recognizer: SpeechRecognizer? = null
    private var generation = 0
    private var lastWords = emptyList<String>()
    /** Tasks in a row that failed before hearing anything. */
    private var failStreak = 0

    init { current = this }

    fun toggle() = if (listening) stop() else start()

    fun permissionDenied() {
        status = "لم يُسمح بالميكروفون. فعّله من إعدادات التطبيق."
    }

    fun start() {
        if (listening) return
        val e = ear?.invoke()
        if (e?.state == Ear.State.LOADING) {
            // The first reading after the app starts: the engine is a few seconds from ready.
            listening = true
            status = PREPARING
            val gen = ++generation
            main.postDelayed({ if (listening && gen == generation) { listening = false; status = ""; start() } }, 250)
            return
        }
        if (e?.state == Ear.State.READY) { open(e); return }
        if (!SpeechRecognizer.isRecognitionAvailable(context)) {
            status = "التعرف على الكلام غير متوفر على هذا الجهاز (ثبّت تطبيق Google)."
            return
        }
        listening = true
        status = LISTENING
        failStreak = 0
        // The notes play once the recogniser is ready, so the first word said after them is
        // heard (they used to play first, and listening began about a second later).
        ++generation
        toneDue = tone
        open()
    }

    private fun open(e: Ear) {
        ++generation
        kept = keep?.invoke() == true
        if (kept) onOpen?.invoke()
        e.onFail = { fail("توقّف محرك التسميع على هذا الجهاز. اضغط الميكروفون ليسمعك محرك قوقل.") }
        val m = Mic({ if (hearing != null) fail("انقطع الميكروفون. اضغط لتكمل.") }) { b, n ->
            if (kept) onAudio?.invoke(b, n)
            e.push(FloatArray(n / 2) { ((b[2 * it + 1].toInt() shl 8) or (b[2 * it].toInt() and 0xFF)) / 32768f })
        }
        if (!m.open()) {
            if (kept) onClose?.invoke()
            status = "تعذّر تشغيل الميكروفون."
            return
        }
        listening = true
        status = LISTENING
        mic = m; hearing = e
        onEar?.invoke(e)
        if (tone) Tone.play(context)
    }

    private fun open() {
        kept = true
        deaf = 0
        if (!cantKeep && keep?.invoke() == true) {
            onOpen?.invoke()
            mic = Mic({ closeMic() }) { b, n -> onAudio?.invoke(b, n) }.takeIf { it.open() }
            if (mic == null) onClose?.invoke()
        }
        beginTask()
    }

    private fun closeMic() {
        mic?.let { it.close(); if (kept) onClose?.invoke() }
        mic = null
    }

    /** A task is over. If the recogniser doesn't hear what the app passes on, let it have the microphone. */
    private fun checkHearing(heard: Boolean) {
        val m = mic ?: return
        if (heard) { deaf = 0; if (!takesSound) takesSound = true; m.quiet(); return }
        if (m.voiced > 2) deaf += 1
        m.quiet()
        if (deaf >= 2) {
            Log.w("Tasmee3", "the recogniser doesn't hear the app's sound")
            if (!takesSound) refused += 1
            closeMic()
        }
    }

    fun stop() {
        generation += 1
        listening = false
        toneDue = false
        if (status == LISTENING || status == PREPARING) status = ""
        // (Its last words while the recording is still open, to be found in it.)
        hearing?.let { hearing = null; it.stop() }
        recognizer?.cancel()
        closeMic()
        lastWords = emptyList()
    }

    /** Lets the recogniser go, when the app is done with it. */
    fun release() {
        stop()
        recognizer?.destroy()
        recognizer = null
    }

    private fun fail(why: String) {
        stop()
        status = why
    }

    private fun beginTask() {
        if (!listening) return
        generation += 1
        lastWords = emptyList()
        onTaskStart?.invoke()
        // The same recogniser is kept from task to task: making a new one right after
        // another is closed gets "server disconnected".
        val r = recognizer ?: SpeechRecognizer.createSpeechRecognizer(context).also { recognizer = it }
        r.setRecognitionListener(Listener(generation))
        r.startListening(intent())
    }

    private fun intent() = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
        putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
        putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ar-SA")
        putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
        putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, context.packageName)
        // A reciter pauses for breath: ask for a longer silence before the task ends.
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS, 4000)
        putExtra(RecognizerIntent.EXTRA_SPEECH_INPUT_POSSIBLY_COMPLETE_SILENCE_LENGTH_MILLIS, 4000)
        if (offline) putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        if (Build.VERSION.SDK_INT >= 33) {
            // Recognisers that support it give one result after another without stopping.
            putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION,
                RecognizerIntent.EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS)
            mic?.let {
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE, it.begin())
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT, 1)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE, Mic.RATE)
            }
            if (useHints) putStringArrayListExtra(RecognizerIntent.EXTRA_BIASING_STRINGS, ArrayList(hints?.invoke().orEmpty()))
        }
    }

    private fun restart(after: Long) {
        val gen = generation
        main.postDelayed({ if (listening && gen == generation) beginTask() }, after)
    }

    private inner class Listener(private val gen: Int) : RecognitionListener {
        private val mine get() = listening && gen == generation

        private fun words(b: Bundle?): List<String> =
            b?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull().orEmpty()
                .split(' ', '\n', '،', '.').filter { it.isNotEmpty() }

        override fun onPartialResults(b: Bundle?) {
            if (!mine) return
            val w = words(b)
            if (w.isEmpty()) return
            failStreak = 0
            lastWords = w
            checkHearing(true)
            onWords?.invoke(w, false)
        }

        private fun finished(b: Bundle?) {
            val w = words(b).ifEmpty { lastWords }
            lastWords = emptyList()
            checkHearing(w.isNotEmpty())
            if (w.isNotEmpty()) { failStreak = 0; onWords?.invoke(w, true) }
        }

        override fun onSegmentResults(b: Bundle) { if (mine) finished(b) }
        override fun onEndOfSegmentedSession() { if (mine) restart(50) }
        override fun onResults(b: Bundle?) { if (mine) { finished(b); if (mine) restart(50) } }

        override fun onError(error: Int) {
            if (!mine) return
            Log.w("Tasmee3", "speech error $error")
            // What was heard before the task broke off still counts.
            finished(null)
            if (!mine) return
            when (error) {
                // Nobody spoke for a while: just go on listening.
                SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> { failStreak = 0; restart(50) }
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> { stop(); permissionDenied() }
                12, 13 -> fail("العربية غير مفعّلة للتعرف على الكلام في هذا الجهاز.") // LANGUAGE_NOT_SUPPORTED / UNAVAILABLE
                else -> {
                    failStreak += 1
                    recognizer?.destroy()
                    recognizer = null
                    if (failStreak < 4) restart(300L * failStreak)
                    else if (error == SpeechRecognizer.ERROR_NETWORK || error == SpeechRecognizer.ERROR_NETWORK_TIMEOUT)
                        fail("لا يوجد اتصال بالإنترنت، وهو مطلوب للتعرف على الكلام.")
                    else fail("التعرف على الكلام لا يعمل على هذا الجهاز الآن ($error).")
                }
            }
        }

        override fun onReadyForSpeech(p: Bundle?) {
            if (mine && toneDue) { toneDue = false; Tone.play(context) }
        }
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(v: Float) {}
        override fun onBufferReceived(b: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(t: Int, p: Bundle?) {}
    }

    companion object {
        private const val TAKES = "takesSound"
        private const val REFUSED = "refusedSound"
        private const val LISTENING = "اقرأ الآن…"
        private const val PREPARING = "يُجهَّز محرك التسميع…"
        /** The engine in use, for the debug build's stand-in recogniser. */
        var current: SpeechEngine? = null
            private set
    }
}
