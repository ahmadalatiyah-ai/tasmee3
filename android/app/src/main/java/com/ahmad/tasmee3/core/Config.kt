package com.ahmad.tasmee3.core

import org.json.JSONObject

/**
 * What the control panel sets for the apps without a new version (published/config, written by
 * admin/admin.js): {v, at, notice: {text, until}?, sections: [Section]?, occasions: [Occasion]?}. The same as
 * ios/Tasmee3/Config.swift.
 */
/** [hijri]: days the Hijri date is moved from Umm al-Qura, set each month once the crescent is sighted. */
class Config(val v: Int, val notice: Notice?, val sections: List<Sections.Section>?, val hijri: Int = 0,
    /** The occasions of the year; null is the list the app shipped with. */
    val occasions: List<Occasion>? = null) {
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
                o.optJSONArray("occasions")?.let { Occasions.parse(it) })
        }.getOrNull()
    }
}
