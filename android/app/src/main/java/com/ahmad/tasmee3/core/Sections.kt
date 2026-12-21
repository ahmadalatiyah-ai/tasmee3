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

    /** sections.json's `place`: title → (cat, group), a text of the published list moved under a Ma'sum or a shrine. */
    fun parsePlace(json: String): Map<String, Pair<String, String>> = runCatching {
        val o = JSONObject(json).optJSONObject("place") ?: return emptyMap()
        o.keys().asSequence().mapNotNull { k ->
            val a = o.getJSONArray(k)
            if (a.length() == 2) k to (a.getString(0) to a.getString(1)) else null
        }.toMap()
    }.getOrDefault(emptyMap())

    /** The texts with [map] applied; a moved text goes first in its group. As Sections.place on iOS. */
    fun <T> place(items: List<T>, text: (T) -> TextItem, with: (T, TextItem) -> T, map: Map<String, Pair<String, String>>): List<T> {
        val out = mutableListOf<T>(); val moved = mutableListOf<T>()
        for (x in items) {
            val p = map[text(x).title]
            if (p != null) moved += with(x, text(x).copy(cat = p.first, group = p.second)) else out += x
        }
        val movedTitles = moved.map { text(it).title }.toSet()
        for (m in moved) {
            val t = text(m)
            val i = out.indexOfFirst { text(it).cat == t.cat && text(it).group == t.group }
            if (i >= 0) {
                var k = i
                while (k < out.size && text(out[k]).cat == t.cat && text(out[k]).group == t.group && text(out[k]).title in movedTitles) k++
                out.add(k, m)
            } else {
                val j = out.indexOfLast { text(it).cat == t.cat }
                if (j >= 0) out.add(j + 1, m) else out += m
            }
        }
        return out
    }

    /** The panel's sections, with what this build has that the panel's list doesn't know yet:
     *  a new sub-section goes under the section of its name, a new section after the others. As Sections.merged on iOS. */
    fun merged(panel: List<Section>, shipped: List<Section>): List<Section> {
        val known = panel.flatMap { it.cats }.toSet()
        val out = panel.toMutableList()
        for (s in shipped) {
            val fresh = s.subs.filter { u -> u.cats.none { it in known } }
            if (fresh.isEmpty()) continue
            val i = out.indexOfFirst { it.name == s.name }
            if (i >= 0) out[i] = out[i].copy(subs = out[i].subs + fresh) else out += s.copy(subs = fresh, hidden = false)
        }
        return out
    }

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
        /** [group]: the name of a Ma'sum, or a city, over the texts of a grouped sub-section. */
        data class Head(val text: String, val small: Boolean, val group: Boolean = false) : Row()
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
                    if (g.isNotEmpty()) out += Row.Head(g, true, group = true)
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
        val early = Sun.beforeFajr(java.time.ZonedDateTime.ofInstant(now.toInstant(), now.timeZone.toZoneId()))
        return days[w] to days[if (early) w else (w + 1) % 7]
    }

    private fun plain(s: String) = AR.stripDiacritics(s).replace('إ', 'ا').replace('أ', 'ا')

    /** The text of [cat] whose title names the day. */
    fun find(day: String, cat: String, texts: List<TextItem>): TextItem? {
        val d = " " + plain(day)
        return texts.firstOrNull { it.cat == cat && plain(it.title).endsWith(d) }
    }

    /** What the card shows for a section: a label and a text each. */
    /** A row the panel adds: on its [weekday] (1 Sunday) and Hijri [m]/[d]; one left null matches any. */
    class Extra(val label: String, val title: String, val weekday: Int?, val m: Int?, val d: Int?)

    /** [hide]: "dua", "night", "ziyara". [extra] goes on the «الكل» card, by today's weekday and Hijri date ([hm], [hd]). */
    fun items(kind: String, texts: List<TextItem>, now: Calendar = Calendar.getInstance(),
              hide: Set<String> = emptySet(), extra: List<Extra> = emptyList(), hm: Int = 0, hd: Int = 0): List<Pair<String, TextItem>> {
        val (day, night) = names(now)
        val out = mutableListOf<Pair<String, TextItem>>()
        if (kind == "duas" || kind == "all") {
            if ("dua" !in hide) find(day, "أدعية الأيام", texts)?.let { out += "دعاء اليوم" to it }
            if ("night" !in hide) find(night, "أدعية الليالي", texts)?.let { out += "دعاء الليلة" to it }
        }
        if ((kind == "ziyarat" || kind == "all") && "ziyara" !in hide) find(day, "زيارات أيام الأسبوع", texts)?.let { out += "زيارة اليوم" to it }
        if (kind == "all") {
            val w = now.get(Calendar.DAY_OF_WEEK)
            for (r in extra) if ((r.weekday ?: w) == w && (r.m ?: hm) == hm && (r.d ?: hd) == hd)
                texts.firstOrNull { it.title == r.title }?.let { out += r.label to it }
        }
        return out
    }
}
