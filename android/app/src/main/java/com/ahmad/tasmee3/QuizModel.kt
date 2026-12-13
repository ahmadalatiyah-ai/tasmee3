package com.ahmad.tasmee3

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.viewModelScope
import com.ahmad.tasmee3.core.Quiz
import com.ahmad.tasmee3.core.QuizCard
import com.ahmad.tasmee3.core.QuizPool
import com.ahmad.tasmee3.core.QuizResult
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** «اختبرني»: the start of a random passage is shown and the reader goes on from memory. */
class QuizModel(private val app: AppModel, text: TextItem?, range: IntRange?) {
    enum class Phase { SETUP, ASKING, RESULT }
    enum class Source { ONE, DONE, WEAK }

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
    /** The question on screen has been answered; its words stay up until «التالي». */
    var answered by mutableStateOf(false)
        private set
    /** The microphone was on when the question ended: the next one starts listening by itself. */
    private var keepListening = false
    /** The current recognition task began before anything past the opening was read. */
    private var fromPrompt = false

    val done = app.texts.filter { app.progress.done(it.title) }
    private var weak by mutableStateOf(emptyList<QuizPool>())
    val weakCount get() = weak.sumOf { it.starts.size }
    var text by mutableStateOf(text ?: app.texts.firstOrNull { it.title == app.progress.last } ?: app.texts.firstOrNull())
        private set
    var range by mutableStateOf(range)
        private set
    var source by mutableStateOf(if (text == null && done.isNotEmpty()) Source.DONE else Source.ONE)
        private set
    var making by mutableStateOf(false)
        private set
    /** The chosen segments were too short to ask about. */
    var nothing by mutableStateOf(false)

    init { findWeak() }

    val wrong get() = results.filter { !it.ok }
    val textLabel: String
        get() {
            val t = text ?: return ""
            val r = range ?: return t.title
            return if (r.first == r.last) "${t.title} · مقطع ${arNum(r.first + 1)}"
            else "${t.title} · مقاطع ${arNum(r.first + 1)}–${arNum(r.last + 1)}"
        }

    private fun findWeak() {
        val hard = app.texts.map { it to app.progress.weak(it.title) }.filter { it.second.isNotEmpty() }
        app.viewModelScope.launch {
            weak = withContext(Dispatchers.Default) {
                hard.map { QuizPool(it.first, Quiz.segments(it.first, it.second)) }.filter { it.starts.isNotEmpty() }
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

    private val pools get() = when (source) {
        Source.ONE -> listOfNotNull(text?.let { QuizPool(it, range) })
        Source.DONE -> done.map { QuizPool(it, null) }
        Source.WEAK -> weak
    }
    val canBegin get() = !making && pools.isNotEmpty()

    fun begin() {
        val p = pools
        making = true
        nothing = false
        app.viewModelScope.launch {
            val c = withContext(Dispatchers.Default) { Quiz.make(p, app.settings.quizCount, app.settings.quizLength) }
            making = false
            if (c.isEmpty()) nothing = true else begin(c)
        }
    }

    private fun begin(c: List<QuizCard>) {
        cards = c
        results = emptyList()
        show(0)
        phase = Phase.ASKING
    }

    fun practiseWrong() = begin(wrong.map { it.card }.shuffled())

    fun setup() { findWeak(); phase = Phase.SETUP }
    fun finish() { speech.stop(); phase = Phase.RESULT }

    private fun show(i: Int) {
        at = i
        answered = false
        val c = cards[i]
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
        keepListening = speech.listening
        speech.stop()
        results = results + QuizResult(cards[at], live.now, skipped)
        // A skipped question counts as weak at the word the reader was stuck on.
        app.progress.recordWeak(live.now, stuck = skipped)
    }

    fun next() {
        if (!answered) answer(skipped = true)
        if (at + 1 >= cards.size) { phase = Phase.RESULT; return }
        show(at + 1)
        if (keepListening) speech.start()
    }

    fun taskStarted() {
        live.act { taskStarted() }
        fromPrompt = phase == Phase.ASKING && live.now.pos == cards[at].prompt
    }

    fun heard(words: List<String>, final: Boolean) {
        if (phase != Phase.ASKING || answered) return
        live.act {
            heardNow = words.takeLast(8).joinToString(" ")
            feed(if (fromPrompt) Quiz.afterPrompt(words, this.words, cards[at].prompt, final) else words, final)
        }
        if (final) taskStarted()
        if (live.now.finished) answer(skipped = false)
    }
}
