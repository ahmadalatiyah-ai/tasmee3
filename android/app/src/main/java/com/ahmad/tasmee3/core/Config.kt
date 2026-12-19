package com.ahmad.tasmee3.core

import org.json.JSONArray
import org.json.JSONObject

/**
 * What the control panel sets for the apps without a new version (published/config, written by
 * admin/admin.js): {v, at, notice: {text, until}?, sections: [Section]?, occasions: [Occasion]?, doors?, userTexts: Boolean?}. The same as
 * ios/Tasmee3/Config.swift.
 */
/** [hijri]: days the Hijri date is moved from Umm al-Qura, set each month once the crescent is sighted. */
class Config(val v: Int, val notice: Notice?, val sections: List<Sections.Section>?, val hijri: Int = 0,
    /** The occasions of the year; null is the list the app shipped with. */
    val occasions: List<Occasion>? = null,
    /** How the panel arranged the narrations' doors; null is the app's own (hadithGroups.json). */
    val doors: Doors? = null,
    /** «نصوصي», where a reader adds texts of their own: off only when the panel says so. */
    val userTexts: Boolean = true) {
    /** [until]: milliseconds since 1970, shown until then; null, until it is taken down. */
    data class Notice(val text: String, val until: Long?)

    /** The message, while it lasts and unless the reader closed this one ([closed]). */
    fun noticeNow(now: Long = System.currentTimeMillis(), closed: String? = null): Notice? =
        notice?.takeIf { it.text.isNotBlank() && (it.until == null || now <= it.until) && it.text != closed }

    companion object {
        fun parse(json: String?): Config? = runCatching {
            val o = JSONObject(json ?: return null)
            val n = o.optJSONObject("notice")
            Config(o.getInt("v"),
                n?.let { Notice(it.optString("text"), if (it.isNull("until") || !it.has("until")) null else it.getLong("until")) },
                if (o.has("sections") && !o.isNull("sections")) Sections.parse(json) else null,
                o.optInt("hijri", 0),
                o.optJSONArray("occasions")?.let { Occasions.parse(it) },
                runCatching { Doors.parse(o.optJSONObject("doors")) }.getOrNull(),
                o.optBoolean("userTexts", true))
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
