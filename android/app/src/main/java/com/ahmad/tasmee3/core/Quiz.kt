package com.ahmad.tasmee3.core

/**
 * One question of «اختبرني»: some segments in a row, of which the reader sees only the
 * first [prompt] words and recites the rest. [hadith]: set when it is about a narration.
 * [ayah]: in a question about the Qur'an, the line of the ayah asked for (the ayah before it is the
 * opening); [middle]: a very long ayah asked from its middle.
 */
data class QuizCard(val item: TextItem, val segs: IntRange, val prompt: Int, val hadith: HadithQuestion? = null,
    val ayah: Int? = null, val middle: Boolean = false) {
    val id get() = "${item.title}#${segs.first}"
}

/** What a question about a narration asks for. */
enum class HadithAsk(val bit: Int, val label: String) {
    /** Its opening is shown, and the reader goes on. */
    REST(1, "أكمل الرواية"),
    /** Only its subject and who said it are shown. */
    WHOLE(2, "سمّعها من موضوعها"),
    /** All of it is shown: who said it? */
    WHO(4, "من القائل؟"),
}

/** [names]: the choices for «من القائل؟». */
data class HadithQuestion(val by: String, val text: String, val ask: HadithAsk, val names: List<String>)

/** Segments a test may ask about, for one text: where a question may start, and the last segment it may reach. */
class QuizPool(val item: TextItem, val starts: List<Int>, val last: Int = item.lines.size - 1) {
    /** Starts asked before the others: the segments with words got wrong time after time. */
    var first: Set<Int> = emptySet()
    constructor(item: TextItem, range: IntRange?) : this(
        item,
        (range ?: item.lines.indices).filter { it in item.lines.indices },
        minOf(range?.last ?: Int.MAX_VALUE, item.lines.size - 1),
    )
}

/** Same rules as ios/Tasmee3/Quiz.swift. */
object Quiz {
    /** Readers often say the opening aloud before going on: those words are taken off the start of what was heard. */
    fun afterPrompt(heard: List<String>, words: List<Word>, prompt: Int, final: Boolean): List<String> {
        val h = heard.map { AR.norm(it) }
        if (h.isEmpty() || prompt > words.size) return heard
        for (i in 0 until prompt) {
            val n = minOf(prompt - i, h.size)
            if ((0 until n).all { AR.same(h[it], words[i + it].n) }) {
                // The hidden words can start like the opening does («اللهم اغفر لي الذنوب
                // التي…» twice): go by the place that fits more of what was heard, and wait
                // for more words while both fit the same.
                val opening = fit(h, words, i)
                val hidden = fit(h, words, prompt)
                val c = compareValuesBy(hidden, opening, { it.first }, { it.second })
                if (c == 0) return if (final || hidden.first < h.size) heard else emptyList()
                if (c > 0) return heard
                return heard.drop(n)
            }
        }
        return heard
    }

    /** How many heard words fit the text in a row from [at], and how many of them exactly. */
    private fun fit(h: List<String>, words: List<Word>, at: Int): Pair<Int, Int> {
        var n = 0
        var exact = 0
        while (n < h.size && at + n < words.size && AR.same(h[n], words[at + n].n)) {
            if (h[n] == words[at + n].n) exact += 1
            n += 1
        }
        return n to exact
    }

    /** Segments holding any of the words [gids] (indices in the whole text). */
    fun segments(item: TextItem, gids: Set<Int>): List<Int> {
        var from = 0
        return item.lines.indices.filter { i ->
            val to = from + AR.wordCount(item.lines[i], item.shown != null)
            val hit = gids.any { it in from until to }
            from = to
            hit
        }
    }

    /** Up to [count] questions from random places, [length] segments each, not overlapping. */
    fun make(pools: List<QuizPool>, count: Int, length: Int): List<QuizCard> {
        val places = pools.flatMapIndexed { p, pool -> pool.starts.map { p to it } }.shuffled()
            .sortedByDescending { (p, s) -> s in pools[p].first }   // stable: the rest stay shuffled
        val texts = mutableMapOf<Int, List<Word>>()
        val used = mutableMapOf<Int, MutableSet<Int>>()
        val cards = mutableListOf<QuizCard>()
        val unclear = mutableListOf<Pair<Int, QuizCard>>()
        fun take(p: Int, c: QuizCard) {
            val u = used.getOrPut(p) { mutableSetOf() }
            if (cards.size >= count || c.segs.any { it in u }) return
            u.addAll(c.segs)
            cards.add(c)
        }
        for ((p, s) in places) {
            if (cards.size == count) break
            val words = texts.getOrPut(p) { Session.wordsOf(pools[p].item) }
            val (c, clear) = card(pools[p], words, s, length) ?: continue
            if (clear) take(p, c) else unclear.add(p to c)
        }
        // Only when there isn't enough else to ask: openings that come more than once.
        for ((p, c) in unclear) take(p, c)
        return cards
    }

    /**
     * Questions about the Qur'an, where each line is an ayah: the ayah before is shown (or the
     * basmala line), and the reader recites [length] ayat from the start of the next. Random
     * places, not overlapping, up to [count].
     */
    fun makeQuran(pools: List<QuizPool>, count: Int, length: Int, random: kotlin.random.Random = kotlin.random.Random): List<QuizCard> {
        val places = pools.flatMapIndexed { p, pool -> pool.starts.filter { (pool.item.marks?.getOrNull(it) ?: 0) > 0 }.map { p to it } }.shuffled(random)
        val used = mutableMapOf<Int, MutableSet<Int>>()
        val cards = mutableListOf<QuizCard>()
        for ((p, s) in places) {
            if (cards.size == count) break
            val c = quranCard(pools[p], s, length, random) ?: continue
            val u = used.getOrPut(p) { mutableSetOf() }
            if (c.segs.any { it in u }) continue
            u.addAll(c.segs)
            cards.add(c)
        }
        return cards
    }

    /** Fewer hidden words than this are not a question; an ayah this long may be asked from its middle. */
    private const val LEAST = 4
    private const val LONG = 40

    private fun quranCard(pool: QuizPool, s: Int, length: Int, random: kotlin.random.Random): QuizCard? {
        val item = pool.item
        fun n(i: Int) = AR.wordCount(item.lines[i], item.shown != null)
        if (n(s) >= LONG && random.nextBoolean()) return QuizCard(item, s..s, n(s) / 2, ayah = s, middle = true)
        var end = minOf(s + length - 1, pool.last)
        if (s > end) return null
        fun hidden() = (s..end).sumOf { n(it) }
        while (hidden() < LEAST && end < pool.last) end += 1
        if (hidden() < LEAST) return null
        return if (s == 0) QuizCard(item, s..end, 0, ayah = s) else QuizCard(item, s - 1..end, n(s - 1), ayah = s)
    }

    /**
     * The card at segment [s], and whether its opening words are found only once in the text.
     * Many segments start alike («السلام عليك يا…»): the opening is made longer, up to eight
     * words, until it tells them apart.
     */
    private fun card(pool: QuizPool, words: List<Word>, s: Int, length: Int): Pair<QuizCard, Boolean>? {
        var end = minOf(s + length - 1, pool.last)
        if (s > end) return null
        val a = words.indexOfFirst { it.seg == s }
        if (a < 0) return null
        fun count() = words.drop(a).takeWhile { it.seg <= end }.size
        while (count() < 6 && end < pool.last) end += 1
        val n = count()
        if (n < 6 || (a until a + 3).any { words[it].opt }) return null
        var prompt = 3
        while (true) {
            val times = (0..words.size - prompt).count { i -> (0 until prompt).all { words[i + it].n == words[a + it].n } }
            if (times == 1) return QuizCard(pool.item, s..end, prompt) to true
            if (prompt >= 8 || prompt + 1 > n - 3 || words[a + prompt].opt) break
            prompt += 1
        }
        return QuizCard(pool.item, s..end, prompt) to false
    }
}

/**
 * How one question went. [mistakes]: words read wrong or revealed. [missed]: words passed
 * without being heard; the recogniser misses one now and then, so only several spoil an answer.
 */
class QuizResult(val card: QuizCard, val mistakes: Int, val missed: Int, val skipped: Boolean) {
    constructor(card: QuizCard, session: Session, skipped: Boolean) : this(
        card,
        session.words.count { !it.opt && !it.prior && (it.revealed || it.id in session.errAt) },
        session.missedCount,
        skipped,
    )

    /** «من القائل؟»: one name was picked, or none. */
    constructor(card: QuizCard, right: Boolean, skipped: Boolean) : this(card, if (right || skipped) 0 else 1, 0, skipped)

    val ok get() = !skipped && mistakes == 0 && missed < 3
}
