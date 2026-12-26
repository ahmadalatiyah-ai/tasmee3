package com.ahmad.tasmee3.core

/**
 * SKIPPED: optional [ ] text the reader left out (grey).
 * MISSED: a word the app moved past without hearing it right (orange) — the recogniser
 * may have misheard it, or the reader may have said it wrong.
 */
enum class WState { HIDDEN, SHOWN, BAD, SKIPPED, MISSED }

data class Word(
    val id: Int,
    val seg: Int,
    val txt: String,
    val n: String,
    val opt: Boolean,
    val state: WState = WState.HIDDEN,
    /** A "[" is shown before this word / a "]" after it (optional text). */
    val open: Boolean = false,
    val close: Boolean = false,
    /** Shown by the reveal buttons rather than read, so it doesn't count toward accuracy. */
    val revealed: Boolean = false,
    /** Index of this word in the whole text, when only some segments are loaded. */
    val gid: Int = 0,
    /** Read in an earlier sitting (restored), so it doesn't count in this sitting's numbers. */
    val prior: Boolean = false,
    /** How the word is written on screen when that differs from [txt], which is what is
     *  matched against speech: the Qur'an is shown in the Uthmani script. */
    val shown: String = "",
    /** Written together with the word before it on screen (Uthmani «يَـٰٓأَيُّهَا» for «يَا أَيُّهَا»). */
    val glue: Boolean = false,
    /** Passed in red: heard as another word and never read right, the reader having read on (a
     *  du'a, not in strict recitation). Shown, in red; the error it is stays counted. */
    val wrong: Boolean = false,
    /** The same in Tanzil's Uthmani text, for Amiri Quran, which doesn't draw every mark of
     *  the Complex's text. */
    val shownAlt: String = "",
) {
    val display: String get() = shown.ifEmpty { txt }
    fun display(amiri: Boolean): String = if (amiri && shownAlt.isNotEmpty()) shownAlt else display
}

/**
 * [marks], [heads] and [part] are for the Qur'an only (see Texts.quranFrom): the number of the
 * ayah each line is (0 for a basmala line), shown after it and never read; the name of the
 * surah that starts at a line, in a juz'; and which juz' this text is (0: not one).
 */
data class TextItem(
    val cat: String, val title: String, val lines: List<String>,
    val marks: List<Int>? = null, val heads: List<String>? = null, val part: Int = 0,
    /** The lines in the Uthmani script, one token for each word of [lines] ("+" for a word written
     *  together with the one before, a no-break space inside a token before a pause mark). */
    val shown: List<String>? = null,
    val shownAlt: List<String>? = null,
    /** Instructions and narrations around a du'a or ziyara (from Haqibat al-Mumin), shown in small
     *  type above the line they go before, and never read: one for each line, "" for none. */
    val notes: List<String>? = null,
    /** Hashes of earlier lines of a corrected text: a published list still holding one shows these lines. */
    val was: List<String>? = null,
    /** Under which header the text is listed in a grouped sub-section (sections.json): the
     *  Ma'sum it is of, or the city of the shrine. */
    val group: String? = null,
    /** The book a short du'a or a hirz is from, shown under it as a narration's is. */
    val src: String? = null,
)

/**
 * One memorisation session: hidden words, matching against what the recogniser heard.
 * The matching rules are those of ios/Tasmee3/Session.swift, line for line: change both,
 * and refresh the parity cases (ios/tools/parity) that check they still agree.
 */
class Session {
    var words: MutableList<Word> = mutableListOf()
        private set
    var pos = 0
        private set
    var errs = 0
        private set
    /** Replay pointer (re-reading earlier words). */
    var rp: Int? = null
        private set
    var message = START
        private set
    var finished = false
        private set
    /** Raw text the recogniser last returned. */
    var heardNow = ""
    val log = mutableListOf<String>()
    var autoSkip = false
    /** How many words in a row may be passed over as not heard (orange): in a du'a or ziyara a word
     *  or two the recogniser lost; a reader who left out more is held at the first, unless
     *  «تجاوز الكلمات غير المسموعة» is on. (The Qur'an has its own, stricter, rules.) */
    private val reach: Int get() = if (autoSkip) 40 else if (quran) FARTHEST else 2
    /** Never move past a word that wasn't heard right or revealed (only optional [ ] text). */
    var strict = false
    /** The heard words come from a recogniser that doesn't mishear (Tilawa, or the Arabic sounds
     *  engine): a word not heard was not read, so none is passed over as a recogniser's slip. */
    var exactInput = false
    /** Title of the loaded text, so progress is only ever saved under the text it belongs to. */
    var title = ""
        private set
    private var consumed = 0
    /**
     * Index (in the current recognition task's word list) where the word at `pos` was
     * marked wrong, and the error count before that, so a later revision can undo it.
     */
    private var badAt: Int? = null
    private var errsBeforeBad = 0
    /** Words that got an error that wasn't later undone as a recognition slip. */
    val errAt = mutableSetOf<Int>()
    private var errPos = -1
    /**
     * Index in the task's word list after the last word that moved `pos`: only words from
     * here on say where the reader is now. `freshPos` is the `pos` it belongs to.
     */
    /** The text is the Qur'an (see [sim]). */
    var quran = false
        private set
    private var fresh = 0
    private var freshPos = 0

    /** The recital starts over, or another text is loaded. */
    var onReset: (() -> Unit)? = null

    /** Told about every event kept in [log]. */
    var onLog: ((String) -> Unit)? = null

    /** A new recognition task starts its word list from zero. */
    /** The latest heard list (see [feed]). */
    private var lastList: List<String> = emptyList()

    fun taskStarted() {
        lastList = emptyList()
        consumed = 0
        badAt = null; recentAt = -1
        fresh = 0; freshPos = pos
    }

    val cursor: Int
        get() {
            // At a red word the mark stays on it (it jumped back and forth as words were read again).
            if (pos < words.size && words[pos].state == WState.BAD) return pos
            val r = rp
            return if (r != null && r + 1 < pos) r + 1 else pos
        }

    private fun set(i: Int, s: WState) {
        words[i] = words[i].copy(state = s)
    }

    /** [segs]: load only these segments (lines) of the text, for a range or a review. */
    fun load(item: TextItem, segs: Set<Int>? = null) {
        quran = item.shown != null
        words = wordsOf(item, segs).toMutableList()
        title = item.title
        resetProgress()
        log.clear()
        onLog?.invoke("=== بدء: ${item.title} (${words.size} كلمة)")
    }

    /** Words this recital has counted as got wrong (Progress.tally). */
    val counted = HashMap<Int, List<Int>>()

    fun resetProgress() {
        counted.clear()
        began = 0
        for (i in words.indices) words[i] = words[i].copy(state = WState.HIDDEN, revealed = false, prior = false, wrong = false)
        errAt.clear(); errPos = -1; heardAtErr.clear(); recentAt = -1
        pos = 0; errs = 0; rp = null; consumed = 0; finished = false; badAt = null
        fresh = 0; freshPos = 0
        message = START
        heardNow = ""
        onReset?.invoke()
    }

    // region buttons

    fun revealWord() {
        if (pos >= words.size) return
        words[pos] = words[pos].copy(state = WState.SHOWN, revealed = true)
        logEvent("كشف يدوي: ${words[pos].txt}")
        pos += 1
        freshPos = pos
        skipTrailingOptional()
        checkFinish()
    }

    fun revealSentence() {
        if (pos >= words.size) return
        val s = words[pos].seg
        while (pos < words.size && words[pos].seg == s) {
            words[pos] = words[pos].copy(state = WState.SHOWN, revealed = true)
            pos += 1
        }
        freshPos = pos
        skipTrailingOptional()
        checkFinish()
    }

    /** The reader listened and says these words were read right: the recogniser's slip, not theirs. */
    /**
     * What the recogniser hears for this reader's words: when they listen back and say a red
     * word was read right, what was heard for it is kept (saved by the app, see AppModel), and
     * the next time it is heard so for that word it is taken.
     */
    object HeardMemory {
        val map = mutableMapOf<String, MutableSet<String>>()
        var changed: (() -> Unit)? = null
        val count get() = map.values.sumOf { it.size }
        fun knows(word: String, heard: String) = map[word]?.contains(heard) == true
        fun learn(word: String, heard: String) {
            if ((map[word]?.size ?: 0) >= 4 || knows(word, heard) || count >= 2000) return
            map.getOrPut(word) { mutableSetOf() }.add(heard)
            changed?.invoke()
        }
        fun forget() { map.clear(); changed?.invoke() }
    }

    /** What was heard where each red word was first marked: learned if the reader says it was right. */
    private val heardAtErr = mutableMapOf<Int, String>()
    /** Where the reader was when a word heard was taken for one read just before (read again). */
    private var recentAt = -1
    private var recentK = -1
    private var recentR = -1

    /** A copy of where the recital got to, to be reviewed after the session goes on to something else. */
    fun snapshot(): Session = Session().also { c ->
        c.words = words.toMutableList(); c.pos = pos; c.errs = errs; c.finished = finished; c.title = title
        c.errAt.addAll(errAt); c.heardAtErr.putAll(heardAtErr)
    }

    fun forgive(ids: List<Int>) {
        for (i in ids) {
            if (i > pos || i >= words.size) continue
            if (errAt.remove(i)) {
                errs = maxOf(0, errs - 1)
                errsBeforeBad = maxOf(0, errsBeforeBad - 1)
            }
            words[i] = words[i].copy(state = WState.SHOWN, revealed = false, wrong = false)
            if (i == pos) {   // the word the reading is held up at: go on after it
                pos += 1
                badAt = null; rp = null
                message = "أكمل من حيث توقّفت"
            }
        }
        for (i in ids) {
            if (i >= words.size) continue
            val h = heardAtErr[i] ?: continue
            if (h.length < 2 || h == words[i].n) continue
            // Heard as the word before or after: the order was off, not the word.
            if ((i > 0 && words[i - 1].n == h) || (i + 1 < words.size && words[i + 1].n == h)) continue
            HeardMemory.learn(words[i].n, h)
            logEvent("تعلّم: «${words[i].txt}» تُسمع $h")
        }
        logEvent("قال القارئ إنها صحيحة: ${ids.joinToString(" ") { words[it].txt }}")
        skipTrailingOptional()
        checkFinish()
    }

    // endregion

    // region matching

    /** Two words alike; in the Qur'an also with the recogniser's usual letter mix-ups. */
    private fun sim(a: String, b: String) = AR.same(a, b) || (quran && AR.sameQuran(a, b))

    /** One heard word for two of the text, or two heard for one: all of both, near enough
     *  («تلاها» is not «إذا تلاها»). */
    private fun glued(h: String, e: String): Boolean = h.length >= e.length - 1 && sim(h, e)

    /**
     * The word at [i] heard with its harakat written out as letters, which the recogniser does
     * with short words: «صَلِّ» as «صلي», «كُنِ» as «كوني», «أُمَّ» as «أمه», «رَبِّ» as «ربي». Each added
     * letter must be the long vowel of the haraka on the letter before it (or «ه» after the last).
     */
    private fun vowelWritten(heard: String, i: Int): Boolean {
        val e = words[i].n; val h = heard
        if (h.length <= e.length || h.length - e.length > 2 || e.isEmpty()) return false
        val vowel = ArrayList<Char?>()
        for (u in words[i].txt) {
            when (u.code) {
                0x064E, 0x064B -> if (vowel.isNotEmpty()) vowel[vowel.size - 1] = 'ا'
                0x064F, 0x064C -> if (vowel.isNotEmpty()) vowel[vowel.size - 1] = 'و'
                0x0650, 0x064D -> if (vowel.isNotEmpty()) vowel[vowel.size - 1] = 'ي'
                else -> if (AR.norm(u.toString()).isNotEmpty()) vowel.add(null)
            }
        }
        if (vowel.size != e.length) return false
        fun match(hi: Int, ei: Int): Boolean {
            if (ei == e.length) return hi == h.length
            if (hi >= h.length || h[hi] != e[ei]) return false
            if (match(hi + 1, ei + 1)) return true
            val v = vowel[ei] ?: return false
            if (hi + 1 >= h.length) return false
            val x = h[hi + 1]; val last = hi + 1 == h.length - 1
            // (`norm` writes a last «ي» as «ا».)
            if (!(x == v || (last && v == 'ي' && x == 'ا') || (last && ei == e.length - 1 && x == 'ه'))) return false
            return match(hi + 2, ei + 1)
        }
        return match(0, 0)
    }

    private fun same(heard: String, i: Int): Boolean {
        if (i >= words.size) return false
        val e = words[i].n
        // Such a recogniser's words are the text's own, as written: only the word itself is it
        // («وبعزتك» is not «وبعظمتك», though they look alike).
        if (exactInput) return heard == e
        // A letter of a surah's opening letters, by its name: that name and nothing close to it
        // («الم» said as one word isn't «ألف»).
        if (AR.isLetterName(words[i].txt) && (words[i].glue || words[i].shown.isNotEmpty())) {
            // The recogniser sends «يا» and then revises it to «ياسين»: the two letters read one
            // after the other, written as one word. The earlier letter was already taken.
            val joined = i > 0 && words[i].glue && AR.isLetterName(words[i - 1].txt) && heard == words[i - 1].n + e
            return heard == e || AR.sameLetter(heard, e) || joined
        }
        if (sim(heard, e)) return true
        if (!quran && vowelWritten(heard, i)) return true
        if (HeardMemory.knows(e, heard)) return true
        // «ابن» is often heard as «أبناء» ("يا أبناء أمير", "وأبناء آكلة").
        if (dropWaw(e) in ibn && dropWaw(heard) in ibnHeard) return true
        // A long word cut short by the recogniser ("بالت" for "بالتمكين").
        return heard.length >= 4 && e.length >= 7 && e.startsWith(heard)
    }

    private fun dropWaw(w: String) = if (w.startsWith("و") && w.length > 2) w.drop(1) else w

    private fun recent(h: String): Int? {
        val r = rp
        if (r != null && r + 1 < pos && same(h, r + 1)) return r + 1
        var j = 1
        while (j <= 15 && pos - j >= 0) {
            if (same(h, pos - j)) return pos - j
            j += 1
        }
        return null
    }

    /**
     * Moved past without hearing it: orange, unless it was optional [ ] text (grey).
     * A short word repeated close by ("وإلى رسوله وإلى أمير المؤمنين") is often heard only
     * once: if it wasn't marked wrong, count it as read.
     */
    /** In the Qur'an a whole verse (two words or more, not the basmala) left out is the reader's
     *  slip: the reader who read a verse, left out the next two and went on to the fourth is held
     *  at the first word left out, in red, unless following along (the user, 17 Dec 2026). A
     *  verse the recogniser lost is read again, or passed with «قرأتها صحيحة». */
    private fun skipsWholeVerse(missed: List<Int>): Boolean = leftOutVerses(missed).isNotEmpty()
    private fun leftOutVerses(missed: List<Int>): List<IntRange> {
        if (!quran || autoSkip || missed.isEmpty()) return emptyList()
        val set = missed.toSet()
        val out = ArrayList<IntRange>()
        for (seg in missed.map { words[it].seg }.toSet()) {
            val qs = words.indices.filter { words[it].seg == seg }
            if (qs.size < 2 || !qs.all { it in set }) continue
            if (qs.joinToString(" ") { words[it].n } == BASMALA) continue
            out.add(qs.first()..qs.last())
        }
        return out
    }

    /** The word at `pos` is passed over, the reader having read on right. A du'a, not in strict
     *  recitation: a word is red or orange, never both, and counted once (the user, 19 Dec 2026).
     *  Heard as another word, it is the reader's slip: it stays red (shown, `wrong`), one error,
     *  and the reader goes on. Not heard at all (`lost`: what was heard there is the text further
     *  on), or heard nearly as written (the recogniser's way with it), it is orange and no error.
     *  `heard`: what stands in its place now, when that is known. */
    private fun pass(q: Int, heard: String? = null, lost: Boolean) {
        if (quran || words[q].opt || q != pos || words[q].state != WState.BAD) { markMissed(q); return }
        // (Strict recitation passes a red word only as the recogniser's way with a tiny one: `tiny`.)
        if (strict) {
            if (errAt.remove(q)) errs = maxOf(0, errs - 1)
            markMissed(q)
            return
        }
        // A word of the text just before, said in its place («وبقوتك» for «وبجبروتك»): taken as
        // read again when heard, and the word after it found this one missing.
        val earlier = recentAt == q && (badAt ?: -9) - recentK == 1 && recentR != q - 1
        // (What was first heard there was the next word of the text: this one was lost.)
        val next = q + 1 < words.size && heardAtErr[q] == words[q + 1].n
        val h = heard ?: heardAtErr[q]
        if (earlier || (!lost && !next && !(h == null || nearlySame(h, q)))) {
            words[q] = words[q].copy(state = WState.SHOWN, wrong = true)
            return
        }
        if (errAt.remove(q)) errs = maxOf(0, errs - 1)
        markMissed(q)
    }

    /** `h` may be the recogniser's way with the word at `q`: a short word («في», «من»: it mixes
     *  them all the time), its start («الرز» for «الرزية»), or most of its letters («ترجمت» for
     *  «وألجمت»), letters it takes for one another counting as one. */
    private fun nearlySame(h0: String, q: Int): Boolean {
        if (words[q].n.length <= 2) return true
        val h = core(h0, true); val e = core(words[q].n, true)
        val sh = if (h.length <= e.length) h else e
        val lg = if (h.length <= e.length) e else h
        if (sh.isEmpty() || (sh.length >= 2 && lg.startsWith(sh))) return true
        if (sh.length * 2 < lg.length) return false
        val pool = lg.toMutableList()
        var hit = 0
        for (c in sh) { val x = pool.indexOf(c); if (x >= 0) { pool.removeAt(x); hit++ } }
        return hit * 10 >= sh.length * 6
    }

    /** Strict recitation of a du'a: `h` heard for the word at `pos`, a word of one or two letters
     *  («بِهِ» heard "أبي", «لا» heard "لو"), is the recogniser's way with it, when the two words
     *  after it are heard right: Apple writes these words as it likes, and held the reader at
     *  «بي» for half a minute (19 Dec 2026). A word that shares no letter with it («من» for «في») isn't. */
    private fun tiny(h: String): Boolean =
        strict && !quran && !words[pos].opt && words[pos].n.length <= 2 && h.length <= 4 && h.any { it in words[pos].n }

    /** A word without «و» and «ال» before it; `sound`: letters Apple takes for one another as one. */
    private fun core(w0: String, sound: Boolean): String {
        var w = if (sound) w0.map { soundOf[it] ?: it }.joinToString("") else w0
        if (w.startsWith("و") && w.length > 3) w = w.drop(1)
        if (w.startsWith("ال") && w.length > 3) w = w.drop(2)
        return w
    }

    private fun markMissed(q: Int) {
        if (words[q].opt) { set(q, WState.SKIPPED); return }
        val n = words[q].n
        val near = maxOf(0, q - 3) until minOf(words.size, q + 4)
        if (words[q].state != WState.BAD && n.length <= 4 && near.any { it != q && words[it].n == n }) {
            set(q, WState.SHOWN)
            return
        }
        set(q, WState.MISSED)
    }

    /** Picks up a saved reading: the words before [p] are shown as read. */
    fun restore(p: Int) {
        if (p <= 0 || p > words.size) return
        for (q in 0 until p) {
            words[q] = words[q].copy(state = if (words[q].opt) WState.SKIPPED else WState.SHOWN, prior = true)
        }
        pos = p
        message = "أكمل من حيث توقّفت"
        checkFinish()
    }

    /** The word this reading began at, when not the top. */
    private var began = 0

    /** «إعادة»: back to where the reader began ([begin]); pressed again there, or begun at the top, to the top. */
    fun restart() {
        val s = if (pos > began || errs > 0) began else 0
        resetProgress()
        if (s > 0) begin(s)
    }

    /** The reader began at word [p], not at the top (a long surah, read from any ayah), with
     *  nothing read yet: the words before it stay hidden and aren't counted. */
    fun begin(p: Int) {
        if (p <= pos || p >= words.size || errs != 0 || rp != null ||
            !words.subList(0, p).all { it.state == WState.HIDDEN || it.state == WState.SHOWN && !it.revealed }) return
        pos = p; began = p; freshPos = p; fresh = 0; consumed = 0
        message = "بدأتَ من هنا"
        logEvent("بدء القراءة من «${words[p].txt}» ($p)")
    }

    /** Takes back the words from [p] on, passed a moment ago: something was said before word [p]
     *  that isn't in the text (Tilawa tells it only once the reader is past it). The next word
     *  heard wrong then stops the reader at [p]. */
    fun back(p: Int) {
        if (p < 0 || p >= pos || pos - p > 12 ||
            !words.subList(p, pos).all { (it.state == WState.SHOWN || it.state == WState.SKIPPED) && !it.prior }) return
        for (q in p until pos) words[q] = words[q].copy(state = WState.HIDDEN, wrong = false)
        pos = p; rp = null
        logEvent("رجوع إلى «${words[p].txt}» ($p): قيلت قبلها كلمة ليست في النص")
    }

    /** A du'a, not in strict recitation: the reader, held at the red word at `pos`, has read on
     *  right, and is at word [p]. The words gone past that were read ([read]) are shown; the
     *  others, said wrong or left out, stay red, one error each, and the reader goes on (see [pass]). */
    fun goOn(p: Int, read: Set<Int>) {
        if (!exactInput || quran || strict || p <= pos || p > words.size || words[pos].state != WState.BAD) return
        val red = (pos until p).filter { !words[it].opt && it !in read }
        for (q in pos until p) {
            if (words[q].opt) { set(q, WState.SKIPPED); continue }
            set(q, WState.SHOWN)
            if (q !in read) {
                words[q] = words[q].copy(wrong = true)
                if (errAt.add(q)) errs += 1
            }
        }
        logEvent("بقيت حمراء ومضى القارئ: ${red.joinToString(" ") { words[it].txt }}")
        // (What was heard so far is spent: the words heard wrong at the red word aren't for this one.)
        pos = p; freshPos = p; rp = null; badAt = null; consumed = lastList.size; fresh = consumed
        message = START
        skipTrailingOptional(); checkFinish()
    }

    /** Words read so far that need another look: wrong, unheard or revealed (by `id`). */
    val weakIDs: List<Int>
        get() = words.take(pos)
            .filter { !it.opt && (it.id in errAt || it.state == WState.MISSED || it.revealed) }.map { it.id }

    /** Segments that hold a word to look at again, in text order. */
    val weakSegs: List<Int> get() = weakIDs.map { words[it].seg }.distinct()

    /** Share of the words passed so far that were read right (not revealed, missed or wrong). */
    val accuracy: Int?
        get() {
            val passed = words.take(pos).filter { !it.opt && !it.prior && it.state != WState.HIDDEN }
            if (passed.isEmpty()) return null
            return passed.count { it.state == WState.SHOWN && !it.revealed && it.id !in errAt } * 100 / passed.size
        }

    /** Words the app moved past without hearing them right. */
    val missedCount: Int get() = words.count { it.state == WState.MISSED }

    private fun skipTrailingOptional() {
        if (pos < words.size && (pos until words.size).all { words[it].opt }) {
            for (q in pos until words.size) set(q, WState.SKIPPED)
            pos = words.size
        }
    }

    private fun checkFinish() {
        if (pos >= words.size && !finished && words.isNotEmpty()) {
            finished = true
            val m = missedCount
            message = if (m == 0) "أحسنت، أكملت النص"
            else "أكملت النص — $m كلمة لم تُسمع (بالبرتقالي): راجعها"
        }
    }

    fun logEvent(s: String) {
        log.add(s)
        onLog?.invoke(s)
    }

    // endregion

    // region optional spans

    private fun spanStart(i: Int): Int {
        var s = i
        while (s > 0 && words[s - 1].opt) s -= 1
        return s
    }

    /** First non-optional word at or after [i]. */
    private fun spanEnd(i: Int): Int {
        var e = i
        while (e < words.size && words[e].opt) e += 1
        return e
    }

    /**
     * A revision can merge, split or drop earlier heard words ("دفعت كم" → "دفعتكم"), which
     * shifts the list under `consumed`: the next word to check is no longer at that index.
     * Find it again from the last two matched words. If the word at `pos` was marked wrong
     * from a shifted index, and the shift put the right word back in view, take the mark off.
     */
    private fun reanchor(list: List<String>) {
        // An engine's words are never revised: nothing to re-anchor.
        if (exactInput || pos < 2 || pos >= words.size ||
            words[pos - 1].state != WState.SHOWN || words[pos - 2].state != WState.SHOWN) return
        val bad = words[pos].state == WState.BAD
        val base = if (bad) (badAt ?: consumed) else consumed
        if (base <= 0) return
        fun fits(j: Int): Boolean {
            // (The first word of the task, alone: a piece heard after it and taken as its tail was
            // then written as the next word, "فشرطوا ت" → "فشرطوا ذلك".)
            if (j == 1 && list.isNotEmpty()) return sim(AR.norm(list[0]), words[pos - 1].n)
            if (j < 2 || j > list.size) return false
            return sim(AR.norm(list[j - 1]), words[pos - 1].n) && sim(AR.norm(list[j - 2]), words[pos - 2].n)
        }
        if (base <= list.size && sim(AR.norm(list[base - 1]), words[pos - 1].n)) return
        for (d in SHIFTS) {
            if (!fits(base + d)) continue
            if (bad) {
                // Only when the shift brings the right word itself into view (else the red word blinked).
                val j = base + d
                if (d >= 0 || j >= list.size || !sim(AR.norm(list[j]), words[pos].n)) return
                set(pos, WState.HIDDEN)
                undoError()
                badAt = null; rp = null
                logEvent("تصحيح: «${words[pos].txt}» — تغيّر ترتيب ما سُمع")
            }
            consumed = base + d
            fresh = consumed; freshPos = pos
            return
        }
    }

    private fun undoError() {
        errs = errsBeforeBad
        errAt.remove(errPos)
    }

    /** `h` heard for the word at `pos`, then `c1` `c2` for the two after it: `h` was the
     *  recogniser's slip. Careful in strict recitation and in the Qur'an, where a like verse is
     *  near («والنهار إذا جلاها» for «والقمر إذا تلاها»): `h` must look like the word written,
     *  and in the Qur'an one of the two after it be the very word. */
    private fun confirmsSlip(h: String, c1: String, c2: String, lastCut: Boolean): Boolean {
        if (!same(c1, pos + 1) || !(same(c2, pos + 2) || (lastCut && startsWord(c2, pos + 2)))) return false
        // (A du'a, not strict: the reader went on, whatever was heard there; see `pass`.)
        if (!strict && (autoSkip || !quran)) return true
        return misheard(h, pos) && (!quran || c1 == words[pos + 1].n || c2 == words[pos + 2].n)
    }

    /** The first heard word not yet matched to the text. The ones before it were read before
     *  `pos`; a like passage further on must not take them again («إذا تلاها» read, then
     *  «والسماء» heard where «والنهار إذا جلاها» was left out, in al-Shams). */
    /** Found as the heard word after the latest one that is the word before `pos`. */
    private fun unmatchedFrom(list: List<String>, k: Int): Int {
        if (pos > 0) for (j in k downTo maxOf(fresh, k - 14)) if (same(AR.norm(list[j]), pos - 1)) return j + 1
        return if (words[pos].state == WState.BAD) minOf(badAt ?: k, k) else maxOf(fresh, k - 11)
    }

    /** A heard word that may be the recogniser's slip for the word at `i`: either is short, or
     *  most letters of the shorter are in the longer, «و» and «ال» set aside («والنهار» isn't
     *  «والقمر»; «لا» may be «إذا»). */
    private fun misheard(h0: String, i: Int, sound: Boolean = false): Boolean {
        val h = core(h0, sound); val e = core(words[i].n, sound)
        if (h.length <= 2 || e.length <= 2) return true
        val pool = (if (h.length >= e.length) h else e).toMutableList()
        var hit = 0
        for (c in if (h.length >= e.length) e else h) { val x = pool.indexOf(c); if (x >= 0) { pool.removeAt(x); hit++ } }
        return hit * 10 >= minOf(h.length, e.length) * 6
    }

    private val soundOf = mapOf('ث' to 'ف', 'ذ' to 'ز', 'ظ' to 'ز', 'ض' to 'ز', 'ص' to 'س', 'ط' to 'ت', 'ء' to 'ا')

    /** `a` then `b` are two words in a row of the text after the red word at `pos`. */
    private fun readsAhead(a: String, b: String): Boolean {
        if (a.isEmpty() || b.isEmpty() || maxOf(a.length, b.length) < 3) return false
        for (t in pos + 1 until minOf(words.size - 1, pos + 41)) if (same(a, t) && same(b, t + 1)) return true
        return false
    }

    /** The last word of a partial result is often cut short ("الوصي" for "الوصيين"). */
    private fun startsWord(h: String, i: Int): Boolean {
        if (i >= words.size || h.length < 3) return false
        return words[i].n.startsWith(h.dropLast(1))
    }

    /** A word ending in tanwin fath written by Apple as its start and «أن» ("رد أن" for «رِدْءاً»,
     *  whose hamza it doesn't write at all). */
    private fun tanweenSplit(h: String, nx: String): Boolean {
        if (quran || nx != "ان" || h.length < 2 || pos + 1 >= words.size || words[pos + 1].n == "ان" ||
            !words[pos].txt.contains('\u064B')) return false
        val e = words[pos].n.filter { it != 'ء' }
        return e.startsWith(h) && e.length - h.length <= 2
    }

    /** A short word read on into a word with «ال», whose «ال» isn't said: "بيسو" for «بيَ السوء». */
    private fun gluedOverArticle(h: String): Boolean {
        if (quran || pos + 1 >= words.size || words[pos].n.length > 3 || !words[pos + 1].n.startsWith("ال") || words[pos + 1].n.length <= 3) return false
        return glued(h, words[pos].n + words[pos + 1].n.drop(2))
    }

    private fun isSplitTail(list: List<String>, k: Int): Boolean {
        if (k <= 0 || pos <= 0 || words[pos - 1].state != WState.SHOWN) return false
        val h = AR.norm(list[k])
        val prev = AR.norm(list[k - 1])
        val w = words[pos - 1].n
        if (h.isEmpty() || h.length > 3 || w.length <= h.length + 1 || !sim(prev, w)) return false
        return w.endsWith(h) || (h.length >= 2 && w.endsWith(h.drop(1))) || sim(prev + h, w)
    }

    private class Aligned(val next: Int, val passed: List<Int>)

    /**
     * Matches heard words, in order, against the text from [from]. Short words (≤ 2 letters,
     * like «يا») and optional words may be passed over, at most two in a row, since the
     * recogniser often drops them. Also accepted: one heard word for two expected ones
     * ("عبدالله"), and one misheard word in the middle of the run when the heard word after
     * it fits ("يا أبناء أمير" for "يا بن أمير").
     */
    private fun align(hs: List<String>, from: Int): Aligned? {
        var e = from
        var i = 0
        // In the Qur'an no word may differ: like verses differ in one word («والليل» for «والنهار»).
        var subs = if (strict || (quran && !autoSkip)) 0 else 1
        val passed = mutableListOf<Int>()
        while (i < hs.size) {
            val h = hs[i]
            if (e >= words.size) return null
            if (same(h, e)) { e += 1; i += 1; continue }
            if (e + 1 < words.size && sim(h, words[e].n + words[e + 1].n)) { e += 2; i += 1; continue }
            // two heard words for one expected word ("رتب" "كم" for "رتبكم")
            if (i + 1 < hs.size && sim(h + hs[i + 1], words[e].n)) { e += 1; i += 2; continue }
            if (e > from && i > 0 && h.length <= 3 && words[e - 1].n.length > h.length + 1 &&
                (words[e - 1].n.endsWith(h) || (h.length >= 2 && words[e - 1].n.endsWith(h.drop(1))))) {
                i += 1; continue   // split-off tail of the word just matched ("مراتب" "بكم")
            }
            // passed-over short or optional words
            var f = e
            while (f < words.size && f - e < 2 && ((words[f].n.length <= 2 && !strict) || words[f].opt) && !same(h, f)) f += 1
            if (f > e && f < words.size && same(h, f)) {
                passed.addAll(e until f); e = f + 1; i += 1; continue
            }
            // one misheard word, not at either end of the run
            if (subs > 0 && i > 0 && i + 1 < hs.size && e + 1 < words.size && same(hs[i + 1], e + 1)) {
                subs -= 1; e += 1; i += 1; continue
            }
            // or one word dropped inside the run ("تضاد في ولا تنازع" for
            // "تضاد في حكمك ولا تنازع"); it is passed over (orange)
            if (subs > 0 && i > 0 && e + 1 < words.size && same(h, e + 1)) {
                subs -= 1; passed.add(e); e += 2; i += 1; continue
            }
            return null
        }
        return Aligned(e, passed)
    }

    private fun normed(list: List<String>, st: Int, k: Int) =
        list.subList(st, k + 1).map { AR.norm(it) }.filter { it.isNotEmpty() }

    private fun heard(list: List<String>, st: Int, k: Int) = list.subList(st, k + 1).joinToString(" ")

    /**
     * The recogniser often misses a word completely (e.g. «العالمين») while the reader goes
     * on. If the latest heard words (ending at [k]) fit the text a little after `pos`, the
     * words in between were not caught: mark them and continue from there.
     * The more words passed over, the more heard words must fit after them; up to ten words
     * can be passed over (the recogniser sometimes drops a whole phrase when it restarts).
     * Words that already matched before `pos` are not enough (six new ones for a long jump,
     * two for a short): in «وسعت كل شيء وبسلطانك الذي» the
     * first three were read in their own place.
     */
    private fun resyncPastMissedWord(list: List<String>, k: Int, final: Boolean): Boolean {
        if (k >= list.size) return false
        // A du'a heard by an engine: what it gives is where the reader is, not guesses at words.
        // Passing words here on the likeness of common words («التي», «كل شيء» come again and
        // again) took a line the reader left out as read.
        if (exactInput && !quran && !autoSkip) return false
        // One word misheard in its place ("ومن" for "وابن") and the next two heard right
        // ("سيد الوصي…"): move on now. The reader sees the red word and may stop, so waiting
        // for more words would leave both waiting. In strict recitation only a short word, or
        // one heard nearly as written: Apple hears «إذا» as «لا», a reader's other word is wrong.
        // Strict recitation of a du'a passes no red word at all: the reader says it again.
        val b = badAt
        if (words[pos].state == WState.BAD && b != null && b + 2 == k && pos + 2 < words.size &&
            (!(strict && !quran) || tiny(AR.norm(list[b]))) &&
            confirmsSlip(AR.norm(list[b]), AR.norm(list[b + 1]), AR.norm(list[b + 2]), k == list.size - 1 && !final)) {
            logEvent("لم يُلتقط: ${words[pos].txt} — سُمع مكانها: ${list[b]} ثم ${list[b + 1]} ${list[b + 2]}")
            pass(pos, AR.norm(list[b]), false)
            set(pos + 1, WState.SHOWN)
            set(pos + 2, WState.SHOWN)
            pos += 3
            return true
        }
        // Strict recitation passes over nothing more: the reader is held at the word.
        if (strict) return false
        // A du'a whose lines begin alike («اللهم اغفر لي الذنوب التي…», five times in Kumayl): the
        // reader went back and is reading on from there, word after word. That is not yet the
        // next line: wait for the word that tells them apart (taken as the next line, a line said
        // twice left the words after it marked as not heard).
        val r0 = rp
        if (!quran && k > 0 && r0 != null && r0 + 1 < pos && same(AR.norm(list[k]), r0 + 1) && same(AR.norm(list[k - 1]), r0)) return false
        // Three new heard words that are, word for word, the text one to three words ahead
        // ("قد في الحمل وقد خاب من" for «قد أفلح من زكاها وقد خاب من»): the recogniser lost a
        // word or two and the reader went on. Waiting for five made the reader stop at the red
        // word and nothing moved.
        if (words[pos].state == WState.BAD && k - fresh + 1 >= 3 && k >= 2 && k - 2 >= unmatchedFrom(list, k)) {
            val hs = (k - 2..k).map { AR.norm(list[it]) }
            if (hs.all { it.isNotEmpty() } && hs.count { it.length >= 3 } >= 2 &&
                !(pos >= 2 && (0 until 3).all { same(hs[it], pos - 2 + it) })) {
                for (skip in 1..minOf(3, reach)) {
                    if (pos + skip + 2 >= words.size) break
                    if (!(0 until 3).all { same(hs[it], pos + skip + it) }) continue
                    if (skipsWholeVerse((pos until pos + skip).toList())) continue
                    val missed = (pos until pos + skip).joinToString(" ") { words[it].txt }
                    logEvent("لم يُلتقط: $missed — سُمع بعده: ${heard(list, k - 2, k)}")
                    for (q in pos + 1 until pos + skip) markMissed(q)
                    pass(pos, lost = (badAt ?: -1) >= k - 2)
                    for (q in pos + skip until pos + skip + 3) set(q, WState.SHOWN)
                    pos += skip + 3
                    return true
                }
            }
        }
        // A reader who left out whole lines is held at the first of them; only following along
        // («تجاوز الكلمات غير المسموعة», or the open text) goes further.
        for (skip in 1..reach) {
            if (pos + skip >= words.size) break
            // One missed word needs two long heard words after it; more missed words need
            // more. Past three words a whole phrase was dropped: six heard words must fit.
            val need = if (skip <= 3) (if (final) 1 else 2) + skip else 6
            if (k - fresh + 1 < (if (skip <= 3) 2 else 6)) continue
            for (st in maxOf(unmatchedFrom(list, k), k - 12)..(k - need + 1)) {
                val hs = normed(list, st, k)
                if (hs.size < need) continue
                if (!(hs.size >= 3 || (hs.all { it.length >= 4 } && (final || k < list.size - 1)))) continue
                val a = align(hs, pos + skip) ?: continue
                if (skipsWholeVerse((pos until pos + skip).toList() + a.passed.filter { it < a.next })) continue
                val missed = (pos until pos + skip).joinToString(" ") { words[it].txt }
                logEvent("لم يُلتقط: $missed — سُمع بعده: ${heard(list, st, k)}")
                for (q in pos + 1 until pos + skip) markMissed(q)
                pass(pos, lost = (badAt ?: -1) >= st)
                for (q in pos + skip until a.next) if (q in a.passed) markMissed(q) else set(q, WState.SHOWN)
                pos = a.next
                return true
            }
        }
        return sparseResync(list, k)
    }

    /**
     * The recogniser drops words now and then all through a slow recitation ("تبا له وتب ماك
     * سيصل ذات امرأة في" for «تبت يدا أبي لهب وتب ما أغنى عنه ماله وما كسب سيصلى نارا ذات
     * لهب وامرأته…»): no three heard words in a row fit, though the reader goes on right.
     * Line up the new heard words with the next forty words of the text, in order, as many as
     * fit. If at least three long ones fit, half of what was heard or more, the latest heard
     * words among them and the first not far off, go on after the last: what fit shown, what
     * was not heard in between passed over (orange).
     */
    private fun sparseResync(list: List<String>, k: Int): Boolean {
        val st = maxOf(fresh, k - 11, unmatchedFrom(list, k))
        if (k - st + 1 < 4) return false
        val hs = (st..k).map { AR.norm(list[it]) }
        val w = minOf(words.size - pos, 40)
        if (w <= 1) return false
        val dp = Array(hs.size + 1) { IntArray(w + 1) }
        for (i in 1..hs.size) for (j in 1..w) {
            val fit = if (hs[i - 1].isNotEmpty() && same(hs[i - 1], pos + j - 1)) dp[i - 1][j - 1] + 1 else 0
            dp[i][j] = maxOf(dp[i - 1][j], dp[i][j - 1], fit)
        }
        val pairs = ArrayList<Pair<Int, Int>>()
        // End at the nearest text that gives the most matches: when the last heard word could
        // match here or further on («حتى يلقى ربه», later «حتى مضى» in the Shaqshaqiya), the
        // further one would mark every word in between missed.
        var i = hs.size; var j = w
        while (j > 1 && dp[i][j - 1] == dp[i][w]) j--
        while (i > 0 && j > 0) {
            if (hs[i - 1].isNotEmpty() && same(hs[i - 1], pos + j - 1) && dp[i][j] == dp[i - 1][j - 1] + 1) {
                pairs.add(0, (i - 1) to (j - 1)); i--; j--
            } else if (dp[i - 1][j] >= dp[i][j - 1]) i-- else j--
        }
        val long = pairs.count { hs[it.first].length >= 3 }
        if (long < 3 || pairs.size * 2 < hs.size) return false
        val first = pairs.first(); val last = pairs.last()
        if (last.first < hs.size - 2) return false
        // Farther than the usual jump only on strong evidence: a whole stretch the recogniser
        // never heard (al-Shams offline, «قد أفلح» to «فكذبوه» lost), then six long words or
        // more in order, three in four of what was heard, and only at the start of what was heard
        // after a break: a reader who forgot a passage and went on without a break is still told.
        if (first.second > reach &&
            !(long >= 6 && pairs.size * 4 >= hs.size * 3 && st == 0 && first.first <= 1)) return false
        val shown = pairs.map { pos + it.second }.toSet()
        val end = pos + last.second
        // No more passed over than twice what was heard: a few common words far apart («وعلى»,
        // «اللهم» in زيارة عاشوراء, where the same phrases come again and again) aren't the reader
        // forty words on.
        if (end - pos + 1 - shown.size > 2 * hs.size + 4) return false
        // Nor, in a du'a, more in a row than `reach`.
        if (!quran && !autoSkip) {
            var run = 0; var longest = 0
            for (q in pos..end) { if (q in shown || words[q].opt) run = 0 else { run++; longest = maxOf(longest, run) } }
            if (longest > reach) return false
        }
        // A verse left out with nothing heard where it should be was left out by the reader; with
        // something heard there ("ماك" for «ما أغنى عنه ماله وما كسب») the recogniser lost it.
        for (v in leftOutVerses((pos..end).filter { it !in shown })) {
            val before = pairs.lastOrNull { pos + it.second < v.first }?.first ?: -1
            val after = pairs.firstOrNull { pos + it.second > v.last }?.first ?: hs.size
            if (after - before <= 1) return false
        }
        val missed = (pos..end).filter { it !in shown }.joinToString(" ") { words[it].txt }
        logEvent("لم يُلتقط: $missed — سُمع متفرقًا: ${heard(list, st, k)}")
        for (q in pos..end) if (q in shown) set(q, WState.SHOWN) else if (q != pos) markMissed(q)
        if (pos !in shown) pass(pos, lost = pairs.any { st + it.first == (badAt ?: -1) })
        pos = end + 1
        return true
    }

    /**
     * The heard word at `list[k]` doesn't fit at `pos`, which is inside an optional [ ] span
     * or right after one. Optional text often starts like the text after it (زيارة عاشوراء:
     * "[ السلام عليك يا خيرة الله … ] السلام عليك يا بن أمير…"), so a reader who skipped it
     * got matched into it. If the latest heard words (ending at [k], at least two) fit the
     * text right after the span, mark the span skipped and continue from there.
     */
    private fun realignAfterOptional(list: List<String>, k: Int): Boolean {
        val start: Int
        val end: Int
        if (pos < words.size && words[pos].opt) {
            start = spanStart(pos); end = spanEnd(pos)
        } else if (pos > 0 && words[pos - 1].opt) {
            start = spanStart(pos - 1); end = pos
        } else {
            return false
        }
        if (end >= words.size || k >= list.size) return false
        // Longest window first: the earliest heard word that still lets everything fit.
        for (st in maxOf(0, k - 12) until k) {
            val hs = normed(list, st, k)
            if (hs.size < 2) continue
            val a = align(hs, end) ?: continue
            for (q in start until end) set(q, WState.SKIPPED)
            for (q in end until a.next) if (q in a.passed) markMissed(q) else set(q, WState.SHOWN)
            pos = a.next
            logEvent("تجاوز ما بين الأقواس عند «${words[start].txt}» — سُمع: ${heard(list, st, k)}")
            return true
        }
        return false
    }

    /** The recogniser's earlier words, as they stand now, show a marked word was read right. */
    private fun reviseMarkedWord(list: List<String>, final: Boolean) {
        val b = badAt ?: return
        if (pos >= words.size || words[pos].state != WState.BAD) return
        if (b < list.size && (b < list.size - 1 || final) && realignAfterOptional(list, b)) {
            // The revised word shows the reader had skipped the [ ] text before it.
            undoError()
            rp = null; badAt = null
            consumed = b + 1
            message = START
            skipTrailingOptional(); checkFinish()
        } else if (pos > 0 && b > 0 && b - 1 < list.size && words[pos - 1].state == WState.SHOWN &&
            glued(AR.norm(list[b - 1]), words[pos - 1].n + words[pos].n)) {
            // A revision merged the previous word with this one ("عبد" "الله" → "عبدالله").
            set(pos, WState.SHOWN)
            logEvent("تصحيح: «${words[pos].txt}» كانت ملتصقة بالكلمة قبلها")
            undoError()
            pos += 1
            rp = null; badAt = null
            consumed = b
            message = START
            skipTrailingOptional(); checkFinish()
        } else if (b <= list.size) {
            val stop = if (final) list.size else list.size - 1
            var i = b
            var wentOn = false
            while (i < stop) {
                // Two heard words in a row that are the text further on: the reader went on
                // past the red word («ورأيت الناس يدخلون في دين الله» after «نصر» in al-Nasr).
                // The same word said later in what they read («الله») isn't the red one read.
                // In a du'a the reader held at the word says it again after having read on, and
                // Apple writes it first in pieces ("ف بشرط" for «فشرطوا»), which were taken as wrong,
                // then whole: the red word followed by the word after it is the red one, read.
                if (i > b && readsAhead(AR.norm(list[i - 1]), AR.norm(list[i]))) { if (quran) break; wentOn = true }
                if (same(AR.norm(list[i]), pos) && (!wentOn || (i + 1 < list.size && pos + 1 < words.size &&
                        (same(AR.norm(list[i + 1]), pos + 1) || (i + 1 == list.size - 1 && !final && startsWord(AR.norm(list[i + 1]), pos + 1)))))) {
                    set(pos, WState.SHOWN)
                    logEvent("تصحيح: «${words[pos].txt}» سُمعت صحيحة بعد المراجعة")
                    undoError()
                    pos += 1
                    rp = null; badAt = null
                    consumed = i + 1
                    message = START
                    skipTrailingOptional(); checkFinish()
                    break
                }
                i += 1
            }
        }
    }

    /** [list] = words returned so far by the current recognition task. [final] = task finished. */
    fun feed(list: List<String>, final: Boolean) {
        // The engines follow a du'a without its optional [ ] text and never give its words:
        // passed at once, so the same words after it aren't taken for it.
        if (exactInput) while (pos < words.size && words[pos].opt) { set(pos, WState.SKIPPED); pos += 1 }
        // Offline, the recogniser starts its list over after every pause ("بسم الله الرحمن
        // الرحيم", then "الكوثر", then "إن"): what it heard before the pause is gone, not
        // revised. Read the new list from its start, as a new task.
        // A list that starts over is one or two words long, and its first word is none of the
        // words heard before (a revision changes a word into a like one).
        val first = list.firstOrNull()?.let { AR.norm(it) }
        if (first != null && list.size <= 2 && consumed > 0 && lastList.isNotEmpty() && lastList.none { sim(first, it) } &&
            (maxOf(0, pos - consumed - 1) until pos).none { same(first, it) }) taskStarted()
        lastList = list.map { AR.norm(it) }
        reviseMarkedWord(list, final)
        reanchor(list)
        var k = consumed
        while (k < list.size) {
            if (pos >= words.size) return
            if (pos != freshPos) { fresh = k; freshPos = pos }
            val heard = AR.norm(list[k])
            if (heard.isEmpty()) { consumed = k + 1; k += 1; continue }
            val isLast = k == list.size - 1 && !final

            // optional words: jump over them if the heard word matches a later word
            if (words[pos].opt && !same(heard, pos)) {
                var j = pos + 1
                var f = -1
                while (j < words.size) {
                    if (same(heard, j)) { f = j; break }
                    if (!words[j].opt) break
                    j += 1
                }
                if (f >= 0) {
                    for (q in pos until f) set(q, WState.SKIPPED)
                    pos = f
                }
            }

            // The recogniser merged two words in a revision ("عبد" "الله" → "عبدالله"), which
            // shifts the list: the word at `pos` was already said, inside the previous heard word.
            if (!same(heard, pos) && k > 0 && pos > 0 && words[pos - 1].state == WState.SHOWN &&
                glued(AR.norm(list[k - 1]), words[pos - 1].n + words[pos].n)) {
                badAt = null; rp = null
                set(pos, WState.SHOWN)
                pos += 1
                skipTrailingOptional(); checkFinish()
                if (pos >= words.size) return
                continue   // re-check the same heard word against the next expected word
            }

            // The recogniser split a pronoun ending off the previous word ("دفعت" "كم" for
            // "دفعتكم"); the previous word already matched, so this piece is just its tail.
            if (!same(heard, pos) && isSplitTail(list, k)) {
                consumed = k + 1; k += 1
                continue
            }

            if (!same(heard, pos) && realignAfterOptional(list, k)) {
                rp = null; badAt = null
                consumed = k + 1; k += 1
                skipTrailingOptional(); checkFinish()
                if (pos >= words.size) return
                continue
            }

            if (!same(heard, pos)) {
                // two heard words for one expected word, or one heard word glued from two
                val nx = if (k + 1 < list.size) AR.norm(list[k + 1]) else ""
                if (nx.isNotEmpty() && (glued(heard + nx, words[pos].n) || tanweenSplit(heard, nx))) {
                    badAt = null
                    set(pos, WState.SHOWN)
                    pos += 1
                    consumed = k + 2; k += 2
                    skipTrailingOptional(); checkFinish()
                    if (pos >= words.size) return
                    continue
                }
                var m = -1
                if (pos + 1 < words.size && (glued(heard, words[pos].n + words[pos + 1].n) || gluedOverArticle(heard))) {
                    m = pos + 1
                } else if (pos + 2 < words.size && words[pos + 1].opt &&
                    glued(heard, words[pos].n + words[pos + 2].n)) {
                    m = pos + 2
                }
                if (m >= 0) {
                    badAt = null
                    for (q in pos..m) set(q, if (words[q].opt && q < m) WState.SKIPPED else WState.SHOWN)
                    pos = m + 1
                    consumed = k + 1; k += 1
                    skipTrailingOptional(); checkFinish()
                    if (pos >= words.size) return
                    continue
                }
            }

            if (!exactInput && !same(heard, pos) && resyncPastMissedWord(list, k, final)) {
                rp = null; badAt = null
                consumed = k + 1; k += 1
                skipTrailingOptional(); checkFinish()
                if (pos >= words.size) return
                continue
            }

            // recogniser missed one word but heard the next two correctly
            if (!exactInput && !same(heard, pos) && pos + 2 < words.size) {
                val h1 = if (k + 1 < list.size) AR.norm(list[k + 1]) else ""
                val h2 = if (k + 2 < list.size) AR.norm(list[k + 2]) else ""
                var rs = 0
                if (h1.isNotEmpty() && h2.isNotEmpty() && same(h1, pos + 1) && same(h2, pos + 2)) {
                    rs = 1
                } else if (same(heard, pos + 1) && h1.isNotEmpty() && same(h1, pos + 2)) {
                    rs = 2
                }
                // A short word the recogniser may have dropped or written its own way, and the two
                // words after it not both heard yet: wait for them. Taken up at once, the heard word
                // was an error at the short word, or a word read before, and the reader was held
                // («لك» in «فشرطوا لك ذلك», heard "فشرطوا ذلك").
                // (A red word, in strict recitation: only read again from the word before it, and
                // dropped again: «فشرطوا ذلك» heard a second time for «فشرطوا لك ذلك».)
                val red = words[pos].state == WState.BAD
                val again = strict && !quran && k > 0 && pos > 0 && same(AR.norm(list[k - 1]), pos - 1)
                val short = !words[pos].opt && (!red || again) && (if (strict) words[pos].n.length <= 3 else autoSkip || words[pos].n.length <= 2)
                if (rs == 0 && !final && !quran && short && k + 2 >= list.size && (same(heard, pos + 1) || (!red && tiny(heard)))) break
                // (Strict recitation of a du'a: a tiny word in the recogniser's own way.)
                if (rs == 1 && tiny(heard) && words[pos].state != WState.BAD) {
                    logEvent("لم يُلتقط: ${words[pos].txt} — سُمع مكانها: ${list[k]}")
                    markMissed(pos)
                    pos += 1
                    consumed = k + 1; k += 1
                    continue
                }
                // Only the start of the word came through ("يخ" for «يخفى», "صد" for «صدور»), and
                // the next two are right: it was read.
                if (rs == 1 && heard.length >= 2 && words[pos].n.length >= 4 &&
                    words[pos].n.startsWith(heard) && !words[pos].opt) {
                    logEvent("قُبلت «${words[pos].txt}» من أولها: ${list[k]}")
                    badAt = null
                    set(pos, WState.SHOWN)
                    pos += 1
                    consumed = k + 1; k += 1
                    continue
                }
                // In the Qur'an the recogniser drops words of any length («إنا أعطيناك الكوثر» heard
                // "إنا الكوثر"); elsewhere only short ones are taken as dropped.
                // In the Qur'an the two after it must be the very words, not a like verse
                // («والنهار إذا جلاها» isn't «والقمر إذا تلاها» without «والقمر»).
                val exact = if (rs == 1) h1 == words[pos + 1].n && h2 == words[pos + 2].n
                    else rs == 2 && heard == words[pos + 1].n && h1 == words[pos + 2].n
                // Strict recitation: only a short word («من», «إذا», «وما»), which Apple drops all the time.
                // (In a du'a, not when another word was heard in its place, or the word is red: «آخر» for «أول».)
                if (!(strict && !quran && (rs == 1 || (red && !again))) && (if (strict) words[pos].n.length <= 3 else autoSkip || words[pos].n.length <= 2 || (quran && exact)) && rs != 0 && !words[pos].opt) {
                    logEvent("لم يُلتقط: ${words[pos].txt}")
                    pass(pos, lost = false)
                    badAt = null
                    pos += 1
                    if (rs == 1) { consumed = k + 1; k += 1 }
                    continue
                }
            }

            // The red word heard again while the reader reads on past it («تلاها والنهار إذا»
            // with «إذا» red after «والقمر»): the same word further on, not the red one read.
            val ahead = words[pos].state == WState.BAD && k > 0 && readsAhead(AR.norm(list[k - 1]), heard)
            if (same(heard, pos) && !ahead) {
                rp = null; badAt = null
                set(pos, WState.SHOWN)
                pos += 1
                consumed = k + 1; k += 1
                skipTrailingOptional(); checkFinish()
                if (pos >= words.size) return
            } else if (isLast) {
                break
            } else {
                val r = recent(heard)
                if (r != null) {
                    rp = r
                    if (heard.length >= 4 && !sim(heard, words[pos].n) && dropWaw(heard) == dropWaw(words[r].n)) { recentAt = pos; recentK = k; recentR = r }
                    consumed = k + 1; k += 1
                    message = "أنتظر الكلمة المطلوبة…"
                } else {
                    // One error per stuck word, not one for every word read after it.
                    if (words[pos].state != WState.BAD) {
                        errsBeforeBad = errs
                        errs += 1
                        badAt = k
                        errPos = pos
                        errAt.add(pos)
                        heardAtErr[pos] = AR.norm(list[k])
                    }
                    logEvent("خطأ عند «${words[pos].txt}» ($pos) سُمع: ${list[k]} — آخر ما سُمع: ${list.takeLast(8).joinToString(" ")}")
                    set(pos, WState.BAD)
                    consumed = k + 1; k += 1
                    message = "خطأ، أعد الكلمة أو اضغط «اكشف الكلمة»"
                }
            }
        }
    }

    // endregion

    companion object {
        /** What an engine gives for a word it heard read wrong: a word that is nowhere in any text. */
        const val UNHEARD = "ززززز"
        const val START = "اضغط الميكروفون وابدأ القراءة"
        private const val FARTHEST = 10
        private val BASMALA = listOf("بسم", "الله", "الرحمن", "الرحيم").joinToString(" ") { AR.norm(it) }
        private val ibn = setOf("ابن", "بن")
        private val ibnHeard = setOf("ابناء", "ابنا", "ابن", "بن")
        private val SHIFTS = intArrayOf(-1, 1, -2, 2, -3, 3, -4, -5, -6, -7, -8)

        /**
         * The words of a text. Brackets become their own tokens wherever they are (also
         * "]word" or "word["), and are kept on screen around the optional words.
         */
        fun wordsOf(item: TextItem, segs: Set<Int>? = null): List<Word> {
            val out = mutableListOf<Word>()
            var gid = 0
            item.lines.forEachIndexed { si, line ->
                if (segs != null && si !in segs) {
                    gid += AR.wordCount(line, item.shown != null)
                    return@forEachIndexed
                }
                var opt = false
                var pendingOpen = false
                val lineStart = out.size
                val toks = line.replace("[", " [ ").replace("]", " ] ").split(' ', '\n', '\t')
                // The Uthmani tokens, used only when there is exactly one for each word.
                val disp = item.shown?.getOrNull(si)?.split(' ')
                    ?.takeIf { d -> d.size == toks.count { it.isNotEmpty() && it != "[" && it != "]" && AR.norm(it).isNotEmpty() } }
                val alt = item.shownAlt?.getOrNull(si)?.split(' ')?.takeIf { disp != null && it.size == disp.size }
                var di = 0   // the word of the line, in disp/alt
                for (t in toks) {
                    if (t.isEmpty()) continue
                    if (t == "[") { opt = true; pendingOpen = true; continue }
                    if (t == "]") {
                        opt = false
                        if (!pendingOpen && out.size > lineStart) out[out.size - 1] = out.last().copy(close = true)
                        pendingOpen = false
                        continue
                    }
                    val n = AR.norm(t)
                    if (n.isEmpty()) continue
                    // The letters opening a surah are read letter by letter: one word for each
                    // name, drawn together as the one word of the mushaf.
                    val names = if (disp != null && out.size == lineStart) AR.openingLetters(t) else null
                    val d = disp?.get(di)
                    (names ?: listOf(t)).forEachIndexed { k, txt ->
                        out.add(Word(out.size, si, txt, if (names == null) n else AR.norm(txt), opt, open = pendingOpen, gid = gid,
                            shown = if (d == null || d == "+" || k > 0) "" else d, glue = d == "+" || (d != null && k > 0),
                            shownAlt = if (k == 0) alt?.get(di)?.takeIf { it != "+" } ?: "" else ""))
                        gid += 1
                        pendingOpen = false
                    }
                    di += 1
                }
            }
            return out
        }
    }
}
