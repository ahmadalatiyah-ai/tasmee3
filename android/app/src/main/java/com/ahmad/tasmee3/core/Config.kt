package com.ahmad.tasmee3.core

import org.json.JSONArray
import org.json.JSONObject

/**
 * What the control panel sets for the apps without a new version (published/config, written by
 * admin/admin.js): {v, at, notice: {text, until}?, sections: [Section]?, occasions: [Occasion]?, doors?, userTexts: Boolean?,
 * off: [String]?, defaults: {fontSize, showTashkeel, appearance, textFont}?}. The same as
 * ios/Tasmee3/Config.swift.
 */
/** [hijri]: days the Hijri date is moved from Umm al-Qura, set each month once the crescent is sighted. */
class Config(val v: Int, val notice: Notice?, val sections: List<Sections.Section>?, val hijri: Int = 0,
    /** The occasions of the year; null is the list the app shipped with. */
    val occasions: List<Occasion>? = null,
    /** How the panel arranged the narrations' doors; null is the app's own (hadithGroups.json). */
    val doors: Doors? = null,
    /** «نصوصي», where a reader adds texts of their own: off only when the panel says so. */
    val userTexts: Boolean = true,
    /** Features the panel switched off: "quiz", "hadith", "amal", "occasions". */
    val off: Set<String> = emptySet(),
    val defaults: Defaults = Defaults(),
    /** The lowest version that needs no update, and where to get the new one (https only). */
    val minVersion: String? = null, val updateUrl: String? = null,
    /** The narration the panel pinned for the day. */
    val hadithDay: HadithDay? = null,
    /** Tour captions the panel rewrote: step id → text. */
    val tour: Map<String, String> = emptyMap(),
    /** The app's own wording replaced: what the app says → what the panel wants said. */
    val words: Map<String, String> = emptyMap(),
    /** When the first scheduled change still to come is due (ms): the stored config is to be parsed again then. */
    val next: Long = Long.MAX_VALUE,
    /** A'mal the panel took out (by id) and those it added or rewrote. */
    val amalOff: Set<String> = emptySet(), val amalSet: List<AmalItem> = emptyList(),
    /** The «اليوم» card: its own rows hidden ("dua", "night", "ziyara"), and rows added. */
    val todayHide: Set<String> = emptySet(), val todayExtra: List<Today.Extra> = emptyList(),
    /** Theme colours by name, ARGB: dark to light; either may be null. */
    val colors: Map<String, Pair<Long?, Long?>> = emptyMap(),
    /** Reminders the panel adds. */
    val reminders: List<Reminder> = emptyList()) {
    /** [time]: minutes after midnight; [days]: 1 = Sunday, empty = daily; [open]: what a tap opens. */
    /** [time]: minutes after midnight; [after]: minutes after maghrib of the day instead (a night's du'a). */
    data class Reminder(val title: String, val body: String, val time: Int, val days: Set<Int>, val open: String?, val unread: Boolean, val after: Int? = null)
    /** [until]: milliseconds since 1970; after it the daily rotation is back. */
    data class HadithDay(val title: String, val until: Long?)
    /** What a setting is for a reader who has not chosen it; null leaves the app's own. [look]: 0 auto, 1 light, 2 dark. */
    data class Defaults(val fontSize: Int? = null, val tashkeel: Boolean? = null, val look: Int? = null, val textFont: String? = null,
                        val joined: Boolean? = null, val strict: Boolean? = null, val useHints: Boolean? = null) {
        companion object {
            fun parse(o: JSONObject?) = Defaults(
                o?.optDouble("fontSize")?.takeIf { it >= 20 && it <= 56 }?.toInt(),
                o?.opt("showTashkeel") as? Boolean,
                listOf("auto", "light", "dark").indexOf(o?.optString("appearance")).takeIf { it >= 0 },
                o?.optString("textFont")?.takeIf { it == "amiri" || it == "scheherazade" },
                o?.opt("joinLines") as? Boolean, o?.opt("strict") as? Boolean, o?.opt("useHints") as? Boolean)
        }
    }
    /** [until]: milliseconds since 1970, shown until then; null, until it is taken down. */
    data class Notice(val text: String, val until: Long?, val from: Long? = null)

    /** The message, while it lasts and unless the reader closed this one ([closed]). */
    fun noticeNow(now: Long = System.currentTimeMillis(), closed: String? = null): Notice? =
        notice?.takeIf { it.text.isNotBlank() && (it.from == null || now >= it.from) && (it.until == null || now <= it.until) && it.text != closed }

    companion object {
        /** "#RRGGBB" as opaque ARGB; anything else is null. */
        fun shade(s: String?): Long? = s?.takeIf { it.length == 7 && it[0] == '#' }?.drop(1)?.toLongOrNull(16)?.let { 0xFF000000 or it }

        private fun reminders(a: JSONArray?) = (0 until (a?.length() ?: 0)).mapNotNull { i ->
            val o = a!!.optJSONObject(i) ?: return@mapNotNull null
            val title = o.optString("title"); val time = o.optInt("time", -1); val after = o.optInt("after", -1).takeIf { it in 0..180 }
            val d = o.optJSONArray("days")
            if (title.isBlank() || (after == null && time !in 0..1439)) null
            else Reminder(title, o.optString("body"), time, (0 until (d?.length() ?: 0)).map { d!!.optInt(it) }.toSet(),
                o.optString("open").takeIf { it.isNotBlank() }, o.optBoolean("unread"), after)
        }

        private fun strings(a: JSONArray?) = (0 until (a?.length() ?: 0)).map { a!!.optString(it) }.toSet()

        /** True when version [mine] is below [min]: dotted numbers, a missing part is 0; anything else is never older. */
        fun older(mine: String, min: String): Boolean {
            fun parts(s: String): List<Int>? = s.trim().split(".").map { it.toIntOrNull()?.takeIf { n -> n >= 0 } ?: return null }
            val a = parts(mine) ?: return false
            val b = parts(min) ?: return false
            for (i in 0 until maxOf(a.size, b.size)) {
                val x = a.getOrElse(i) { 0 }
                val y = b.getOrElse(i) { 0 }
                if (x != y) return x < y
            }
            return false
        }

        /** The day's narration out of [titles]: the pinned one while it lasts and exists, else one a day in turn. */
        fun hadithOfDay(titles: List<String>, pin: HadithDay?, now: Long = System.currentTimeMillis(),
                        zone: java.util.TimeZone = java.util.TimeZone.getDefault()): String? {
            if (titles.isEmpty()) return null
            if (pin != null && (pin.until == null || now <= pin.until) && pin.title in titles) return pin.title
            return titles[Math.floorMod(Math.floorDiv(now + zone.getOffset(now), 86_400_000L), titles.size.toLong()).toInt()]
        }

        /**
         * The config as it stands at [now]: each change the panel scheduled (`later: [{from, set}]`, `from` in ms)
         * is laid over it once its time has come, in order; a null in `set` removes the key. The same as
         * `merged` in ios/Tasmee3/Config.swift.
         */
        fun parse(json: String?, now: Long = System.currentTimeMillis()): Config? = runCatching {
            val o = JSONObject(json ?: return null)
            var next = Long.MAX_VALUE
            val later = o.optJSONArray("later")
            (0 until (later?.length() ?: 0)).mapNotNull { later!!.optJSONObject(it) }
                .filter { it.opt("from") is Number && it.optJSONObject("set") != null }
                .sortedBy { it.getLong("from") }.forEach { e ->
                    val from = e.getLong("from")
                    if (from > now) { next = minOf(next, from); return@forEach }
                    val set = e.getJSONObject("set")
                    for (k in set.keys()) if (k != "v" && k != "later") { if (set.isNull(k)) o.remove(k) else o.put(k, set.get(k)) }
                }
            val n = o.optJSONObject("notice")
            Config(o.getInt("v"),
                n?.let { Notice(it.optString("text"), if (it.isNull("until") || !it.has("until")) null else it.getLong("until"), (it.opt("from") as? Number)?.toLong()) },
                if (o.has("sections") && !o.isNull("sections")) Sections.parse(o.toString()) else null,
                o.optInt("hijri", 0),
                o.optJSONArray("occasions")?.let { Occasions.parse(it) },
                runCatching { Doors.parse(o.optJSONObject("doors")) }.getOrNull(),
                o.optBoolean("userTexts", true),
                // "quiz@android" is off here only; "quiz@ios" is the iPhone's business.
                o.optJSONArray("off")?.let { a -> List(a.length()) { a.optString(it) }.filter { !it.endsWith("@ios") }.map { it.removeSuffix("@android") }.toSet() }.orEmpty(),
                Defaults.parse(o.optJSONObject("defaults")),
                o.optJSONObject("min")?.optString("android")?.takeIf { it.isNotBlank() },
                o.optJSONObject("min")?.optString("androidUrl")?.takeIf { it.startsWith("https://") },
                o.optJSONObject("hadithDay")?.let { d -> d.optString("title").takeIf { it.isNotBlank() }?.let { HadithDay(it, (d.opt("until") as? Number)?.toLong()) } },
                o.optJSONObject("tour")?.let { t -> t.keys().asSequence().associateWith { k -> t.optString(k) }.filterValues { it.isNotBlank() } }.orEmpty(),
                o.optJSONObject("words")?.let { t -> t.keys().asSequence().associateWith { k -> t.optString(k) }.filterValues { it.isNotBlank() } }.orEmpty(),
                next,
                strings(o.optJSONObject("amal")?.optJSONArray("off")), Amal.parse(o.optJSONObject("amal")?.optJSONArray("set")),
                strings(o.optJSONObject("today")?.optJSONArray("hide")),
                o.optJSONObject("today")?.optJSONArray("extra")?.let { a -> (0 until a.length()).mapNotNull { a.optJSONObject(it) }
                    .filter { it.optString("label").isNotBlank() && it.optString("title").isNotBlank() }
                    .mapNotNull { with(Amal) { runCatching { Today.Extra(it.optString("label"), it.optString("title"), it.whole("weekday"), it.whole("m"), it.whole("d")) }.getOrNull() } } }.orEmpty(),
                o.optJSONObject("colors")?.let { c -> c.keys().asSequence().associateWith { k -> c.optJSONObject(k).let { shade(it?.optString("dark")) to shade(it?.optString("light")) } } }.orEmpty(),
                reminders(o.optJSONArray("reminders")))
        }.getOrNull()
    }
}

/**
 * The doors of the narrations: [groups] gathers them under a few names for the «الأبواب» sheet, and
 * [moved] puts a narration (by its title) under another door. The same as in ios/Tasmee3/HadithView.swift.
 */
class Doors(val groups: List<Group>?, val moved: Map<String, String>) {
    class Group(val name: String, val cats: List<String>)

    companion object {
        const val OTHER = "أخرى"

        fun groups(a: JSONArray?): List<Group>? = a?.let {
            List(it.length()) { i ->
                val g = it.getJSONObject(i)
                val c = g.getJSONArray("cats")
                Group(g.getString("name"), List(c.length()) { k -> c.getString(k) })
            }
        }?.takeIf { it.isNotEmpty() }

        fun parse(o: JSONObject?): Doors? = o?.let {
            val m = it.optJSONObject("moved")
            Doors(groups(it.optJSONArray("groups")), m?.keys()?.asSequence()?.associateWith { k -> m.getString(k) }.orEmpty())
        }

        /** [groups] with only the doors there are ([cats]), and those no group names under «أخرى». */
        fun arrange(groups: List<Group>, cats: List<String>): List<Group> {
            val named = groups.flatMap { it.cats }.toSet()
            return (groups.map { g -> Group(g.name, g.cats.filter { it in cats }) } + Group(OTHER, cats.filter { it !in named }))
                .filter { it.cats.isNotEmpty() }
        }
    }
}
