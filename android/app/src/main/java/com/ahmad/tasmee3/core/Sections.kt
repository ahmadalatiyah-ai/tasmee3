package com.ahmad.tasmee3.core

import org.json.JSONObject
import java.util.Calendar

/**
 * The home screen's sections and the sub-sections under each, from sections.json. A text's
 * `cat` places it; a category in no section gets a section of its own after them.
 * Must do what ios/Tasmee3/Sections.swift does.
 */
object Sections {
    data class Sub(val name: String, val cats: List<String>, val grouped: Boolean = false)
    /** [hidden]: set from the control panel; not shown, nor its categories as sections of their own. */
    data class Section(val name: String, val today: String?, val subs: List<Sub>, val hidden: Boolean = false) {
        val cats get() = subs.flatMap { it.cats }
    }

    fun parse(json: String): List<Section> = runCatching {
        val a = JSONObject(json).getJSONArray("sections")
        List(a.length()) { i ->
            val s = a.getJSONObject(i)
            val subs = s.getJSONArray("subs")
            Section(s.getString("name"), s.optString("today").ifEmpty { null }, List(subs.length()) { j ->
                val u = subs.getJSONObject(j)
                val c = u.getJSONArray("cats")
                Sub(u.getString("name"), List(c.length()) { c.getString(it) }, u.optBoolean("grouped"))
            }, s.optBoolean("hidden"))
        }
    }.getOrDefault(emptyList())

    /** The sections that have texts, with only their sub-sections that have texts, then a
     *  section for each other category, in the order the texts come. */
    fun arrange(texts: List<TextItem>, all: List<Section>): List<Section> {
        val have = texts.map { it.cat }.toSet()
        val out = all.filter { !it.hidden }.mapNotNull { s ->
            val subs = s.subs.filter { u -> u.cats.any { it in have } }
            if (subs.isEmpty()) null else s.copy(subs = subs)
        }.toMutableList()
        val placed = all.flatMap { it.cats }.toSet()
        texts.map { it.cat }.distinct().filter { it !in placed }.forEach { out += Section(it, null, listOf(Sub("", listOf(it)))) }
        return out
    }

    /** A heading or a text, as the home list shows them. */
    sealed class Row {
        data class Head(val text: String, val small: Boolean) : Row()
        data class Text(val item: TextItem) : Row()
    }

    /** The rows of a section: under «الكل» (sub null) each sub-section under its own heading,
     *  and a grouped sub-section under a heading for each group. */
    fun rows(section: Section, sub: String?, texts: List<TextItem>): List<Row> {
        val subs = section.subs.filter { sub == null || it.name == sub }
        val headed = sub == null && subs.size > 1
        val out = mutableListOf<Row>()
        for (s in subs) {
            val mine = texts.filter { it.cat in s.cats }
            if (mine.isEmpty()) continue
            if (headed) out += Row.Head(s.name, false)
            if (s.grouped) {
                for ((g, list) in mine.groupBy { it.group.orEmpty() }) {
                    if (g.isNotEmpty()) out += Row.Head(g, true)
                    out += list.map { Row.Text(it) }
                }
            } else out += mine.map { Row.Text(it) }
        }
        return out
    }
}

/** The «اليوم» card: the du'a of the day and of tonight, and the ziyara of the day, by weekday. */
object Today {
    /** Calendar weekday 1 is Sunday. */
    val days = listOf("الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت")

    /** The name of the day, and of the night that is coming (or that it still is, before dawn). */
    fun names(now: Calendar = Calendar.getInstance()): Pair<String, String> {
        val w = now.get(Calendar.DAY_OF_WEEK) - 1
        val early = now.get(Calendar.HOUR_OF_DAY) < 4
        return days[w] to days[if (early) w else (w + 1) % 7]
    }

    private fun plain(s: String) = AR.stripDiacritics(s).replace('إ', 'ا').replace('أ', 'ا')

    /** The text of [cat] whose title names the day. */
    fun find(day: String, cat: String, texts: List<TextItem>): TextItem? {
        val d = " " + plain(day)
        return texts.firstOrNull { it.cat == cat && plain(it.title).endsWith(d) }
    }

    /** What the card shows for a section: a label and a text each. */
    fun items(kind: String, texts: List<TextItem>, now: Calendar = Calendar.getInstance()): List<Pair<String, TextItem>> {
        val (day, night) = names(now)
        val out = mutableListOf<Pair<String, TextItem>>()
        if (kind == "duas" || kind == "all") {
            find(day, "أدعية الأيام", texts)?.let { out += "دعاء اليوم" to it }
            find(night, "أدعية الليالي", texts)?.let { out += "دعاء الليلة" to it }
        }
        if (kind == "ziyarat" || kind == "all") find(day, "زيارات أيام الأسبوع", texts)?.let { out += "زيارة اليوم" to it }
        return out
    }
}
