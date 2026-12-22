package com.ahmad.tasmee3.core

import kotlin.math.min

/**
 * Turns what Tilawa (an on-device Qur'an recogniser, tilawa.dev) says about the reader into heard words
 * for [Session], as if a recogniser that never mishears had heard them.
 *
 * Tilawa doesn't give words: it says where the reader is (surah, ayah, word of the Uthmani text, from 1)
 * and which words look wrong. A word is taken as read when the reader goes on to the next one; the text
 * of the words there is what [Session] hears. A word Tilawa says was read wrong is heard as a word that is
 * nowhere in the Qur'an, so [Session] stops at it in red, as it does for any wrong word; a passage left
 * out is a jump, which [Session] stops at too.
 *
 * The rules are those of ios/Tasmee3/TilawaFeed.swift for the Qur'an: change both. (Its rules for a du'a are
 * not here: on Android a du'a is heard by the sounds engine, [PhonemeFeed].) Times are in seconds, Tilawa's in ms.
 */
class TilawaFeed(
    words: List<Word>,
    /** For each line of the text, its surah and ayah (ayah 0 for a basmala). */
    refs: List<Pair<Int, Int>>,
    /** The word of [words] the reader starts at. */
    from: Int = 0,
    /** The reader is stopped at that word (read wrong, or words left out before it). */
    private val stopped: Boolean = false,
) {
    data class Ref(val surah: Int, val ayah: Int, val word: Int)

    /** What the reader is heard to say so far in this task; and that a new task begins. */
    var onWords: ((List<String>, Boolean) -> Unit)? = null
    var onTaskStart: (() -> Unit)? = null
    /** The word of the text [Session] waits for (its `pos`). */
    var expected: (() -> Int)? = null
    /** Takes [Session] back to a word ([Session.back]). */
    var onBack: ((Int) -> Unit)? = null
    /** The reader began at this word, not at the top of the text (see [beginAnywhere]). */
    var onBegin: ((Int) -> Unit)? = null
    val log = mutableListOf<String>()

    /** The words of the text, grouped as the Uthmani script writes them (one group for «يَـٰٓأَيُّهَا»,
     *  which is «يا أيها»), in order; and where each Uthmani word is. */
    private val groups = ArrayList<List<String>>()
    private val refOf = ArrayList<Ref>()
    private val index = HashMap<Ref, Int>()
    /** For each word of [Session]'s text, the group it is in. */
    private val groupAt: IntArray
    /** The basmala said before each surah's first ayah. */
    private val basmala = HashMap<Int, List<String>>()

    private var list = listOf<String>()
    private var cur = -1
    private var curAt = 0.0
    private var curSaid = false
    private var curSince = 0.0
    private var lastSaid: Int? = null

    /** Tilawa's doubts about words, by its id for each (one id may change its kind). */
    private class Doubt(val at: Int, val state: String, val kind: String, val since: Double)
    private val doubts = HashMap<String, Doubt>()
    /** Doubts about a reading the reader has since gone back over: the word is heard again
     *  (Tilawa gives a new id if it is wrong again). */
    private val spent = HashSet<String>()

    /** The reader went on past words Tilawa didn't follow them through: `prev` is the word they were on
     *  (not yet taken), `from..to` the words gone past. Taken as read unless Tilawa doubts them;
     *  meanwhile what comes after waits. */
    private data class Gap(val prev: Int?, val from: Int, val to: Int, val since: Double, val back: Boolean = false, val credit: Int = 0)
    private var gap: Gap? = null
    private var queue = listOf<Int>()
    /** The word an added word was said before: the reader stops there until reading it again. */
    private var addedStop: Int? = null
    /** The word the reader was stopped at as read wrong, until it is read again; where Tilawa's span
     *  began then; and how often they came back in just after it since. */
    private var red: Int? = null
    private var redSpan: Int? = null
    private var redTries = 0
    /** Where the run Tilawa last matched the voice to began. */
    private var run: Int? = null
    /** When each word was taken as read right (while [Session] waited for it). */
    private val passed = HashMap<Int, Double>()
    /** The time of the event being handled. */
    private var clock = 0.0
    /** Words of the basmala already heard (Tilawa hears it as al-Fatiha's first ayah). */
    private var basmalaSaid = 0
    /** Nothing was heard yet in this run (Tilawa takes a while to find the reader). */
    private var fresh = true
    /** The reader starts at the top of the text, with nothing read of it yet. */
    private val top = from == 0 && !stopped

    init {
        val lineGroups = sortedMapOf<Int, MutableList<MutableList<String>>>()
        val groupOfWord = HashMap<Int, Pair<Int, Int>>()
        for ((wi, w) in words.withIndex()) {
            if (w.opt) continue
            val g = lineGroups.getOrPut(w.seg) { mutableListOf() }
            if (w.glue && g.isNotEmpty()) g.last().add(w.txt) else g.add(mutableListOf(w.txt))
            groupOfWord[wi] = w.seg to g.size - 1
        }
        val s0 = groupOfWord[from] ?: (from until words.size).firstNotNullOfOrNull { groupOfWord[it] }
        val groupNo = HashMap<Pair<Int, Int>, Int>()
        var start: Int? = null
        for ((seg, gs) in lineGroups) {
            if (seg >= refs.size) continue
            val (surah, ayah) = refs[seg]
            for ((k, g) in gs.withIndex()) {
                if (ayah == 0) { basmala[surah] = basmala[surah].orEmpty() + g; continue }
                if (start == null && s0 != null && (s0.first < seg || s0.first == seg && s0.second <= k)) start = groups.size
                val ref = Ref(surah, ayah, k + 1)
                index[ref] = groups.size
                groupNo[seg to k] = groups.size
                groups.add(g); refOf.add(ref)
            }
        }
        // A word with no group of its own (a basmala): the next group.
        var next = groups.size
        groupAt = IntArray(words.size + 1) { next }
        for (wi in words.indices.reversed()) {
            groupOfWord[wi]?.let { groupNo[it] }?.let { next = it }
            groupAt[wi] = next
        }
        // Where the reader starts, as if they had just finished the word before it.
        cur = (start ?: 0) - 1; curSaid = true
    }

    /** Something of this run was heard. */
    val begun get() = !fresh

    /** Where the word is in the text: Tilawa's word number past the end of an ayah (an ayah it
     *  splits into more words than the mushaf) is its last word. */
    private fun at(r: Ref): Int? = (r.word downTo minOf(1, r.word)).firstNotNullOfOrNull { index[r.copy(word = it)] }

    /** The first word of the text in group [g]. */
    private fun wordOf(g: Int): Int? = groupAt.indexOf(g).takeIf { it >= 0 }

    /** [start]: where Tilawa's span begins (the first word it matched the voice to in this run). */
    fun position(r: Ref, start: Ref?, locked: Boolean, timeMs: Double, now: Double = PhonemeFeed.clock()) {
        clock = now
        if (locked) moved(r, start, timeMs, now) else basmalaHint(r)
        settle(now)
    }

    private fun moved(r: Ref, start: Ref?, timeMs: Double, now: Double) {
        val i = at(r) ?: return
        // Where the run Tilawa matched the voice to began.
        val sp = start?.let { at(it) }?.let { min(it, i) }
        // The reader says the word they were stopped at again, without having left it: Tilawa begins
        // a new run at it. Heard again once they go on, or stay.
        if (i == cur && i == red && curSaid && sp == i && redSpan != i) {
            redSpan = i
            reread(i)
            curSaid = false; curAt = timeMs; curSince = now
        }
        beginAnywhere(i, sp, timeMs)
        if (i != cur) go(i, r, sp, timeMs, now)
        if (sp != null) run = sp
    }

    private fun go(i: Int, r: Ref, sp: Int?, timeMs: Double, now: Double) {
        val c = cur
        if (addedStop != null && i < c && i <= addedStop!!) addedStop = null
        val g = gap
        if (i == c + 1) {
            // (Stopped at the word and went on: read again only if Tilawa's run takes it in.)
            if (curSaid && c == red && sp != null && sp <= c && sp != redSpan) { reread(c); curSaid = false }
            if (!curSaid) say(c)
        } else if (i > c + 1) {
            // Gone on past words: settled once Tilawa has had time to doubt them.
            if (g != null) {
                if (!curSaid) say(c)   // the word read inside the gap (waits with it)
                gap = gap?.let { it.copy(to = maxOf(it.to, i - 1)) }
            } else {
                // (The first words of a run were read while Tilawa was finding the reader. Not when they
                // are stopped at a word: that one they must be heard to read.)
                val found = if (fresh && !stopped) (timeMs / 1000 * START_PACE).toInt() else 0
                gap = Gap(if (curSaid || c < 0) null else c, c + 1, i - 1, now, credit = found)
            }
            log.add("قفز من ${if (c >= 0) "${refOf[c].ayah}:${refOf[c].word}" else "البداية"} إلى ${r.ayah}:${r.word}")
        } else if (g != null && !g.back && i >= g.from && i <= g.to + 1) {
            // Back into words it had jumped past: the jump was Tilawa's passing guess (to like words
            // further on). What it heard there stood for words of the gap, which may be more than a
            // few by that many.
            val far = queue.count { it >= i } + (if (curSaid) 0 else 1)
            queue = queue.filter { it < i }
            gap = g.copy(to = i - 1, credit = g.credit + far)
            doubts.entries.removeAll { it.value.at >= i }
            log.add("عودة من قفزة إلى ${r.ayah}:${r.word}")
        } else {
            wentBack(i, c, sp, timeMs, now)
        }
        cur = i; curAt = timeMs; curSaid = false; curSince = now; fresh = false
    }

    /** Went back to read again: the word they were on was read; and Tilawa may come back in at the second
     *  word of the ayah or later («ما ودعك» heard from «ودعك»), so the words before it in that ayah are
     *  taken as read too, unless doubted. */
    private fun wentBack(i: Int, c: Int, sp: Int?, timeMs: Double, now: Double) {
        if (!curSaid && timeMs - curAt >= DWELL) say(c)
        // Tilawa's span says where the reading again began, which may be a few words before the word
        // it reports (after a stop the reader goes back and reads on, and the word they stopped at
        // may never be reported).
        val r0 = refOf[i]
        val first = index[r0.copy(word = 1)] ?: i
        var from = min(sp ?: i, maxOf(first, i - GAP_FILL))
        // (Stopped at this word and saying it alone: nothing before it was read again, and it is taken
        // once they stay on it, without waiting for a word after it, which at the end of an ayah may
        // not come.)
        if (red == i && sp == i) from = i
        // Doubts about the words read again are for the earlier reading of them: back before the word,
        // or back to it after staying past it a while (not Tilawa wavering between two words).
        val deliberate = timeMs - curAt >= 1000
        // Stopped at a word: back to it or before it is reading it again, and Tilawa's doubts from there
        // on are for the earlier reading (it never takes back one it was sure of). Back in just after
        // it: the word itself wasn't heard, so it stays, the first time (said wrong again, Tilawa
        // matches nothing to it).
        val x = red
        val again = x != null && from <= x
        if (x != null && from <= x && x < i && (sp ?: i) > x) {
            redTries += 1
            if (redTries < 2) from = x + 1
        }
        if (again && x != null && from <= x) reread(from)
        for ((id, d) in doubts.toList()) if (d.at > i || (d.at == i && c > i && deliberate)) spend(id, d)
        // (A back-gap still waiting was Tilawa's passing guess: this one replaces it.)
        if (gap?.back == true) { queue = queue.filter { it < i }; gap = null }
        if (from < i && gap == null) {
            if (lastSaid != i - 1) gap = Gap(null, from, i - 1, now, back = true, credit = i - from)
            log.add("رجوع إلى ${r0.ayah}:${r0.word}")
        }
    }

    private fun spend(id: String, d: Doubt) {
        doubts.remove(id); spent.add(id)
        log.add("قراءة جديدة لـ ${refOf[d.at].ayah}:${refOf[d.at].word}")
    }

    /** Nothing read yet: the reader begins at any ayah, and Tilawa finds them there. [Session] is taken to
     *  the start of that ayah (to where Tilawa's run began, if that is well into the ayah); the words
     *  before stay hidden and aren't counted. Not when they may have read from the top while Tilawa was
     *  finding them, and never once a word was read: going on past words then is leaving them out. */
    private fun beginAnywhere(i: Int, sp: Int?, timeMs: Double) {
        if (!top || !fresh || cur != -1 || expected?.invoke() != basmalaSaid) return
        val s = sp ?: i
        val first = index[refOf[s].copy(word = 1)] ?: s
        val to = if (s - first <= GAP_FILL) first else s
        if (to <= (timeMs / 1000 * START_PACE).toInt() + GAP_FILL) return
        val w = wordOf(to) ?: return
        onBegin?.invoke(w)
        if (expected?.invoke() != w) return
        log.add("بدء القراءة من ${refOf[to].ayah}:${refOf[to].word}")
        cur = to - 1; curSaid = true
        onTaskStart?.invoke()
    }

    /** The reader reads again from word [i], having been stopped at a word from there on: what Tilawa
     *  doubted there was the earlier reading. */
    private fun reread(i: Int) {
        for ((id, d) in doubts.toList()) if (d.at >= i) spend(id, d)
        if ((addedStop ?: -1) >= i) addedStop = null
    }

    /** The basmala, heard word by word before the surah's first ayah (not once that is reached). */
    private fun basmalaHint(r: Ref) {
        if (!fresh || r.surah != 1 || r.ayah != 1 || cur + 1 >= refOf.size) return
        val n = refOf[cur + 1]
        // (Only while [Session] waits for the basmala's next word.)
        val b = basmala[n.surah] ?: return
        if (n.ayah != 1 || n.word != 1 || expected?.invoke() != basmalaSaid) return
        val k = min(r.word, b.size)
        if (k > basmalaSaid) { log.add("البسملة: $k"); push(b.subList(basmalaSaid, k)); basmalaSaid = k }
    }

    /** Takes [Session] back to word [i], passed a moment ago, and stops it there. */
    private fun stopBack(i: Int, why: String): Boolean {
        val e = expected?.invoke() ?: return false
        val w = wordOf(i) ?: return false
        if (e <= 0 || e > groupAt.size || w >= e || e - w > 12) return false
        onBack?.invoke(w)
        if (expected?.invoke() != w) return false
        log.add("$why: ${groups[i].joinToString(" ")}")
        // (Words that waited to be said came after it.)
        queue = queue.filter { it < i }
        if ((gap?.from ?: -1) >= i) gap = null
        addedStop = i; red = i; redSpan = run; redTries = 0
        push(listOf(WRONG))
        return true
    }

    /** Word [w] of the text, passed a moment ago, was read as another word (the second opinion heard it so:
     *  [PhonemeSecond]). Returns whether the reader was taken back to it. */
    fun wrong(w: Int, by: String): Boolean {
        if (w !in groupAt.indices) return false
        val i = groupAt[w]
        if (!stopBack(i, by)) return false
        for ((id, d) in doubts.toList()) if (d.at >= i) { doubts.remove(id); spent.add(id) }
        return true
    }

    /** [state]: suspected, confirmed, resolved, uncertain. [said], [observed]: the sounds Tilawa looked for at
     *  the word and the ones it heard. */
    fun checker(id: String, r: Ref, state: String, kind: String, said: String?, observed: String?, now: Double = PhonemeFeed.clock()) {
        clock = now
        check(id, r, state, kind, said, observed, now)
        settle(now)
    }

    private fun check(id: String, r: Ref, state: String, kind: String, said: String?, observed: String?, now: Double) {
        val i = at(r) ?: return
        if (id in spent) return
        // The same word, read on into the next one or stopped on: no slip.
        if (kind == "wrong_word" && said != null && observed != null && sameSaid(said, observed)) { doubts.remove(id); return }
        val old = doubts[id]
        // (Before Tilawa has found the reader it doubts the surah's first word, hearing the basmala or
        // the isti'adha against it.)
        if (fresh && old == null) { spent.add(id); return }
        doubts[id] = Doubt(i, state, kind, old?.since ?: now)
        if (old?.state != state || old.kind != kind) log.add("شك عند ${r.ayah}:${r.word}: $kind $state")
        // Tilawa is sure that a word was said wrong («يشاء» for «يريد») or left out only two to four
        // seconds later, when the reader is words past it. Back to the word, and stop there until it is
        // read again. (It is rarely sure of one read right: twice in 53 whole recitations.)
        if ((kind == "wrong_word" && (state == "confirmed" || state == "uncertain") || kind == "omitted_word" && state == "confirmed") &&
            old?.state != state && stopBack(i, "خطأ مؤكد بعد المضي")) { doubts.remove(id); spent.add(id) }
    }

    /** Called every fraction of a second: the word the reader stopped on, before a pause. */
    fun tick(now: Double = PhonemeFeed.clock()) {
        clock = now
        settle(now)
        if (gap == null && cur >= 0 && !curSaid && now - curSince >= IDLE) say(cur)
    }

    /** The end of the recital: the word the reader was on. */
    fun finish() {
        settle(Double.POSITIVE_INFINITY)
        if (cur >= 0 && !curSaid) say(cur)
    }

    /** («uncertain» too. Asked to decide at the next word, Tilawa ends most real slips so, «الأمر» for
     *  «المصير», and few words read right: three in 34 minutes.) */
    private fun open(d: Doubt) = d.state == "suspected" || d.state == "confirmed" || d.state == "uncertain" && d.kind == "wrong_word"
    private fun slip(d: Doubt) = d.kind == "wrong_word" || d.kind == "omitted_word"

    private fun settle(now: Double) {
        // Tilawa doubts a word a moment after the reader went on from it (and is sure two or three
        // seconds later). Back to it now, while they are a word or two past.
        doubts.values.filter { it.state == "suspected" && slip(it) && now - it.since >= LATE_WAIT && it.at in passed }.minByOrNull { it.at }?.let {
            passed.remove(it.at)
            stopBack(it.at, "خطأ بعد المضي")
        }
        val g = gap ?: return
        val lo = g.prev ?: g.from
        // Doubts about these words; and a passage left out that Tilawa raised as the reader jumped,
        // wherever it puts it (in like verses it may put it at the like one before).
        val near = doubts.values.filter { it.kind != "added_word" && (it.at in lo..g.to + 1 || it.kind == "skipped_passage" && it.since - g.since > -1) }
        val waited = now - g.since
        val left: Boolean
        if (near.any { open(it) && (it.state == "confirmed" || it.kind == "skipped_passage") }) {
            if (waited < GAP_WAIT) return
            left = true
        } else if (near.any { it.state == "suspected" }) {
            if (waited < DOUBT_WAIT) return
            left = true
        } else {
            if (waited < GAP_WAIT) return
            left = false
        }
        gap = null
        val all = queue; queue = emptyList()
        // Words that waited from before the jump come first, in their order.
        for (k in all.filter { it < lo }.sorted()) say(k)
        val wait = all.filter { it >= lo }
        // The word the reader was on before the jump was read, unless Tilawa doubts it.
        if (g.prev != null && !(left && near.any { it.at == g.prev && open(it) })) say(g.prev)
        // The words gone past only when few and none doubted. A gap that grew with a second jump holds
        // words read between the two (waiting): each stretch of words not read is judged apart, and all
        // are said in order.
        if (left) log.add("تُرك ما بعد الكلمة ${g.from}")
        val said = HashSet<Int>()
        var i = g.from
        while (i <= g.to) {
            if (i in wait) { say(i); said.add(i); i += 1; continue }
            var j = i
            while (j + 1 <= g.to && j + 1 !in wait) j += 1
            if (!left && j - i + 1 <= GAP_FILL + g.credit) for (k in i..j) say(k)
            i = j + 1
        }
        for (k in wait) if (k !in said) say(k)
    }

    private fun say(i: Int) {
        if (i == cur) curSaid = true
        if (gap != null) { if (i !in queue) queue = queue + i; return }
        emit(i, doubts.values.any { it.at == i && open(it) && slip(it) })
    }

    private fun emit(i: Int, wrong: Boolean) {
        val r = refOf[i]
        // The reader started the surah: the basmala was said before its first ayah.
        if (r.ayah == 1 && r.word == 1 && lastSaid != i) basmala[r.surah]?.let { push(it.drop(basmalaSaid)); basmalaSaid = 0 }
        lastSaid = i; fresh = false
        if (addedStop != null && i >= addedStop!!) { push(listOf(WRONG)); return }
        val e = expected?.invoke()
        if (wrong) {
            log.add("سُمعت خطأً: ${groups[i].joinToString(" ")}")
            red = i; redSpan = run; redTries = 0
            push(listOf(WRONG))
        } else {
            if (e != null && e in groupAt.indices && groupAt[e] == i) passed[i] = clock
            if (red == i) red = null
            // A word before the one [Session] waits for, read again, and written the same as it («على الله»
            // said again while held at «وكان الله»): [Session] goes by the letters and would take it for its
            // word. It is not that word: nothing for [Session].
            if (e != null && e in groupAt.indices && i < groupAt[e] && groupAt[e] < groups.size &&
                groups[i].map(AR::norm) == groups[groupAt[e]].map(AR::norm)) return
            push(groups[i])
        }
    }

    private fun push(words: List<String>) {
        if (list.size + words.size > TASK_LENGTH) {
            onWords?.invoke(list, true)
            list = emptyList()
            onTaskStart?.invoke()
        }
        list = list + words
        onWords?.invoke(list, false)
    }

    companion object {
        /** A doubt that lasts this long about a word just passed is taken: Tilawa raises it a moment after
         *  the reader goes on, and drops the ones raised by mistake at once. */
        const val LATE_WAIT = 0.4
        /** Words a second the reader may have read before Tilawa found them, at the start. */
        const val START_PACE = 3.0
        const val WRONG = Session.UNHEARD
        const val TASK_LENGTH = 30
        /** A word the reader stayed on this long (audio ms) before going back was read. */
        const val DWELL = 350.0
        /** The last word before a pause is taken as read once the reader has stayed on it this long. */
        const val IDLE = 1.2
        /** How long to wait for a doubt about words gone past, and for it to be settled. */
        const val GAP_WAIT = 1.5
        const val DOUBT_WAIT = 10.0
        /** At most so many words Tilawa didn't follow are taken as read (more is a passage left out). */
        const val GAP_FILL = 3

        /** Tilawa's sounds for a word without their vowels (its letters, a doubled one once). */
        private fun letters(p: String): String {
            val out = StringBuilder()
            for (ch in p) {
                if (ch in "aiuAIU") continue
                val c = if (ch == 'ں') 'ن' else ch
                if (out.lastOrNull() != c) out.append(c)
            }
            return out.toString()
        }

        /** The sounds heard are the word's own, as it is read on into the next word or stopped on:
         *  «خَاشِعَةٌ» is «خاشعه» stopped on and «خاشعتن» read on; Tilawa doubts one for the other. */
        fun sameSaid(expected: String, observed: String): Boolean {
            fun open(s: String) = if (s.endsWith("ه")) s.dropLast(1) + "ت" else s
            val a = open(letters(expected)); val b = open(letters(observed))
            return a == b || b == a + "ن" || a == b + "ن"
        }
    }
}
