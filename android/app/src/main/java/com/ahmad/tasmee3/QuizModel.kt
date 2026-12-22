package com.ahmad.tasmee3

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.viewModelScope
import com.ahmad.tasmee3.core.HadithAsk
import com.ahmad.tasmee3.core.Quiz
import com.ahmad.tasmee3.core.QuizCard
import com.ahmad.tasmee3.core.QuizPool
import com.ahmad.tasmee3.core.QuizResult
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A test about the narrations: questions on what is known, or those whose day has come. */
enum class HadithTest { TEST, REVIEW }

/** «اختبرني»: the start of a random passage is shown and the reader goes on from memory. */
/** [quran]: about the Qur'an, by ayah; the other texts have their own test, without it. */
class QuizModel(private val app: AppModel, text: TextItem?, range: IntRange?, val hadith: HadithTest? = null, val quran: Boolean = false) {
    enum class Phase { SETUP, ASKING, RESULT }
    enum class Source { ONE, DONE, WEAK }
    /** What a test about the Qur'an covers; kept by its place (Settings.quizPick), [NOW] aside. */
    enum class Scope { DONE, CHOSEN, NOW }

    /** What this test may ask about. */
    val texts = app.texts.filter { (it.cat == QURAN) == quran }
    /** Opened from a text being read: the test is about it. */
    val fromText = text != null
    /** The text being read, when the test was opened from it. */
    val reading = text.takeIf { quran }
    /** Those that carry «تم» (of the Qur'an: surahs and ajza'). */
    val done = texts.filter { app.progress.done(it.title) }
    // Nothing chosen before: all that was completed, when there is any.
    var scope by mutableStateOf(when {
        reading != null -> Scope.NOW
        app.settings.quizPick == 1 || done.isEmpty() -> Scope.CHOSEN
        else -> Scope.DONE
    })
        private set
    val chosen get() = app.settings.quizSurahs.split("\n").filter { it.isNotEmpty() }.toSet()

    fun pick(s: Scope) {
        scope = s
        if (s != Scope.NOW) app.settings.quizPick = s.ordinal
        nothing = false
    }

    /** «مسح الكل»: nothing is chosen any more. */
    fun clearChosen() { app.settings.quizSurahs = "" }

    fun toggle(surah: String) {
        val c = chosen
        app.settings.quizSurahs = (if (surah in c) c - surah else c + surah).joinToString("\n")
        pick(Scope.CHOSEN)
    }

    val live = LiveSession()
    private val speech get() = app.speech
    var phase by mutableStateOf(Phase.SETUP)
        private set
    var cards by mutableStateOf(emptyList<QuizCard>())
        private set
    var at by mutableIntStateOf(0)
        private set
    var results by mutableStateOf(emptyList<QuizResult>())
        private set
    /** The question's recording, and for a wrong answer its recital and recording, by its place in [results], for «راجع». */
    var voice: Voice? = null
        private set
    val reviews = androidx.compose.runtime.mutableStateMapOf<Int, Pair<Session, Voice>>()
    /** The question on screen has been answered; its words stay up until «التالي». */
    var answered by mutableStateOf(false)
        private set
    /** The microphone was on when the question ended: the next one starts listening by itself. */
    private var keepListening = false
    /** The current recognition task began before anything past the opening was read. */
    private var fromPrompt = false

    private var weak by mutableStateOf(emptyList<QuizPool>())
    val weakCount get() = weak.sumOf { it.starts.size }
    var text by mutableStateOf(text ?: texts.firstOrNull { it.title == app.progress.last } ?: texts.firstOrNull())
        private set
    var range by mutableStateOf(range)
        private set
    var source by mutableStateOf(if (text == null && done.isNotEmpty()) Source.DONE else Source.ONE)
        private set
    var making by mutableStateOf(false)
        private set
    /** The chosen segments were too short to ask about. */
    var nothing by mutableStateOf(false)

    /** The name picked for «من القائل؟». */
    var picked by mutableStateOf<String?>(null)
        private set
    /** The question on screen is answered by picking a name, not by reciting. */
    val asksWho get() = cards.getOrNull(at)?.hadith?.ask == HadithAsk.WHO
    val known = if (hadith == null) emptyList() else app.known

    init {
        if (hadith == HadithTest.REVIEW) begin(app.progress.hadith.due(known).take(20).map { HadithQuiz.card(it, HadithAsk.WHOLE, app.hadiths.all) })
        else if (hadith == null && !quran) findWeak()
    }

    val wrong get() = results.filter { !it.ok }
    val textLabel: String
        get() {
            val t = text ?: return ""
            val r = range ?: return t.title
            return if (r.first == r.last) "${t.title} · مقطع ${arNum(r.first + 1)}"
            else "${t.title} · مقاطع ${arNum(r.first + 1)}–${arNum(r.last + 1)}"
        }

    private fun findWeak() {
        val hard = texts.map { Triple(it, app.progress.weak(it.title) + app.progress.chronic(it.title), app.progress.chronic(it.title)) }.filter { it.second.isNotEmpty() }
        app.viewModelScope.launch {
            weak = withContext(Dispatchers.Default) {
                hard.map { (t, words, chronic) ->
                    QuizPool(t, Quiz.segments(t, words)).apply { first = Quiz.segments(t, chronic).toSet() }
                }.filter { it.starts.isNotEmpty() }
            }
            if (weak.isEmpty() && source == Source.WEAK) source = Source.ONE
        }
    }

    fun pick(s: Source) { source = s; nothing = false }

    fun pick(t: TextItem) {
        if (t.title != text?.title) range = null
        text = t
        pick(Source.ONE)
    }

    private val pools get() = if (quran) when (scope) {
        Scope.NOW -> listOfNotNull(reading?.let { QuizPool(it, range) })
        Scope.DONE -> done.map { QuizPool(it, null) }
        Scope.CHOSEN -> chosen.let { c -> texts.filter { it.title in c }.map { QuizPool(it, null) } }
    } else when (source) {
        Source.ONE -> listOfNotNull(text?.let { QuizPool(it, range) })
        Source.DONE -> done.map { QuizPool(it, null) }
        Source.WEAK -> weak
    }
    val canBegin get() = if (hadith != null) app.settings.quizAsks != 0 && known.isNotEmpty() else !making && pools.isNotEmpty()

    fun begin() {
        if (hadith != null) {
            val c = HadithQuiz.make(known, app.hadiths.all, app.settings.quizCount, app.settings.quizAsks, app.progress.hadith.recall) { app.progress.weak(it).isNotEmpty() }
            if (c.isNotEmpty()) begin(c)
            return
        }
        val p = pools
        making = true
        nothing = false
        app.viewModelScope.launch {
            val (n, l) = app.settings.quizCount to app.settings.quizLength
            val c = withContext(Dispatchers.Default) { if (quran) Quiz.makeQuran(p, n, l) else Quiz.make(p, n, l) }
            making = false
            if (c.isEmpty()) nothing = true else begin(c)
        }
    }

    private fun begin(c: List<QuizCard>) {
        clearVoices()
        cards = c
        results = emptyList()
        show(0)
        phase = Phase.ASKING
    }

    fun practiseWrong() = begin(wrong.map { it.card }.shuffled())

    fun setup() { if (hadith == null && !quran) findWeak(); phase = Phase.SETUP }
    fun finish() { speech.stop(); phase = Phase.RESULT }

    private fun show(i: Int) {
        at = i
        answered = false
        picked = null
        val c = cards[i]
        voice = if (app.settings.keepVoice) Voice(app.getApplication<android.app.Application>(), "quiz-$i") else null
        live.act {
            autoSkip = app.settings.autoSkip
            strict = app.settings.strict
            load(c.item, c.segs.toSet())
            restore(c.prompt)
        }
    }

    fun revealWord() {
        live.act { revealWord() }
        if (live.now.finished) answer(skipped = false)
    }

    private fun answer(skipped: Boolean) {
        if (answered) return
        answered = true
        if (asksWho) {
            results = results + QuizResult(cards[at], right = false, skipped = true)
            return
        }
        keepListening = speech.listening
        speech.stop()
        val r = QuizResult(cards[at], live.now, skipped)
        voice?.let { v -> if (!r.ok && !skipped) reviews[results.size] = live.now.snapshot() to v }
        results = results + r
        // A skipped question counts as weak at the word the reader was stuck on.
        app.progress.recordWeak(live.now, stuck = skipped, covered = true)
        val h = r.card.hadith
        if (h != null && (!r.ok || h.ask == HadithAsk.WHOLE)) app.progress.hadith.recited(r.card.item.title, r.ok)
    }

    fun pick(name: String) {
        if (answered) return
        answered = true
        picked = name
        results = results + QuizResult(cards[at], right = name == cards[at].hadith?.by, skipped = false)
    }

    fun next() {
        if (!answered) answer(skipped = true)
        if (at + 1 >= cards.size) { phase = Phase.RESULT; return }
        show(at + 1)
        if (keepListening && !asksWho) speech.start()
    }

    /** «قرأتها صحيحة» in a question's review: the answer is counted again without that mistake. */
    fun forgive(i: Int, run: List<Int>) {
        val (s, v) = reviews[i] ?: return
        v.stopPlaying()
        s.forgive(run)
        val r = results[i]
        results = results.toMutableList().also { it[i] = QuizResult(r.card, s, r.skipped) }
    }

    /** Leaving the test: its recordings go. */
    fun clearVoices() { reviews.values.forEach { it.second.clear() }; reviews.clear(); voice = null }

    fun taskStarted() {
        live.act { taskStarted() }
        fromPrompt = phase == Phase.ASKING && cards[at].prompt > 0 && live.now.pos == cards[at].prompt
    }

    fun heard(words: List<String>, final: Boolean) {
        if (phase != Phase.ASKING || answered || asksWho) return
        live.act {
            heardNow = words.takeLast(8).joinToString(" ")
            feed(if (fromPrompt) Quiz.afterPrompt(words, this.words, cards[at].prompt, final) else words, final)
        }
        voice?.note(live.now)
        if (final) taskStarted()
        if (live.now.finished) answer(skipped = false)
    }
}
