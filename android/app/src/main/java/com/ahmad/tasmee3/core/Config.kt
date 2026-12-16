package com.ahmad.tasmee3.core

import org.json.JSONObject

/**
 * What the control panel sets for the apps without a new version (published/config, written by
 * admin/admin.js): {v, at, notice: {text, until}?, sections: [Section]?}. The same as
 * ios/Tasmee3/Config.swift.
 */
class Config(val v: Int, val notice: Notice?, val sections: List<Sections.Section>?) {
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
                if (o.has("sections") && !o.isNull("sections")) Sections.parse(json) else null)
        }.getOrNull()
    }
}
