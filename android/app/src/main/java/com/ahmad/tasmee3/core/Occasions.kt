package com.ahmad.tasmee3.core

import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalDateTime

/**
 * A day of the Hijri year (occasions.json, or the control panel's list): `joy` and `sorrow` show a
 * card on the home screen and send a notice that morning; `amal` is a night of a'mal, announced
 * the afternoon before. The same as ios/Tasmee3/Occasions.swift.
 */
/** [art]: a picture for its pop-up (https), from the panel. */
data class Occasion(val m: Int, val d: Int, val kind: String, val title: String, val body: String, val art: String? = null)

object Occasions {
    /** The shipped file: {items: [...]}. */
    fun parse(json: String): List<Occasion> = runCatching { parse(JSONObject(json).getJSONArray("items")) }.getOrDefault(emptyList())

    fun parse(a: JSONArray): List<Occasion> = List(a.length()) { i ->
        val o = a.getJSONObject(i)
        Occasion(o.getInt("m"), o.getInt("d"), o.getString("kind"), o.getString("title"), o.optString("body"), o.optString("art").takeIf { it.startsWith("https://") })
    }
}

/** What the phone is asked to remind of, worked out from the dates alone: no server. */
object Notices {
    /** [dailyTime]: minutes after midnight. [max]: the most notices in one day. */
    data class Prefs(val occasions: Boolean = true, val amal: Boolean = true, val daily: Boolean = true, val dailyTime: Int = 480, val max: Int = 2)
    data class Planned(val at: LocalDateTime, val title: String, val body: String)

    /**
     * The coming notices, soonest first. On a full day the occasion comes before the night's a'mal, and the daily reminder last.
     * An occasion is announced when it begins: at [maghrib] of the day before it.
     */
    fun plan(now: LocalDateTime, days: Int = 40, all: List<Occasion>, prefs: Prefs, offset: Int,
             maghrib: (LocalDate) -> LocalDateTime = { it.atTime(18, 0) }): List<Planned> {
        val out = mutableListOf<Planned>()
        for (i in 0 until days) {
            val day = now.toLocalDate().plusDays(i.toLong())
            val h = Amal.hijri(day, offset)
            // The night belongs to the Hijri day that follows it.
            val n = Amal.hijri(day.plusDays(1), offset)
            fun at(min: Int) = day.atTime(min / 60, min % 60)
            val list = mutableListOf<Planned>()
            if (prefs.occasions) for (o in all) if (o.kind != "amal" && o.m == n.m && o.d == n.d) list += Planned(maghrib(day), o.title, o.body)
            if (prefs.amal) for (o in all) if (o.kind == "amal" && o.m == n.m && o.d == n.d) list += Planned(at(16 * 60), "الليلة " + o.title, o.body)
            if (prefs.daily) list += Planned(at(prefs.dailyTime), "دعاء يوم ${Today.days[day.dayOfWeek.value % 7]}", "اقرأه اليوم من حفظك، ولو مقطعاً منه.")
            out += list.take(maxOf(0, prefs.max)).filter { it.at > now }
        }
        return out.sortedBy { it.at }.take(60)
    }
}
