package com.ahmad.tasmee3

import android.app.ActivityManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.ahmad.tasmee3.core.ArabicModel
import com.ahmad.tasmee3.core.PhonemeFeed
import com.ahmad.tasmee3.core.PhonemeSecond
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.TilawaFeed
import com.ahmad.tasmee3.core.WState
import dev.tilawa.Passage
import dev.tilawa.SessionPolicy
import dev.tilawa.Tilawa
import dev.tilawa.TilawaEvent
import dev.tilawa.TilawaOptions
import dev.tilawa.TilawaSession
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/** An engine that hears the reader on the phone itself, in place of its recogniser. */
interface Ear {
    enum class State { NONE, LOADING, READY, FAILED }
    val state: State
    /** Follows the reader of [reading] from where they are. On the main thread, as is [stop]. */
    fun start(reading: LiveSession, item: TextItem, onWords: (List<String>, Boolean) -> Unit, onTaskStart: () -> Unit)
    /** 16 kHz mono sound, from the microphone's thread. */
    fun push(samples: FloatArray)
    fun stop()
    /** It broke down, or can't keep up, while listening. Its [state] is then FAILED. On the main thread. */
    var onFail: (() -> Unit)?
}

/** Samples: sound that waits for an engine this long (ten seconds) means the phone can't keep up with it. */
private const val BEHIND = 10 * 16000

private fun Session.red() = pos < words.size && words[pos].state == WState.BAD

/**
 * Du'a and ziyarat heard by an Arabic phoneme model (zipformer_p-arabic-v2: free for apps that are free, credited in
 * ios/ArabicModel/README.md). It writes the sounds said, whatever the words are, so a word said for another is heard as
 * what it was; [PhonemeFeed] lays its letters against the text for [Session]. The model (73 MB) comes inside the app;
 * nothing is sent anywhere. Also the Qur'an's second opinion ([startSecond]). As ios/Tasmee3/ArabicEar.swift.
 */
class SoundsEar(private val context: Context) : Ear {
    override var state by mutableStateOf(Ear.State.NONE)
        private set
    /** The model is in this build (it isn't in the public repository). */
    val shipped = runCatching { context.assets.list(FOLDER)?.contains(MODEL) == true }.getOrDefault(false)
    /** Seconds this phone takes over a second of sound; the second opinion is only for a phone with time to spare. */
    @Volatile private var pace = 1.0
    override var onFail: (() -> Unit)? = null
    private val waiting = AtomicInteger()
    val quick get() = pace < 0.3

    private val main = Handler(Looper.getMainLooper())
    private val queue = Executors.newSingleThreadExecutor { Thread(it, "sounds-ear") }
    /** Used on [queue] only. */
    private var model: ArabicModel? = null
    @Volatile private var active = 0
    private var run = 0
    private var feed: PhonemeFeed? = null
    private var second: PhonemeSecond? = null
    private var reading: LiveSession? = null

    /** Loads the model, in the background, and times it: a phone too slow to keep up is left to its recogniser. */
    fun prepare() {
        if (!shipped || state != Ear.State.NONE) return
        state = Ear.State.LOADING
        queue.execute {
            val t0 = System.nanoTime()
            var m: ArabicModel? = null
            runCatching {
                val spec = context.assets.open("$FOLDER/model.json").bufferedReader().use { it.readText() }
                val made = ArabicModel(spec) { env, options ->
                    // (Read in place from the APK, where it is not compressed.)
                    context.assets.openFd("$FOLDER/$MODEL").use { fd ->
                        fd.createInputStream().use { env.createSession(it.channel.map(java.nio.channels.FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.length), options) }
                    }
                }
                m = made
                val loaded = System.nanoTime()
                made.push(FloatArray(16000))      // (The first pieces are slower: not counted.)
                // (The best of a few: the app is still opening.)
                pace = (1..4).minOf { val t = System.nanoTime(); made.push(FloatArray(16000)); (System.nanoTime() - t) / 1e9 }
                made.reset()
                Log.i(TAG, "sounds: ready in ${(loaded - t0) / 1_000_000} ms, pace %.2f".format(pace))
                if (pace < SLOWEST) model = made
            }.onFailure { Log.w(TAG, "sounds: $it") }
            if (model == null) runCatching { m?.close() }
            val ready = model != null
            main.post { state = if (ready) Ear.State.READY else Ear.State.FAILED }
        }
    }

    override fun start(reading: LiveSession, item: TextItem, onWords: (List<String>, Boolean) -> Unit, onTaskStart: () -> Unit) {
        val s = reading.now
        s.exactInput = true
        this.reading = reading
        feed = PhonemeFeed(s.words).also { f ->
            f.expected = { s.pos }
            f.held = { s.red() }
            f.lenient = !s.strict
            f.onGoOn = { p, read -> reading.act { goOn(p, read) } }
            f.onBegin = { p -> reading.act { begin(p) } }
            f.onWords = onWords
            f.onTaskStart = onTaskStart
        }
        onTaskStart()
        listen()
    }

    /** The Qur'an, while Tilawa follows [reading]: [onWrong] for a word heard as another word. */
    fun startSecond(reading: LiveSession, onWrong: (Int) -> Boolean) {
        val s = reading.now
        second = PhonemeSecond(s.words).also { e -> e.pos = { s.pos }; e.held = { s.red() }; e.onWrong = onWrong }
        listen()
    }

    private fun listen() {
        run += 1
        active = run
        waiting.set(0)
        val mine = run
        queue.execute { runCatching { model?.reset() }.onFailure { broke(mine, it) } }
        main.removeCallbacks(ticks)
        main.postDelayed(ticks, TICK)
    }

    private val ticks = object : Runnable {
        override fun run() {
            // («دقيق» can be turned on or off while the reader recites.)
            reading?.now?.let { feed?.lenient = !it.strict }
            second?.tick(); feed?.tick()
            if (active != 0) main.postDelayed(this, TICK)
        }
    }

    override fun push(samples: FloatArray) {
        val mine = active
        if (mine == 0) return
        if (waiting.addAndGet(samples.size) > BEHIND) { active = 0; broke(mine, "behind"); return }
        queue.execute {
            // (Sound of a recital that is over is let go, not worked through.)
            if (mine != active) return@execute
            val heard = runCatching { model?.push(samples) }.onFailure { active = 0; broke(mine, it) }.getOrNull()
            waiting.addAndGet(-samples.size)
            if (!heard.isNullOrEmpty()) main.post { if (mine == active) { second?.hear(heard); feed?.hear(heard) } }
        }
    }

    private fun broke(mine: Int, why: Any) {
        Log.w(TAG, "sounds: $why")
        main.post {
            if (mine != run || (feed == null && second == null)) return@post
            // (As the second opinion it is only let go; Tilawa goes on.)
            if (second != null) dropSecond() else { state = Ear.State.FAILED; onFail?.invoke() }
        }
    }

    /** The second opinion is too much for this phone. */
    fun dropSecond() { if (second != null) { Log.w(TAG, "sounds: no second opinion"); pace = 1.0; stop() } }

    override fun stop() {
        active = 0
        main.removeCallbacks(ticks)
        // (Let go first: the last words may finish the text, and that stops the listening again.)
        val f = feed
        feed = null; second = null
        f?.finish()
        reading?.now?.exactInput = false
        reading = null
    }

    fun release() { stop(); queue.execute { model?.close(); model = null }; queue.shutdown() }

    private companion object {
        const val FOLDER = "arabic-model"
        const val MODEL = "zipformer_p_arabic_v2.int8.onnx"
        const val TICK = 300L
        const val SLOWEST = 0.7
    }
}

/**
 * The Qur'an heard by Tilawa (tilawa.dev: code MIT, model CC BY 4.0), on the phone. Its model and the Qur'an's text come
 * inside the app; nothing is sent to Tilawa (its usage counts are turned off). As ios/Tasmee3/TilawaEar.swift.
 */
class TilawaEar(private val context: Context, private val scope: CoroutineScope, private val sounds: SoundsEar) : Ear {
    override var state by mutableStateOf(Ear.State.NONE)
        private set
    /** Whether the sounds engine is to be asked too (the reader's setting). */
    var second = true
    override var onFail: (() -> Unit)? = null
    private val waiting = AtomicInteger()
    /** The Qur'an's surahs in order, by title. */
    var surahs: List<String> = emptyList()

    private val main = Handler(Looper.getMainLooper())
    private var tilawa: Tilawa? = null
    private var session: TilawaSession? = null
    private var job: Job? = null
    @Volatile private var feed: TilawaFeed? = null
    private var reading: LiveSession? = null
    private var refs: List<Pair<Int, Int>> = emptyList()
    private var surah = 0
    private var onWords: ((List<String>, Boolean) -> Unit)? = null
    private var onTaskStart: (() -> Unit)? = null

    /** Sound on its way to Tilawa, one piece after another; and the last seconds heard (see [begin]). Guarded by [lock]. */
    private val lock = Any()
    private var sink: Channel<FloatArray>? = null
    private val recent = ArrayDeque<FloatArray>()

    /** Loads the model, in the background: a few seconds, once in each run of the app. */
    fun prepare() {
        if (state != Ear.State.NONE) return
        // (Its tables take some 200 MB: a phone with little memory is left to its recogniser.)
        val memory = ActivityManager.MemoryInfo().also { context.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }
        if (memory.totalMem < LEAST_MEMORY) { state = Ear.State.FAILED; return }
        state = Ear.State.LOADING
        scope.launch {
            try {
                withContext(Dispatchers.IO) { unpack() }
                tilawa = Tilawa.create(context, TilawaOptions(tier = "lite", telemetry = false))
                state = Ear.State.READY
                Log.i(TAG, "tilawa: ready")
            } catch (e: CancellationException) { throw e } catch (e: Throwable) {
                state = Ear.State.FAILED
                Log.w(TAG, "tilawa: $e")
            }
        }
    }

    /** Puts the model and the text where Tilawa looks for what it downloaded, so nothing is downloaded. */
    private fun unpack() {
        val to = File(context.noBackupFilesDir, "tilawa")
        fun copy(path: String) {
            val inside = context.assets.list("$FOLDER/$path").orEmpty()
            if (inside.isNotEmpty()) { inside.forEach { copy("$path/$it") }; return }
            val file = File(to, path)
            if (file.exists()) return
            file.parentFile?.mkdirs()
            val part = File(file.path + ".unpacking")
            context.assets.open("$FOLDER/$path").use { i -> part.outputStream().use { o -> i.copyTo(o) } }
            if (!part.renameTo(file)) part.delete()
        }
        context.assets.list(FOLDER).orEmpty().forEach(::copy)
    }

    /** For each line of a Qur'an text: its surah and ayah (0 for a basmala); null if it isn't one. */
    fun refs(item: TextItem): List<Pair<Int, Int>>? {
        val marks = item.marks ?: return null
        if (item.part == 0) {
            val n = surahs.indexOf(item.title)
            return if (n < 0) null else marks.map { n + 1 to it }
        }
        var n = 0
        val out = marks.mapIndexed { i, m ->
            val h = item.heads?.getOrNull(i).orEmpty()
            if (h.isNotEmpty()) surahs.indexOf(h).let { if (it >= 0) n = it + 1 }
            n to m
        }
        return out.takeIf { n != 0 }
    }

    override fun start(reading: LiveSession, item: TextItem, onWords: (List<String>, Boolean) -> Unit, onTaskStart: () -> Unit) {
        this.reading = reading; this.onWords = onWords; this.onTaskStart = onTaskStart
        refs = refs(item) ?: return
        reading.now.exactInput = true
        synchronized(lock) { recent.clear() }
        begin()
        if (second && sounds.state == Ear.State.READY && sounds.quick) sounds.startSecond(reading) { w -> feed?.wrong(w, "محرك الأصوات سمعها كلمة أخرى") == true }
        main.removeCallbacks(ticks)
        main.postDelayed(ticks, TICK)
    }

    private val ticks = object : Runnable {
        override fun run() { feed?.tick(); if (reading != null) main.postDelayed(this, TICK) }
    }

    /** [heard]: what the microphone heard so far is given to Tilawa again (the reader began at an ayah further on: Tilawa
     *  checks their words only in a passage that starts there). */
    private fun begin(heard: Boolean = false) {
        val t = tilawa ?: return
        val live = reading ?: return
        val s = live.now
        if (s.words.isEmpty()) return
        val at = minOf(s.pos, s.words.size - 1)
        val line = refs.getOrNull(s.words[at].seg) ?: return
        val ayahs = refs.filter { it.first == line.first && it.second > 0 }.map { it.second }
        if (ayahs.isEmpty()) return
        surah = line.first
        val f = TilawaFeed(s.words, refs, at, stopped = s.words[at].state == WState.BAD)
        f.onWords = { w, final -> onWords?.invoke(w, final) }
        f.onTaskStart = { onTaskStart?.invoke() }
        f.expected = { s.pos }
        f.onBack = { p -> live.act { back(p) } }
        f.onBegin = { p ->
            live.act { begin(p) }
            if (s.pos == p) main.post { if (feed === f) { end(flush = false); begin(heard = true) } }
        }
        feed = f
        onTaskStart?.invoke()
        val sound = Channel<FloatArray>(Channel.UNLIMITED)
        synchronized(lock) {
            waiting.set(0)
            // (What is given again isn't counted as waiting.)
            if (heard) recent.forEach { sound.trySend(it) }
            sink = sound
        }
        job = scope.launch {
            var ts: TilawaSession? = null
            try {
                // (A slip is decided as the next word begins, not 2.5 s later, when the reader is five words on.)
                // (Stopped while it starts, it still has to be let go of.)
                ts = withContext(NonCancellable) { t.startMemorization(Passage(surah, maxOf(ayahs.min(), line.second), ayahs.max()), SessionPolicy(confirm = SessionPolicy.Confirm.AfterNextWord)) }
                val open = ts
                coroutineScope {
                    launch(start = CoroutineStart.UNDISPATCHED) { open.events.collect { if (feed === f) handle(it, f) } }
                    for (b in sound) { open.pushAudio(b); waiting.updateAndGet { maxOf(0, it - b.size) } }
                }
            } catch (e: CancellationException) { throw e } catch (e: Throwable) {
                broke(f, e)
            } finally { ts?.dispose() }
        }
    }

    private fun broke(f: TilawaFeed?, why: Any) {
        Log.w(TAG, "tilawa: $why")
        main.post { if (f != null && feed === f) { state = Ear.State.FAILED; onFail?.invoke() } }
    }

    private fun handle(e: TilawaEvent, f: TilawaFeed) {
        when (e) {
            is TilawaEvent.Position -> {
                val locked = e.state == "locked"
                // (Not yet sure where the reader is: only the basmala, which it hears as al-Fatiha's.)
                val o = (if (locked) e.observed.firstOrNull() else e.observed.firstOrNull { it.word.surah == 1 && it.word.ayah == 1 }) ?: return
                f.position(TilawaFeed.Ref(o.word.surah, o.word.ayah, o.word.word), TilawaFeed.Ref(o.spanStart.surah, o.spanStart.ayah, o.spanStart.word), locked, e.timeMs.toDouble())
            }
            is TilawaEvent.Checker -> f.checker(e.id, TilawaFeed.Ref(e.location.surah, e.location.ayah, e.location.word), e.state, e.errorClass, e.expected, e.observed)
            else -> return
        }
        nextSurah()
    }

    /** In a juz': the reader reached the next surah, which Tilawa follows in a session of its own. */
    private fun nextSurah() {
        val s = reading?.now ?: return
        val n = s.words.getOrNull(s.pos)?.let { refs.getOrNull(it.seg) }?.first ?: return
        if (n == surah || n == 0) return
        end()
        begin()
    }

    override fun push(samples: FloatArray) {
        synchronized(lock) {
            recent.addLast(samples)
            var n = recent.sumOf { it.size }
            while (n > KEEP) n -= recent.removeFirst().size
            sink?.let {
                it.trySend(samples)
                val late = waiting.addAndGet(samples.size)
                // (First the second opinion is let go, to leave the phone to Tilawa.)
                if (late > BEHIND / 2) main.post { sounds.dropSecond() }
                if (late > BEHIND) { sink = null; val f = feed; broke(f, "behind") }
            }
        }
        sounds.push(samples)
    }

    private fun end(flush: Boolean = true) {
        synchronized(lock) { sink?.close(); sink = null }
        job?.cancel(); job = null
        val f = feed
        feed = null
        if (flush) f?.finish()
    }

    override fun stop() {
        main.removeCallbacks(ticks)
        end()
        sounds.stop()
        reading?.now?.exactInput = false
        reading = null
    }

    /** (In a scope of its own: the app's is over by now.) */
    fun release() { stop(); tilawa?.let { t -> tilawa = null; CoroutineScope(Dispatchers.Default).launch { runCatching { t.dispose() } } } }

    private companion object {
        const val FOLDER = "tilawa-model"
        const val TICK = 300L
        const val LEAST_MEMORY = 2_700_000_000L
        /** Samples: fifteen seconds. */
        const val KEEP = 15 * 16000
    }
}

private const val TAG = "Tasmee3"
