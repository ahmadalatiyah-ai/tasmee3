package com.ahmad.tasmee3.core

import kotlin.math.abs

/**
 * For du'a and ziyarat: the letters an Arabic phoneme model hears (ArabicEar), made into words for
 * [Session]. The model writes consonants as they were said, with no spaces: they are lined up
 * against the sounds of the text around the reader's place, and each word of the text is given as
 * itself when its sounds were heard, or as a word that is none of the text's when not.
 * Line for line ios/Tasmee3/PhonemeFeed.swift: change both. Times are in seconds.
 */
class PhonemeFeed(
    private val words: List<Word>,
    /** The Qur'an, as a second opinion ([PhonemeSecond]): its text marks what is said into the next letter, a «و» or «ي»
     *  that is said counts as a sound, and a word is another word only when other sounds were heard in its place. */
    private val quran: Boolean = false,
) {
    /** One sound of a word of the text as it may be heard: [may] when it can go unsaid (the «ن» of a tanwin, a «ة» read as «ه» at a stop). */
    data class Sound(val c: Char, val alt: Char? = null, val may: Boolean = false)

    private val sounds: List<List<Sound>> = words.indices.map {
        sounds(words[it].txt, words.getOrNull(it + 1)?.txt, quran, stop = it + 1 == words.size || words[it + 1].seg != words[it].seg)
    }

    /** Where [Session] is. */
    var expected: (() -> Int)? = null
    var onWords: ((List<String>, Boolean) -> Unit)? = null
    var onTaskStart: (() -> Unit)? = null
    /** [Session] is stopped at a word heard wrong. */
    var held: (() -> Boolean)? = null
    /** Not in strict recitation: the reader, stopped at a red word, who reads on right is let go on
     *  ([onGoOn]: the word they are at, and the words gone past that were read). */
    var lenient = false
    var onGoOn: ((Int, Set<Int>) -> Unit)? = null
    /** The reader began at this word, not at the one waited for ([Session.begin]). */
    var onBegin: ((Int) -> Unit)? = null

    val log = mutableListOf<String>()
    private inline fun note(line: () -> String) { if (debug) log.add(line()) }

    /** Heard and not yet given as a word. */
    private var buf = ArrayList<Char>()
    private var heard = listOf<String>()
    private var lastSound = Double.NEGATIVE_INFINITY
    /** The last letter the model wrote, heard or not. */
    private var lastWritten: Char? = null

    /** What was heard and not yet judged is let go (the reader was taken elsewhere). */
    fun reset() { buf = ArrayList(); lastWritten = null }

    /** Word [k]'s sounds, to follow [ref]: a first sound that is the last one before it may be said
     *  as one with it («مِنْ نُورِ»), so it may go unheard. */
    private fun soundsOf(k: Int, ref: List<Sound>): List<Sound> {
        val s = sounds[k]
        // (The last one said: a tanwin's «ن» goes into a «م» after it, «معلوماً مقسوماً».)
        val first = s.firstOrNull(); val last = ref.lastOrNull { !it.may }
        return if (first != null && last != null && first.c == last.c) listOf(first.copy(may = true)) + s.drop(1) else s
    }

    /** How many sounds of a word must be heard. */
    private fun weight(j: Int) = sounds[j].count { !it.may }

    // region hearing

    /** Letters as the model wrote them, as they come. */
    fun hear(s: String, now: Double = clock()) {
        var any = false
        for (c in s) {
            // (A letter written twice running is one sound, doubled. With a vowel between, as
            // «الفضلَ والفضيلة» has, they are two.)
            val f = fold(c, quran)
            if (f != null && c != lastWritten) { buf.add(f); any = true }
            lastWritten = c
        }
        if (any) lastSound = now
        drain(flush = false)
    }

    /** Now and then: what is left after the reader fell silent. */
    fun tick(now: Double = clock()) { if (buf.isNotEmpty() && now - lastSound >= QUIET) drain(flush = true) }

    fun finish() = drain(flush = true)

    /** Word [p], near enough to be taken as read, was heard as another word that stands close by in the text,
     *  sound for sound («النقم» for «النعم»): that word, or null. (Only a sound said for one unlike it, after a
     *  first sound that is the same: one unheard, a near one or another «و» or «ف» before the word is the engine's slip.) */
    private fun otherWord(p: Int, j: Judged): String? {
        val own = sounds[p].filter { !it.may }
        val from = j.heardStart ?: return null
        val h = buf.subList(from, j.heardEnd)
        if (own.size < 3 || h.size < 3) return null
        // (The «ل» of the article goes unwritten now and then.)
        fun bare(w: List<Char>) = if (w.first() == 'ل' && w.size > 3) w.drop(1) else w
        val mine = bare(own.map { it.c }); val said = bare(h)
        if (mine.size != said.size || mine[0] != said[0] || mine.indices.none { differ(Sound(mine[it]), said[it]) >= 1 }) return null
        val q = (maxOf(0, p - MIXED)..minOf(words.size - 1, p + MIXED)).firstOrNull { q ->
            q != p && sounds[q].filter { !it.may }.map { it.c }.let { it.isNotEmpty() && bare(it) == said } } ?: return null
        return words[q].txt
    }

    /** How much of a word must differ for it to be another word. */
    private fun tooFar(err: Double, weight: Int): Boolean = when {
        weight <= 1 -> false
        weight <= 3 -> err >= 1.5
        weight == 4 -> err >= 2
        else -> err >= weight * (if (quran) 0.33 else 0.5)
    }

    private class Judged(val word: Int, val right: Boolean, val done: Boolean, val heardStart: Int?, val heardEnd: Int)

    /** The words from [p] on against what is heard: each word reached, whether it was heard right,
     *  whether enough follows it to say so, and where in what is heard it ends. */
    private fun line(p: Int, flush: Boolean, tie: Double = 0.0): List<Judged> {
        val ref = ArrayList<Sound>(); val own = ArrayList<Int>(); val list = ArrayList<Int>()
        // The words before the place too: the reader may be reading some of them again, from any
        // of them (after a stop, most do).
        for (b in maxOf(0, p - BEHIND) until p) if (!words[b].opt) for (x in soundsOf(b, ref)) { ref.add(x); own.add(b) }
        val nb = ref.size
        var k = p
        while (k < words.size && list.size < WINDOW) {
            if (!words[k].opt && sounds[k].isNotEmpty()) { list.add(k); for (x in soundsOf(k, ref)) { ref.add(x); own.add(k) } }
            k += 1
        }
        val n = ref.size; val m = buf.size
        if (n == 0 || m == 0) return emptyList()
        val d = Array(n + 1) { DoubleArray(m + 1) }
        val bk = Array(n + 1) { ByteArray(m + 1) }
        for (j in 1..m) { d[0][j] = EXTRA * j; bk[0][j] = 3 }
        for (i in 1..n) {
            val del = if (ref[i - 1].may) 0.0 else 1.0
            d[i][0] = if (i <= nb) 0.0 else d[i - 1][0] + del; bk[i][0] = 2
            for (j in 1..m) {
                val a = d[i - 1][j - 1] + differ(ref[i - 1], buf[j - 1]) - (if (i > nb) PULL else 0.0)
                val b = d[i - 1][j] + del
                val c = d[i][j - 1] + EXTRA
                if (a <= b + tie && a <= c + tie) { d[i][j] = a; bk[i][j] = 1 } else if (b <= c + tie) { d[i][j] = b; bk[i][j] = 2 } else { d[i][j] = c; bk[i][j] = 3 }
            }
        }
        // How far into the text the reader is: where the lining up of all that is heard is cheapest.
        var top = 0
        for (i in 1..n) if (d[i][m] < d[top][m]) top = i
        // (A last sound that may go unsaid, a tanwin's «ن», is the word's all the same.)
        while (top < n && ref[top].may && d[top + 1][m] <= d[top][m]) top += 1
        if (top <= nb) return emptyList()
        val other = HashMap<Int, Double>(); val err = HashMap<Int, Double>(); val end = HashMap<Int, Int>(); val start = HashMap<Int, Int>()
        val okAt = BooleanArray(n)
        fun add(to: HashMap<Int, Double>, w: Int, c: Double) { to[w] = (to[w] ?: 0.0) + c }
        var i = top; var j = m
        var pending = 0.0      // sounds heard that are none of the text's, since the last one that is
        class Gap(val cost: Double, val after: Int)
        val said = HashMap<Int, Int>(); val gaps = HashMap<Int, ArrayList<Gap>>()
        while (i > nb) {
            val w = own[i - 1]
            when (bk[i][j].toInt()) {
                1 -> {
                    val c = differ(ref[i - 1], buf[j - 1])
                    add(err, w, c); add(other, w, c)
                    okAt[i - 1] = c < 1
                    // (Sounds added inside a word are that word's; between two words, nobody's.)
                    if (pending > 0 && i < top && own[i] == w) {
                        if (quran) { add(err, w, pending); add(other, w, pending) } else gaps.getOrPut(w) { ArrayList() }.add(Gap(pending, said[w] ?: 0))
                    }
                    pending = 0.0
                    if (c < 1) said[w] = (said[w] ?: 0) + 1
                    if (w !in end) end[w] = j
                    start[w] = j - 1
                    i -= 1; j -= 1
                }
                2 -> { if (!ref[i - 1].may) add(err, w, 1.0); i -= 1 }
                else -> { pending += 1; j -= 1 }
            }
        }
        // (A word begun, then said again whole but for its first sound, «الـ… عليم»: only that sound is wanting.)
        for ((w, g) in gaps) for (x in g) add(err, w, if (x.cost <= 3 && x.after >= 3 && x.after >= weight(w) - 1) minOf(x.cost, 1.0) else x.cost)
        val out = ArrayList<Judged>()
        var carried = 0
        for (w in list) {
            val last = own.lastIndexOf(w)
            if (last < 0 || last >= top) break
            val hits = (last + 1 until top).count { okAt[it] }
            val e = end[w] ?: carried
            carried = e
            out.add(Judged(w, !(tooFar(err[w] ?: 0.0, weight(w)) && (!quran || (other[w] ?: 0.0) >= 1)), flush || hits >= AFTER, start[w], e))
        }
        return out
    }

    /** [heard] is, nearly sound for sound, a stretch of the text before word [p]. */
    private fun readAgain(heard: List<Char>, p: Int): Boolean {
        val ref = ArrayList<Sound>()
        for (k in maxOf(0, p - 40) until p) if (!words[k].opt) ref += soundsOf(k, ref)
        if (ref.size < heard.size) return false
        // (All of `heard`, against any stretch of `ref`.)
        val d = DoubleArray(ref.size + 1)
        for (h in heard) step(d, ref, h)
        return d.min() <= heard.size * 0.25
    }

    /** Words given right so far, and whether a beginning elsewhere was looked for. */
    private var given = 0
    /** How many sounds the place is looked for with next: more each time it isn't clear yet («سُبْحَانَكَ
     *  يَا…» begins a hundred lines of دعاء المجير), up to [BEGIN_LAST]. Null once settled. */
    private var beginWith: Int? = BEGIN_SOUNDS

    /** The one word after [p] whose text what was heard first begins, if it is clear which; true when it
     *  is somewhere after [p], and more must be heard to know where. */
    private fun elsewhere(p: Int, count: Int): Pair<Int?, Boolean> {
        val head = buf.take(count)
        if (head.size < 10) return null to false
        val costs = ArrayList<Pair<Double, Int>>()
        // (Every word of the text is tried: what was heard may as well be words before the place,
        // read again, and then the reader hasn't begun elsewhere.)
        for (q in words.indices) {
            if (words[q].opt || weight(q) < 1) continue
            val ref = ArrayList<Sound>()
            var k = q
            while (ref.size < head.size + 3 && k < words.size) { if (!words[k].opt) ref += soundsOf(k, ref); k += 1 }
            if (ref.size < head.size - 2) continue
            // (All of `head` against the beginning of `ref`.)
            val d = DoubleArray(ref.size + 1)
            for (i in 1..ref.size) d[i] = d[i - 1] + (if (ref[i - 1].may) 0 else 1)
            for (h in head) step(d, ref, h)
            costs.add((head.size - 2 until d.size).minOf { d[it] } to q)
        }
        val best = costs.minWithOrNull(compareBy<Pair<Double, Int>> { it.first }.thenByDescending { it.second }) ?: return null to false
        // (The words next to the best place begin nearly the same sounds: they are no other place.)
        val second = costs.filter { abs(it.second - best.second) > 2 }.minOfOrNull { it.first } ?: 99.0
        if (best.second <= p) return null to false
        // (A sound or two misheard, and no other place anywhere near it, is clear too.)
        val near = best.first <= head.size * 0.2
        if (best.first <= 1.5 && second - best.first >= 2 || near && second - best.first >= 4) return best.second to false
        return null to (near && head.size < BEGIN_LAST)
    }

    private fun dropFirst(n: Int) { buf = ArrayList(buf.subList(minOf(n, buf.size), buf.size)) }
    private fun text(from: Int, to: Int) = buf.subList(from, minOf(to, buf.size)).joinToString("")

    private fun drain(flush: Boolean) {
        var rounds = 0
        while (buf.isNotEmpty() && rounds < 60) {
            rounds += 1
            if (buf.size > 140) dropFirst(40)
            val at = (expected?.invoke() ?: 0).coerceIn(0, words.size)
            var p = at
            while (p < words.size && (words[p].opt || sounds[p].isEmpty())) p += 1
            if (p >= words.size) { buf = ArrayList(); return }
            val stopped = held?.invoke() == true
            // Nothing read yet: the reader may have begun somewhere further on. (Looked for as soon
            // as enough is heard to know where, the waited word's own place among the candidates.)
            val n = beginWith
            if (!stopped && given == 0 && n != null && (buf.size >= n || flush)) {
                val (q, wait) = elsewhere(p, n)
                // (Not judged meanwhile: the word waited for is not what was read.)
                if (wait) { if (buf.size >= n) beginWith = n + 8; return }
                beginWith = null
                if (q != null) {
                    onBegin?.invoke(q)
                    if (expected?.invoke() == q) { note { "بدأ القارئ من «${words[q].txt}» ($q)" }; continue }
                }
            }
            val got = line(p, flush)
            var first = got.firstOrNull() ?: return
            if (first.word != p || !first.done) return
            // (After a word with no sound of its own, «يا», a sound heard may be that word's: laid out at the same cost, it is before this one, not in it.)
            if (!first.right && !stopped && p > 0 && !words[p - 1].opt && sounds[p - 1].isEmpty())
                line(p, flush, tie = 1e-9).firstOrNull()?.let { if (it.word == p && it.done && it.right) first = it }
            val said = if (first.right && !quran) otherWord(p, first) else null
            if (said != null) note { "«${words[p].txt}» ✗ سُمعت «$said»" }
            if (first.right && said == null) {
                note { "«${words[p].txt}» ← ${text(0, first.heardEnd)}" }
                dropFirst(first.heardEnd)
                given += 1
                giveUnsounded(at, p)
                give(words[p].n)
                if (expected?.invoke() == p) return
                continue
            }
            // What was heard in the word's place is words of the text read again: let go.
            val next = got.drop(1).firstOrNull { it.right && it.heardStart != null && weight(it.word) >= 2 }
            val cut = next?.heardStart ?: if (flush) buf.size else 0
            if (cut >= 4 && readAgain(buf.subList(0, cut), p)) {
                note { "أُعيدت قراءته: ${text(0, cut)}" }
                dropFirst(cut)
                continue
            }
            // (Marked wrong, the first word would hold the reader there: not before their place was looked for.)
            if (!stopped && given == 0 && beginWith != null && !flush) return
            if (!stopped) {
                note { "«${words[p].txt}» ✗ سُمع ${text(0, 12)}" }
                giveUnsounded(at, p)
                give(WRONG)
                if (held?.invoke() != true) { dropFirst(maxOf(1, first.heardEnd)); continue }
                if (!lenient) { buf = ArrayList(); return }
                continue
            }
            if (!lenient) {
                if (saidLater(p, at, flush)) continue
                if (buf.size > 60) dropFirst(20)
                return
            }
            if (!goOn(p, got)) return
        }
    }

    /** Stopped at a word, the reader read on a little before seeing it, then says the word: it is
     *  looked for after what was heard since. (Before a quiet, it must be the last thing said;
     *  otherwise what follows it must be heard right too.) */
    private fun saidLater(p: Int, at: Int, flush: Boolean): Boolean {
        val whole = buf
        for (o in 1 until maxOf(1, whole.size)) {
            buf = ArrayList(whole.subList(o, whole.size))
            val f = line(p, flush).firstOrNull() ?: continue
            if (f.word != p || !f.done || !f.right || f.heardStart == null || (flush && f.heardEnd < buf.size - 1)) continue
            note { "«${words[p].txt}» ← ${text(0, f.heardEnd)} (بعد $o)" }
            dropFirst(f.heardEnd)
            given += 1
            giveUnsounded(at, p)
            give(words[p].n)
            return true
        }
        buf = whole
        return false
    }

    /** Stopped at [p], the reader reads on: once two words after it are heard right, with few gone
     *  past unread, [Session] goes on to where they are. Whether it did. */
    private fun goOn(p: Int, got: List<Judged>): Boolean {
        val rest = got.drop(1).takeWhile { it.done }
        val lastRight = rest.lastOrNull { it.right } ?: return false
        val upTo = rest.takeWhile { it.word <= lastRight.word }
        val read = upTo.filter { it.right }.map { it.word }.toSet()
        // (Two short words, «وأكرم مَن», are found by chance in any line the reader passed on to.)
        if (read.count { weight(it) >= 2 } < 2 || read.sumOf { weight(it) } < GO_ON_SOUNDS || upTo.size - read.size + 1 > FILL) return false
        // (A word with no sound the model writes, «يا», is taken as read: it must not stay red beside the word that was wrong.)
        onGoOn?.invoke(lastRight.word + 1, read + (p until lastRight.word).filter { !words[it].opt && sounds[it].isEmpty() })
        val e = expected?.invoke() ?: return false
        if (e <= p) return false
        note { "مضى القارئ إلى $e" }
        dropFirst(lastRight.heardEnd)
        return true
    }

    /** A word with no sound the model writes («يا»: its letters are all long vowels) can't be
     *  heard: it is taken as read when the word after it is judged, or [Session] would wait at it for ever. */
    private fun giveUnsounded(from: Int, to: Int) { for (k in from until to) if (!words[k].opt) give(words[k].n) }

    private fun give(w: String) {
        if (heard.isEmpty()) onTaskStart?.invoke()
        heard = heard + w
        note { "→ $w" }
        onWords?.invoke(heard, false)
        if (heard.size >= TASK_WORDS) heard = emptyList()
    }

    // endregion

    companion object {
        var debug = false
        fun clock() = System.nanoTime() / 1e9

        /** With nothing new for this long, what is left is judged without waiting for what follows it. */
        const val QUIET = 1.2
        const val TASK_WORDS = 150
        /** What stands for a word that is none of the text's. */
        const val WRONG = Session.UNHEARD
        /** Words left unread, the red one among them, that the reader may go on past. */
        const val FILL = 2
        /** The words after the reader's place that what is heard is laid against, and those before it that they may be reading again. */
        const val WINDOW = 14
        const val BEHIND = 16
        /** How far another word of the text is looked for: a reader mixes up what stands close together. */
        const val MIXED = 40
        /** A sound heard that is none of the text's (a word read again, a word added) costs this; a
         *  sound of the text unheard, or heard as another, costs one. */
        const val EXTRA = 0.35
        /** Each sound of the text that is heard draws the lining up on by this much: without it, what
         *  follows a word said wrong would sooner be taken for words added. */
        const val PULL = 0.3
        /** A word is judged once this many sounds after it are heard right. */
        const val AFTER = 3
        const val BEGIN_SOUNDS = 14
        const val BEGIN_LAST = 38
        /** How many sounds the words read right after a red one must have between them, to go on. */
        const val GO_ON_SOUNDS = 7

        private const val SUN = "تثدذرزسشصضطظلن"
        private const val WEAK = "اويىءأإآؤئٱ"
        /** A «ن» that ends a word is swallowed by these when they begin the next. */
        private const val SWALLOW = "يرملون"
        private fun letter(u: Char) = u.code in 0x0621..0x064A

        /** The letters of what the model writes, and of the text, that are told apart here. */
        fun fold(c: Char, quran: Boolean = false): Char? = when (c) {
            'و', 'ي' -> if (quran) c else null
            'ظ' -> 'ض'
            'ں' -> 'ن'
            'ة' -> 'ه'
            else -> c.takeIf { letter(it) && it !in WEAK }
        }

        /** Sounds two engines, or two readers, often give one for the other: half a difference. */
        private val near = listOf("سص", "تط", "ذز", "ضد", "ثس", "قك", "هح", "ذض", "زض", "ثت", "ذد", "عح", "غخ", "جش")
            .flatMap { listOf(it, it.reversed()) }.toSet()
        private fun differ(a: Sound, b: Char): Double = if (a.c == b || a.alt == b) 0.0 else if ("${a.c}$b" in near) 0.5 else 1.0

        /** One more heard sound [h] laid against [ref]: `d[i]` is the least difference between what was
         *  heard so far and the first `i` sounds of [ref] (a sound heard and not in the text costs one). */
        private fun step(d: DoubleArray, ref: List<Sound>, h: Char) {
            var prev = d[0]          // d[i - 1] before this sound
            d[0] = prev + 1
            for (i in 1..ref.size) {
                val was = d[i]
                d[i] = minOf(prev + differ(ref[i - 1], h), was + 1, d[i - 1] + (if (ref[i - 1].may) 0 else 1))
                prev = was
            }
        }

        /** [stop]: the word ends its line (in the Qur'an, an ayah: a «ةٍ» is read «ه» there). */
        fun sounds(txt: String, next: String?, quran: Boolean = false, stop: Boolean = false): List<Sound> {
            val letters = ArrayList<Pair<Char, Boolean>>()      // the letter, and whether a tanwin is on it
            var vowel = HashMap<Int, Int>()                     // the short vowel on a letter
            val marked = HashSet<Int>(); val doubled = HashSet<Int>()
            for (u in txt) {
                val v = u.code
                if (v in 0x064B..0x0652 && letters.isNotEmpty()) marked.add(letters.size - 1)
                if (v == 0x0651 && letters.isNotEmpty()) doubled.add(letters.size - 1)
                if (v in 0x064B..0x064D) { if (letters.isNotEmpty()) letters[letters.size - 1] = letters.last().first to true; continue }
                if (v in 0x064E..0x0650 && letters.isNotEmpty()) vowel[letters.size - 1] = v
                if (letter(u) || v == 0x0671) letters.add(u to false)
            }
            // The article before a sun letter: its «ل» is not said.
            val k = if (letters.size > 3 && letters[0].first in "وفبكل" && letters[1].first in "اٱ") 1 else 0
            // (The Qur'an's text marks it, as it does every letter said into the next: below.)
            if (!quran && letters.size > k + 2 && letters[k].first in "اٱ" && letters[k + 1].first == 'ل' && letters[k + 2].first in SUN && letters[k + 2].first != 'ل') {
                letters.removeAt(k + 1)
                vowel = HashMap(vowel.filterKeys { it != k + 1 }.mapKeys { if (it.key > k + 1) it.key - 1 else it.key })
            }
            val out = ArrayList<Sound>()
            for ((i, l) in letters.withIndex()) {
                val (c, tan) = l
                val f = fold(c)
                if (c == 'ة') {
                    // «ة»: «ت» read on, «ه» or nothing at a stop.
                    val atStop = quran && stop
                    out.add(Sound('ت', if (tan && !atStop) null else 'ه', (!tan || atStop) && i == letters.size - 1))
                } else if (quran && (c == 'و' || c == 'ي')) {
                    // Said: with a vowel of its own, or doubled. After a fatha («يَوْم») it may be written.
                    if (vowel[i] != null || i in doubled) out.add(Sound(c))
                    else if (i > 0 && vowel[i - 1] == 0x064E && !(i + 1 < letters.size && letters[i + 1].first in "اى")) out.add(Sound(c, may = true))
                } else if (f != null) {
                    // A bare letter before a doubled one is said into it («عَاهَدتُّم», «الرَّحْمَٰن»).
                    if (quran && i !in marked && i + 1 < letters.size && i + 1 in doubled && letters[i + 1].first != c) { out.add(Sound(f, may = true)); continue }
                    // (Twice is one sound, doubled, unless a long vowel is between, «الظُّنُون»: the model
                    // writes that vowel, and not the «ي» of «اللَّيْل».)
                    val last = out.lastOrNull()
                    if (last != null && last.c == f && !last.may && i > 0) {
                        val b = letters[i - 1].first
                        // (What is between them is written: a long vowel, a hamza, a «و» or «ي» said.)
                        val said = b in "اىءأإؤئآ" || (b == 'و' || b == 'ي') && (vowel[i - 1] != null || i > 1 && vowel[i - 2] == (if (b == 'و') 0x064F else 0x0650))
                        if (!said) continue
                    }
                    out.add(Sound(f))
                }
                if (tan) out.add(Sound('ن', may = true))
            }
            val li = letters.size - 1
            if (quran && out.isNotEmpty() && li >= 0 && next != null) {
                val l = out.last()
                // The same between two words («مِن رَّبِّهِمْ»).
                if (!l.may && li !in marked && fold(letters[li].first) != null && next.take(4).any { it.code == 0x0651 }) out[out.size - 1] = out.last().copy(may = true)
                // A «ن» before «ب» is said «م».
                if (l.c == 'ن' && next.firstOrNull { letter(it) } == 'ب') out[out.size - 1] = out.last().copy(alt = 'م')
            }
            // A last «ن» before a letter that swallows it.
            val l = out.lastOrNull(); val n = next?.firstOrNull { letter(it) }
            if (l != null && l.c == 'ن' && !l.may && n != null && n in SWALLOW) out[out.size - 1] = l.copy(may = true)
            return out
        }
    }
}
