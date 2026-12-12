package com.ahmad.tasmee3

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.TextItem
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** A session the screens can watch: reading [tick] in a composable redraws it after every change. */
class LiveSession {
    private val s = Session()
    private var tick by mutableIntStateOf(0)

    /** The session as it is now; the calling composable is redrawn when it changes. */
    val now: Session get() { tick; return s }

    fun act(block: Session.() -> Unit) {
        s.block()
        tick += 1
    }
}

class AppModel(app: Application) : AndroidViewModel(app) {
    val progress = Progress(app)
    val speech = SpeechEngine(app)
    val live = LiveSession()
    var texts by mutableStateOf(emptyList<TextItem>())
        private set
    val wordCounts = mutableStateMapOf<String, Int>()
    var current by mutableStateOf<TextItem?>(null)
        private set
    var reading by mutableStateOf(false)
        private set

    init {
        Theme.loadFonts(app.assets)
        viewModelScope.launch {
            val t = withContext(Dispatchers.IO) { Texts.bundled(app) }
            texts = t
            val counts = withContext(Dispatchers.Default) { t.associate { x -> x.title to x.lines.sumOf { AR.wordCount(it) } } }
            wordCounts.putAll(counts)
        }
        speech.onTaskStart = { live.act { taskStarted() } }
        speech.onWords = { words, final -> heard(words, final) }
        speech.hints = { hintStrings() }
    }

    private fun heard(words: List<String>, final: Boolean) {
        live.act {
            heardNow = words.takeLast(8).joinToString(" ")
            feed(words, final)
            if (final) taskStarted()
        }
        saveProgress()
    }

    fun open(t: TextItem) {
        speech.stop()
        current = t
        live.act {
            load(t)
            restore(if (progress.done(t.title)) 0 else progress.pos(t.title))
        }
        reading = true
    }

    fun leave() {
        speech.stop()
        progress.recordWeak(live.now)
        reading = false
    }

    fun revealWord() { live.act { revealWord() }; saveProgress() }
    fun revealSentence() { live.act { revealSentence() }; saveProgress() }

    fun startOver() {
        speech.stop()
        progress.recordWeak(live.now)
        live.act { resetProgress() }
        current?.let { progress.clear(it.title) }
    }

    private fun saveProgress() {
        val s = live.now
        if (reading) progress.save(s.title, s.pos, s.words.size)
        if (s.finished) speech.stop()
    }

    /** Next words of the expected text, as hints for the recogniser. */
    private fun hintStrings(): List<String> {
        val s = live.now
        val plain = s.words.drop(s.pos).take(60).map { AR.stripDiacritics(it.txt) }
        return (plain.distinct() + plain.windowed(3, 2).map { it.joinToString(" ") }).take(100)
    }

    override fun onCleared() = speech.stop()
}
