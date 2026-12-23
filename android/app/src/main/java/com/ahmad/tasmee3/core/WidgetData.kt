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
    /** Lines the reader has recited, to finish from memory. */
    val prompts: List<Prompt> = emptyList(),
    /** The days (as [dayNumber]) something was recited on, the last few. */
    val recited: List<Int> = emptyList(),
) {
    /**
     * [hadith]: who said it, then its text. [hijri]: «١٢ رجب». [occasion]: its title, and whether it is one of joy.
     * [maghrib]: when (in milliseconds) the next day's occasion takes the place of this one's.
     */
    class Day(val name: String, val rows: List<Pair<String, String>>, val hadith: Pair<String, String>?,
              val hijri: String = "", val occasion: Pair<String, Boolean>? = null, val maghrib: Long = Long.MAX_VALUE)
    class Last(val title: String, val pos: Int, val total: Int)
    /** A line to finish from memory: its opening words, and how many words are held back. */
    class Prompt(val title: String, val lead: String, val rest: Int)

    /** The prompt for an hour: they take turns through the day. */
    fun prompt(now: Long): Prompt? = prompts.takeIf { it.isNotEmpty() }?.let { it[Math.floorMod(now / 3_600_000L, it.size.toLong()).toInt()] }

    /** The week ending [today], oldest first: whether each day had a recital. */
    fun week(today: Int): List<Boolean> {
        // Days before the first one kept: the streak itself says which they were.
        val run = if (streakOn(today) > 0) (streakDay - streak + 1)..streakDay else IntRange.EMPTY
        return (0 until 7).map { (today - 6 + it).let { d -> d in recited || (d in run && d < (recited.minOrNull() ?: Int.MAX_VALUE)) } }
    }

    /** Days in a row on [today]; a day missed and it is none. */
    fun streakOn(today: Int) = Streak.live(streak, streakDay, today)

    fun day(today: Int): Day? = days.getOrNull(today - from)

    /** The occasion on at [now] of the day [today]: from maghrib of the eve to maghrib of its day. */
    fun occasion(today: Int, now: Long): Pair<String, Boolean>? = day(today)?.let { if (now >= it.maghrib) day(today + 1)?.occasion else it.occasion }

    fun json(): String = JSONObject().apply {
        put("from", from); put("streak", streak); put("streakDay", streakDay); put("words", words)
        put("prompts", JSONArray(prompts.map { JSONObject().put("title", it.title).put("lead", it.lead).put("rest", it.rest) }))
        put("recited", JSONArray(recited))
        last?.let { put("last", JSONObject().put("title", it.title).put("pos", it.pos).put("total", it.total)) }
        put("days", JSONArray(days.map { d ->
            JSONObject().put("name", d.name)
                .put("rows", JSONArray(d.rows.map { JSONArray(listOf(it.first, it.second)) }))
                .put("hijri", d.hijri).put("maghrib", d.maghrib)
                .apply { d.hadith?.let { put("hadith", JSONArray(listOf(it.first, it.second))) } }
                .apply { d.occasion?.let { put("occasion", it.first).put("joy", it.second) } }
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
                    Day(d.getString("name"), (0 until r.length()).map { pair(r.getJSONArray(it)) }, d.optJSONArray("hadith")?.let(::pair),
                        d.optString("hijri"), d.optString("occasion").takeIf { it.isNotEmpty() }?.let { it to d.optBoolean("joy") }, d.optLong("maghrib", Long.MAX_VALUE))
                }
            }
            WidgetData(o.getInt("from"), days, o.optJSONObject("last")?.let { Last(it.getString("title"), it.getInt("pos"), it.getInt("total")) },
                o.optInt("streak"), o.optInt("streakDay"), o.optInt("words"),
                runCatching { o.optJSONArray("prompts")?.let { a -> (0 until a.length()).map { a.getJSONObject(it) }.map { Prompt(it.getString("title"), it.getString("lead"), it.getInt("rest")) } } }.getOrNull().orEmpty(),
                o.optJSONArray("recited")?.let { a -> (0 until a.length()).map { a.getInt(it) } }.orEmpty())
        }.getOrNull()
    }
}
