package com.ahmad.tasmee3.core

import org.json.JSONArray
import org.json.JSONObject

/** Days in a row with something recited. */
object Streak {
    /** The count after reciting on [today], given the count as it stood on [last]. */
    fun next(streak: Int, last: Int, today: Int) = if (today == last) maxOf(streak, 1) else if (today == last + 1) streak + 1 else 1
    /** The count to show on [today]: it holds through the day after the last one recited on. */
    fun live(streak: Int, last: Int, today: Int) = if (today - last <= 1) streak else 0
}

/**
 * What the Home Screen widgets show. The app writes it for a week ahead each time it is used,
 * and the widgets read it: they have no texts of their own.
 */
class WidgetData(
    /** The local day (days since 1970) of `days[0]`. */
    val from: Int, val days: List<Day>, val last: Last?, val streak: Int, val streakDay: Int, val words: Int,
) {
    /** [hadith]: who said it, then its text. */
    class Day(val name: String, val rows: List<Pair<String, String>>, val hadith: Pair<String, String>?)
    class Last(val title: String, val pos: Int, val total: Int)

    fun day(today: Int): Day? = days.getOrNull(today - from)

    fun json(): String = JSONObject().apply {
        put("from", from); put("streak", streak); put("streakDay", streakDay); put("words", words)
        last?.let { put("last", JSONObject().put("title", it.title).put("pos", it.pos).put("total", it.total)) }
        put("days", JSONArray(days.map { d ->
            JSONObject().put("name", d.name)
                .put("rows", JSONArray(d.rows.map { JSONArray(listOf(it.first, it.second)) }))
                .apply { d.hadith?.let { put("hadith", JSONArray(listOf(it.first, it.second))) } }
        }))
    }.toString()

    companion object {
        /** Days since 1970 where the reader is: [zoneOffset] is that zone's distance from UTC at [now], in milliseconds. */
        fun dayNumber(now: Long, zoneOffset: Int) = Math.floorDiv(now + zoneOffset, 86_400_000L).toInt()

        fun parse(json: String?): WidgetData? = runCatching {
            val o = JSONObject(json!!)
            fun pair(a: JSONArray) = a.getString(0) to a.getString(1)
            val days = o.getJSONArray("days").let { a ->
                (0 until a.length()).map { a.getJSONObject(it) }.map { d ->
                    val r = d.getJSONArray("rows")
                    Day(d.getString("name"), (0 until r.length()).map { pair(r.getJSONArray(it)) }, d.optJSONArray("hadith")?.let(::pair))
                }
            }
            WidgetData(o.getInt("from"), days, o.optJSONObject("last")?.let { Last(it.getString("title"), it.getInt("pos"), it.getInt("total")) },
                o.optInt("streak"), o.optInt("streakDay"), o.optInt("words"))
        }.getOrNull()
    }
}
