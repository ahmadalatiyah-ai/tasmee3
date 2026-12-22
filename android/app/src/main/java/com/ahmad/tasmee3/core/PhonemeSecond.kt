package com.ahmad.tasmee3.core

/**
 * A second opinion on the Qur'an while Tilawa follows the reader, from the Arabic phoneme model. The
 * model's letters are laid against the text by a [PhonemeFeed] that keeps its own place beside the
 * reader's; a word it heard as another word, once the reader is past it, takes them back to it. It
 * never moves the reader on. As ios/Tasmee3/PhonemeSecond.swift: change both.
 */
class PhonemeSecond(words: List<Word>) {
    private val feed = PhonemeFeed(words, quran = true)
    /** Where the feed is, in the text. */
    private var at = 0
    private var lastPos = -1
    /** Words heard wrong that the reader (as Tilawa has them) is not yet past. */
    private val waiting = sortedMapOf<Int, Double>()
    private val times = HashMap<Int, Int>()
    /** The first words after the feed is put at the reader's place are heard from their middle. */
    private var sureFrom = 0
    private var clock = 0.0
    /** Where [Session] is, and whether it is stopped at a word. */
    var pos: (() -> Int)? = null
    var held: (() -> Boolean)? = null
    /** Word `i` was read as another word; returns whether the reader was taken back to it. */
    var onWrong: ((Int) -> Boolean)? = null
    val log get() = feed.log

    init {
        feed.expected = { at }
        feed.held = { false }
        feed.onWords = { w, _ ->
            if (w.last() == PhonemeFeed.WRONG && at >= sureFrom) waiting[at] = clock
            at += 1
        }
    }

    fun hear(s: String, now: Double = PhonemeFeed.clock()) { sync(now); feed.hear(s, now); fire(now) }
    fun tick(now: Double = PhonemeFeed.clock()) { sync(now); feed.tick(now); fire(now) }

    private fun sync(now: Double) {
        clock = now
        val p = pos?.invoke() ?: 0
        if (lastPos < 0 || held?.invoke() == true || p < lastPos || p - lastPos > JUMP || at < p - BACK || at > p + AHEAD) {
            feed.reset(); at = p; sureFrom = p + GRACE; waiting.clear()
        }
        lastPos = p
    }

    private fun fire(now: Double) {
        val p = pos?.invoke() ?: 0
        for ((i, since) in waiting.toList()) {
            if (now - since > KEEP || p - i > BACK) { waiting.remove(i); continue }
            if (i >= p) continue
            waiting.remove(i)
            if ((times[i] ?: 0) >= TRIES) continue
            times[i] = (times[i] ?: 0) + 1
            if (onWrong?.invoke(i) == true) { lastPos = -1; return }
        }
    }

    private companion object {
        /** A word is taken back at most so often, and only if passed a moment ago. */
        const val TRIES = 2
        const val BACK = 12
        /** The feed is put at the reader's place again when it is this far behind or ahead of it, or
         *  when the reader's place moves by more than [JUMP] words at once (they began elsewhere). */
        const val AHEAD = 8
        const val JUMP = 4
        const val GRACE = 2
        const val KEEP = 6.0
    }
}
