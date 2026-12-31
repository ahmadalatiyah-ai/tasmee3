package com.ahmad.tasmee3

import android.content.Context
import android.content.SharedPreferences
import com.ahmad.tasmee3.core.Mushaf
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.WState
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

/** Where each text was left and which words were hard, kept between launches. */
class Progress(private val context: Context) {
    private val d: SharedPreferences = context.getSharedPreferences("progress", Context.MODE_PRIVATE)
    val hadith = HadithStore(context.getSharedPreferences("hadith", Context.MODE_PRIVATE))

    fun pos(title: String) = d.getInt("pos.$title", 0)
    fun done(title: String) = d.getBoolean("done.$title", false)
    val last: String? get() = d.getString("lastTitle", null)

    fun save(title: String, pos: Int, total: Int) {
        // (Opening or starting over is no reciting: it doesn't count towards the days in a row.)
        if (pos > pos(title)) WidgetFeed.recited(context, pos - pos(title))
        d.edit().apply {
            putInt("pos.$title", pos)
            putString("lastTitle", title)
            if (total > 0 && pos >= total) putBoolean("done.$title", true)
        }.apply()
    }

    /** Recited to the end by heart: how a narration becomes known. */
    fun markDone(title: String) = d.edit().putBoolean("done.$title", true).apply()

    fun clear(title: String) = d.edit().remove("pos.$title").remove("done.$title").apply()

    private var favsNow by mutableStateOf<List<String>?>(null)
    /** Titles marked to be found quickly, in the order they were marked; the screens watch it. */
    var favs: List<String>
        get() = favsNow ?: readFavs(d)
        set(titles) { favsNow = titles; d.edit().putString(FAVS, JSONArray(titles).toString()).apply() }

    fun toggleFav(title: String) { favs = if (title in favs) favs - title else favs + title }

    /** Words (index in the whole text) the reader struggled with last time. */
    fun weak(title: String): Set<Int> =
        d.getStringSet("weak.$title", null).orEmpty().mapNotNull { it.toIntOrNull() }.toSet()

    /**
     * Per word (its index, as text): [recitals it was got wrong in, days it was read right since,
     * the last such day]. Kept apart from [weak], which one right reading clears.
     */
    fun hard(title: String): Map<String, List<Int>> = parseHard(d.getString("hard.$title", null))

    /** Words got wrong in three recitals: they stay marked until read right on three days. */
    fun chronic(title: String): Set<Int> = chronic(hard(title))

    /** «امسح أخطائي في هذا النص». */
    fun forget(title: String) {
        d.edit().remove("weak.$title").putString("hard.$title", "{}").apply()
        weakVersion += 1
    }

    // For the account (Sync.kt).

    fun marks(): Map<String, Mark> = d.all.keys
        .mapNotNull { k -> PARTS.firstOrNull { k.startsWith(it) }?.let { k.removePrefix(it) } }.distinct()
        .associateWith { Mark(0, pos(it), done(it), weak(it).sorted(), hard(it)) }

    fun put(marks: Map<String, Mark>, last: String?) {
        val here = marks()
        d.edit().apply {
            for ((title, m) in marks) if (here[title]?.same(m) != true) {
                putInt("pos.$title", m.pos)
                putBoolean("done.$title", m.done)
                putStringSet("weak.$title", m.weak.map { it.toString() }.toSet())
                if (m.hard != null) putString("hard.$title", JSONObject(m.hard).toString())
            }
            if (last != null) putString("lastTitle", last)
        }.apply()
        weakVersion += 1
    }

    fun remove(titles: Set<String>, last: Boolean) {
        d.edit().apply {
            for (t in titles) for (p in PARTS) remove(p + t)
            if (last) remove("lastTitle")
        }.apply()
        weakVersion += 1
    }

    companion object {
        private val PARTS = listOf("pos.", "done.", "weak.", "hard.")
        const val CHRONIC_AFTER = 3
        const val CLEAN_DAYS = 3

        fun parseHard(json: String?): Map<String, List<Int>> = runCatching {
            val o = JSONObject(json ?: "{}")
            o.keys().asSequence().associateWith { k -> o.getJSONArray(k).let { a -> List(a.length()) { a.getInt(it) } } }
        }.getOrDefault(emptyMap())

        fun chronic(h: Map<String, List<Int>>): Set<Int> =
            h.filter { it.value.size == 3 && it.value[0] >= CHRONIC_AFTER }.keys.mapNotNull { it.toIntOrNull() }.toSet()

        fun today(): Int = java.time.LocalDate.now().let { it.year * 10000 + it.monthValue * 100 + it.dayOfMonth }

        /**
         * One recital's words added to the count. [counted] is the recital's own note of the words
         * it has counted as wrong, with what they had before: saving twice counts once, and a word
         * then forgiven («قرأتها صحيحة») goes back to what it had. The same as ios/…/Theme.swift.
         */
        fun tally(before: Map<String, List<Int>>, hard: List<Int>, clean: List<Int>, covered: Boolean,
                  counted: MutableMap<Int, List<Int>>, today: Int): Map<String, List<Int>> {
            val h = before.filterValues { it.size == 3 }.toMutableMap()
            for (g in hard) if (g !in counted) {
                val e = h["$g"] ?: listOf(0, 0, 0)
                counted[g] = e
                h["$g"] = listOf(e[0] + 1, 0, 0)
            }
            for (g in clean) {
                counted.remove(g)?.let { e -> if (e[0] == 0) h.remove("$g") else h["$g"] = e }
                val e = h["$g"] ?: continue
                if (!covered || e[2] == today) continue
                if (e[1] + 1 >= CLEAN_DAYS) h.remove("$g") else h["$g"] = listOf(e[0], e[1] + 1, today)
            }
            return h
        }
        const val FAVS = "favourites"
        fun readFavs(d: SharedPreferences): List<String> =
            runCatching { JSONArray(d.getString(FAVS, null) ?: "[]").let { a -> List(a.length()) { a.getString(it) } } }.getOrDefault(emptyList())
    }

    /** Grows whenever weak words are saved, so screens showing them can look again. */
    var weakVersion by mutableIntStateOf(0)
        private set

    /**
     * Words that were hard this time join the weak set; words read cleanly leave it.
     * [stuck]: also the word at the cursor, when the reader gave up there.
     * [covered]: the text was hidden, so a word read right was read from memory.
     */
    fun recordWeak(s: Session, stuck: Boolean = false, covered: Boolean = false) {
        val weak = s.weakIDs.toSet()
        val read = s.words.take(s.pos).filter { !it.opt && !it.prior }
        val hard = read.filter { it.id in weak }.map { it.gid } +
            listOfNotNull(if (stuck) s.words.getOrNull(s.pos)?.gid else null)
        val clean = read.filter { it.id !in weak && it.state == WState.SHOWN }.map { it.gid }
        if (hard.isEmpty() && clean.isEmpty()) return
        val now = weak(s.title) - clean.toSet() + hard
        val h = tally(hard(s.title), hard, clean, covered, s.counted, today())
        d.edit().putStringSet("weak.${s.title}", now.map { it.toString() }.toSet()).putString("hard.${s.title}", JSONObject(h).toString()).apply()
        weakVersion += 1
    }
}

/** The reader's choices, kept between launches and watched by the screens. */
class Settings(context: Context) {
    companion object {
        /** From the settings slider or pinching the text while reading. */
        val FONT_RANGE = 20..56
    }

    private val d: SharedPreferences = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    /** The control panel's values for settings the reader has not chosen. */
    var panel by mutableStateOf(com.ahmad.tasmee3.core.Config.Defaults())

    var fontSize by Kept(27, d::getInt, { panel.fontSize }) { k, v -> putInt(k, v) }
    /** The lines of a du'a or ziyara one after another, as in a book, rather than each on its own. */
    var joined by Kept(false, d::getBoolean, { panel.joined }) { k, v -> putBoolean(k, v) }
    /** The Qur'an as the pages of the mushaf, line for line. */
    var quranPages by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** On a wide screen: the list is put away while reading; and the mushaf as one page rather than two. */
    var listHidden by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var onePage by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** Days added to the Umm al-Qura date, where the month was seen a day earlier or later. */
    var hijriOffset by Kept(0, d::getInt) { k, v -> putInt(k, v) }
    /** "auto" (as the control panel sets it), or "-1", "0", "1" days from Umm al-Qura. A correction
     *  chosen before there was «تلقائي» ([hijriOffset]) stays the reader's choice. */
    var hijriMode by Kept(d.getInt("hijriOffset", 0).let { if (it != 0) it.toString() else "auto" }, { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    /** The a'mal ticked as done: "1448-7-7|night|0" a line each. */
    /** How a du'a or ziyara opens: "auto" (shown until reciting it has begun), "shown" or "hidden". */
    var openShown by Kept("auto", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    /** The du'a text's font: "amiri" or "scheherazade". */
    var textFont by Kept("amiri", { k, def -> d.getString(k, def) ?: def }, { panel.textFont }) { k, v -> putString(k, v) }
    /** The Ma'sumin (or cities) whose texts are folded away under their heading on the home list, a line each. */
    var folded by Kept("", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    /** The groups of the narrations' doors folded away under their headings, a line each. */
    var foldedDoors by Kept("", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    var amalDone by Kept("", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    /** The Qur'an's font: "khatt" (DigitalKhatt, the default), "hafs" (the Complex's Madinah
     *  font) or "amiri". Older values ("madina", "taha") fall back to the default. */
    var quranFont by Kept("khatt", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    var haptics by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** Show words only when their segment is finished, instead of one by one. */
    var bySentence by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    var highlightWeak by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var useHints by Kept(true, d::getBoolean, { panel.useHints }) { k, v -> putBoolean(k, v) }
    var offline by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** The engines on the phone itself, in place of its recogniser: the sounds engine for du'a and ziyarat, Tilawa for
     *  the Qur'an, and the sounds engine as a second opinion on the Qur'an. */
    var sounds by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var tilawa by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var second by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var autoSkip by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    var keepVoice by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** «ساهم بتسجيلاتك»: the reader agreed to send their recitals (Contribute). Off until they do. */
    var contribute by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** The random name their recitals are kept under, made when the first is sent. */
    var contributeId by Kept("", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    var strict by Kept(false, d::getBoolean, { panel.strict }) { k, v -> putBoolean(k, v) }
    var tone by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var errorTone by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** 0: like the phone, 1: light, 2: dark. */
    var look by Kept(0, d::getInt, { panel.look }) { k, v -> putInt(k, v) }
    var quizCount by Kept(10, d::getInt) { k, v -> putInt(k, v) }
    var quizLength by Kept(1, d::getInt) { k, v -> putInt(k, v) }
    /** The Qur'an test: 0 all that was completed, 1 what was chosen ([quizSurahs], surahs and ajza', a title a line); -1 not chosen yet. */
    var quizPick by Kept(-1, d::getInt) { k, v -> putInt(k, v) }
    var quizSurahs by Kept("", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    /** Kinds of questions about the narrations (HadithAsk.bit). */
    var quizAsks by Kept(7, d::getInt) { k, v -> putInt(k, v) }
    /** The narrations' opening page was passed once. */
    var hadithSeen by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }

    // The notices and the occasions (the same names as the iPhone's).
    var notifyOn by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    var notifyOccasions by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var notifyAmal by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var notifyDaily by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** Minutes after midnight. */
    var notifyDailyTime by Kept(480, d::getInt) { k, v -> putInt(k, v) }
    var notifyExtra by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** What was opened today, one a line after the date: a reminder of it is not given again. */
    var opened by Kept("", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }
    fun openedToday(): Set<String> = opened.lines().let { if (it.firstOrNull() == java.time.LocalDate.now().toString()) it.drop(1).toSet() else emptySet() }
    fun markOpened(vararg keys: String) { opened = (listOf(java.time.LocalDate.now().toString()) + (openedToday() + keys)).joinToString("\n") }
    var tourHomeDone by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    var tourReadingDone by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** The Hijri day whose lights were shown, so they show once. */
    var celebrated by Kept("", { k, def -> d.getString(k, def) ?: def }) { k, v -> putString(k, v) }

    /** Days from Umm al-Qura: the control panel's, unless the reader chose otherwise. */
    fun hijriOffset(config: com.ahmad.tasmee3.core.Config?) = hijriMode.let { if (it == "auto") config?.hijri ?: 0 else it.toIntOrNull() ?: 0 }

    private inner class Kept<T>(
        private val default: T,
        private val get: (String, T) -> T,
        private val panel: () -> T? = { null },
        private val put: SharedPreferences.Editor.(String, T) -> Unit,
    ) : ReadWriteProperty<Settings, T> {
        private var state = mutableStateOf<T?>(null)
        override fun getValue(thisRef: Settings, property: KProperty<*>): T = state.value ?: get(property.name, panel() ?: default)
        override fun setValue(thisRef: Settings, property: KProperty<*>, value: T) {
            state.value = value
            d.edit().apply { put(property.name, value) }.apply()
        }
    }
}

/** Titles corrected after people had progress saved under the old ones (renames.json). */
class Renames(context: Context) {
    private val file = runCatching { JSONObject(context.assets.open("renames.json").bufferedReader().use { it.readText() }) }.getOrNull()

    fun cat(c: String): String = file?.optJSONObject("cats")?.optString(c).orEmpty().ifEmpty { c }

    fun migrate(d: SharedPreferences) {
        val titles = file?.optJSONObject("titles") ?: return
        carry(d, titles.keys().asSequence().map { it to titles.getString(it) }.toList())
    }

    /** Progress saved under titles the texts no longer have: old to new. */
    fun carry(d: SharedPreferences, titles: List<Pair<String, String>>) {
        if (titles.isEmpty()) return
        val all = d.all
        d.edit().apply {
            for ((old, new) in titles) {
                if (all["lastTitle"] == old) putString("lastTitle", new)
                for (k in listOf("pos.", "done.", "weak.", "hard.")) {
                    val v = all[k + old] ?: continue
                    if (k + new !in all) when (v) {
                        is Int -> putInt(k + new, v)
                        is Boolean -> putBoolean(k + new, v)
                        is String -> putString(k + new, v)
                        is Set<*> -> putStringSet(k + new, v.map { it.toString() }.toSet())
                    }
                    remove(k + old)
                }
            }
            val favs = Progress.readFavs(d)
            val to = titles.toMap()
            if (favs.any { it in to }) putString(Progress.FAVS, JSONArray(favs.map { to[it] ?: it }.distinct()).toString())
        }.apply()
    }
}

/** Texts the reader added in the app. */
class UserTexts(context: Context, private val renames: Renames) {
    private val file = File(context.filesDir, "user-texts.json")

    fun load(): List<TextItem> = runCatching { Texts.parse(file.readText()) }.getOrElse {
        // Set aside, and what was agreed with the account about texts forgotten: they then come back here.
        // (The account's id and the progress agreed with it stay.)
        if (file.exists() && file.renameTo(File(file.path + ".bad"))) runCatching {
            val sync = File(file.parentFile, "sync.json")
            sync.writeText(JSONObject(sync.readText()).apply { remove("texts") }.toString())
        }
        emptyList()
    }
        .map { it.copy(cat = renames.cat(it.cat)) }

    fun save(items: List<TextItem>) {
        val a = JSONArray()
        for (t in items) a.put(JSONObject().put("cat", t.cat).put("title", t.title).put("lines", JSONArray(t.lines)))
        // Written beside and then swapped in, so a crash half-way can't lose the texts.
        val next = File(file.path + ".new")
        next.writeText(a.toString())
        next.renameTo(file)
    }

    /** What the reader deleted, kept on this phone for 30 days: when, and the text. */
    private val binFile = File(context.filesDir, "deleted-texts.json")

    fun bin(now: Long = System.currentTimeMillis()): List<Pair<Long, TextItem>> = runCatching {
        val a = JSONArray(binFile.readText())
        List(a.length()) { a.getJSONObject(it).let { o -> o.getLong("at") to Texts.parse(JSONArray().put(o).toString()).single() } }
    }.getOrDefault(emptyList()).filter { now - it.first < 30 * 86_400_000L }

    fun saveBin(items: List<Pair<Long, TextItem>>) {
        val a = JSONArray()
        for ((at, t) in items) a.put(JSONObject().put("at", at).put("cat", t.cat).put("title", t.title).put("lines", JSONArray(t.lines)))
        val next = File(binFile.path + ".new")
        next.writeText(a.toString())
        next.renameTo(binFile)
    }
}

object Texts {
    // Hidden for now at the owner's request, as on iOS; the texts stay in texts.json.
    private val hidden = setOf("دعاء الجوشن الكبير", "دعاء أبي حمزة الثمالي")

    /** Every text in the app's own file. */
    fun shipped(context: Context) = parse(context.assets.open("texts.json").bufferedReader().use { it.readText() })

    fun bundled(context: Context): List<TextItem> = shipped(context).filter { it.title !in hidden }

    /**
     * The Qur'an, from the Tanzil Project (tanzil.net), copied verbatim as its terms ask; the
     * notice is kept in quran.json. Always shown, whatever list has been published.
     */
    fun mushaf(context: Context): Mushaf? =
        runCatching {
            Mushaf(context.assets.open("mushaf.json").bufferedReader().use { it.readText() },
                runCatching { context.assets.open("mushafGlyphs.json").bufferedReader().use { it.readText() } }.getOrNull())
        }.getOrNull()

    fun quran(context: Context): List<TextItem> =
        runCatching { quranFrom(context.assets.open("quran.json").bufferedReader().use { it.readText() }) }.getOrDefault(emptyList())

    val juzNames = listOf("الأول", "الثاني", "الثالث", "الرابع", "الخامس", "السادس", "السابع", "الثامن", "التاسع", "العاشر",
        "الحادي عشر", "الثاني عشر", "الثالث عشر", "الرابع عشر", "الخامس عشر", "السادس عشر", "السابع عشر", "الثامن عشر",
        "التاسع عشر", "العشرون", "الحادي والعشرون", "الثاني والعشرون", "الثالث والعشرون", "الرابع والعشرون",
        "الخامس والعشرون", "السادس والعشرون", "السابع والعشرون", "الثامن والعشرون", "التاسع والعشرون", "الثلاثون")

    /**
     * The 114 surahs with their ayah numbers, then the thirty ajza' built from them, as
     * Catalog.quran() does on iOS. Each line is one ayah; every surah but al-Fatiha (whose
     * basmala is its first ayah) and al-Tawba (which has none) starts with its basmala on a
     * line of its own, and a basmala goes with the ayah after it.
     */
    fun quranFrom(json: String): List<TextItem> {
        val o = JSONObject(json)
        val surahs = parse(o.getJSONArray("items").toString()).mapIndexed { k, s ->
            val basmala = k != 0 && k != 8
            s.copy(marks = s.lines.indices.map { if (basmala) it else it + 1 })
        }
        val j = o.optJSONArray("juz") ?: return surahs
        val starts = List(j.length()) { val p = j.getJSONArray(it); p.getInt(0) to p.getInt(1) }
        if (surahs.isEmpty() || starts.size != juzNames.size) return surahs
        fun before(a: Pair<Int, Int>, b: Pair<Int, Int>) = a.first < b.first || (a.first == b.first && a.second < b.second)
        val parts = starts.indices.map { n ->
            val from = starts[n]
            val to = starts.getOrElse(n + 1) { surahs.size + 1 to 1 }
            val lines = mutableListOf<String>(); val marks = mutableListOf<Int>(); val heads = mutableListOf<String>()
            val shown = mutableListOf<String>(); val alt = mutableListOf<String>()
            for (s in from.first..minOf(to.first, surahs.size)) {
                val sur = surahs[s - 1]
                var first = true
                sur.lines.forEachIndexed { i, line ->
                    val m = sur.marks!![i]
                    val at = s to maxOf(m, 1)
                    if (before(at, from) || !before(at, to)) return@forEachIndexed
                    lines += line; marks += m; heads += if (first) sur.title else ""
                    sur.shown?.getOrNull(i)?.let { shown += it }
                    sur.shownAlt?.getOrNull(i)?.let { alt += it }
                    first = false
                }
            }
            TextItem(surahs[0].cat, "الجزء " + juzNames[n], lines, marks, heads, n + 1, shown.takeIf { it.size == lines.size },
                alt.takeIf { it.size == lines.size })
        }
        return surahs + parts
    }

    /** al-Sahifa al-Sajjadiyya, its 54 du'as, from Arabic Wikisource; see sahifa.json for what was
     *  done to it. Always shown, whatever list has been published. */
    fun sahifa(context: Context): List<TextItem> = items(context, "sahifa.json")

    /** The du'as and ziyarat of the Ma'sumin from Haqibat al-Mumin (hmomen.com), by its makers'
     *  leave; see haqiba.json for what was done to them. Always shown, whatever list has been published. */
    fun haqiba(context: Context): List<TextItem> = items(context, "haqiba.json")

    private fun items(context: Context, file: String): List<TextItem> = runCatching {
        parse(JSONObject(context.assets.open(file).bufferedReader().use { it.readText() }).getJSONArray("items").toString())
    }.getOrDefault(emptyList())

    fun parse(json: String): List<TextItem> {
        val a = JSONArray(json)
        return List(a.length()) { i ->
            val o = a.getJSONObject(i)
            val l = o.getJSONArray("lines")
            val sh = o.optJSONArray("shown")
            val alt = o.optJSONArray("shownAlt")
            val nt = o.optJSONArray("notes")
            val was = o.optJSONArray("was")
            TextItem(o.getString("cat"), o.getString("title"), List(l.length()) { l.getString(it) },
                shown = sh?.let { a2 -> List(a2.length()) { a2.getString(it) } },
                shownAlt = alt?.let { a2 -> List(a2.length()) { a2.getString(it) } },
                notes = nt?.let { a2 -> List(a2.length()) { a2.getString(it) } },
                was = was?.let { a2 -> List(a2.length()) { a2.getString(it) } },
                group = o.optString("group").ifEmpty { null }, src = o.optString("src").ifEmpty { null })
        }
    }
}
