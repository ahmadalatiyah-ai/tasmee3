package com.ahmad.tasmee3.core

import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.chrono.HijrahDate
import java.time.temporal.ChronoField

/**
 * One of the a'mal of the Hijri months (amal.json). Most are done, not recited: they get a tick. One whose text is in the app
 * ([open]) opens there to be recited.
 */
data class AmalItem(val m: Int, val n: Int, val k: String, val title: String, val lines: List<String>, val open: String?) {
    /** What the panel names it by. */
    val id get() = "$m|$n|$k|$title"
}

object Amal {
    val months = listOf("محرم", "صفر", "ربيع الأول", "ربيع الآخر", "جمادى الأولى", "جمادى الآخرة",
        "رجب", "شعبان", "شهر رمضان", "شوال", "ذو القعدة", "ذو الحجة")

    /** The whole number at [k], null when it is not there. 1.5 or "x" throws, so the item it is in is left out. */
    fun JSONObject.whole(k: String): Int? = if (isNull(k)) null else (opt(k) as? Number)?.takeIf { it.toDouble() == it.toInt().toDouble() }?.toInt() ?: error(k)

    fun parse(json: String): List<AmalItem> = parse(runCatching { JSONObject(json).getJSONArray("items") }.getOrNull())

    /** One the panel wrote badly is left out, not the whole list. */
    fun parse(a: org.json.JSONArray?): List<AmalItem> = (0 until (a?.length() ?: 0)).mapNotNull { i ->
        runCatching {
            val o = a!!.getJSONObject(i)
            val ls = o.optJSONArray("lines")
            AmalItem(o.whole("m")!!, o.whole("n")!!, o.getString("k"), o.getString("title"),
                if (ls == null) emptyList() else (0 until ls.length()).map { ls.getString(it) },
                o.optString("open").ifEmpty { null })
        }.getOrNull()
    }

    /** The app's own, less what the panel took out ([off], by id), with what it added or rewrote ([set]). */
    fun merged(shipped: List<AmalItem>, off: Set<String>, set: List<AmalItem>) =
        if (off.isEmpty() && set.isEmpty()) shipped else shipped.filter { it.id !in off } + set

    data class HDate(val y: Int, val m: Int, val d: Int) {
        val text get() = "${arNum(d)} ${months[m - 1]}"
        val key get() = "$y-$m-$d"
    }

    /** The Hijri date (Umm al-Qura, as Java's Hijrah calendar is), moved by the reader's correction. */
    fun hijri(date: LocalDate, offset: Int): HDate {
        val h = HijrahDate.from(date.plusDays(offset.toLong()))
        return HDate(h.get(ChronoField.YEAR), h.get(ChronoField.MONTH_OF_YEAR), h.get(ChronoField.DAY_OF_MONTH))
    }

    /** How many days from [today] a Hijri date is. */
    fun shift(to: HDate, offset: Int, today: LocalDate = LocalDate.now()): Int = runCatching {
        val g = LocalDate.from(HijrahDate.of(to.y, to.m, to.d)).minusDays(offset.toLong())
        java.time.temporal.ChronoUnit.DAYS.between(today, g).toInt()
    }.getOrDefault(0)

    /** The days of a Hijri month: 29 or 30. */
    fun length(y: Int, m: Int): Int = runCatching { HijrahDate.of(y, m, 1).lengthOfMonth() }.getOrDefault(30)

    /** Whether a day (or the night before it) has a'mal of its own. */
    fun hasItems(all: List<AmalItem>, m: Int, d: Int) = all.any { it.m == m && it.n == d && (it.k == "day" || it.k == "night") }

    /** The ticks' keys of a month's own days and nights, up to day [through]. As Amal.monthKeys on iOS. */
    fun monthKeys(all: List<AmalItem>, y: Int, m: Int, through: Int): List<String> = (1..maxOf(1, through)).flatMap { d ->
        listOf("night", "day").flatMap { k -> all.filter { it.k == k && it.m == m && it.n == d }.indices.map { "${HDate(y, m, d).key}|$k|$it" } }
    }

    class Day(val day: HDate, val night: HDate, val nightItems: List<AmalItem>, val dayItems: List<AmalItem>,
              val monthItems: List<AmalItem>, val sahar: List<AmalItem>) {
        val isEmpty get() = nightItems.isEmpty() && dayItems.isEmpty() && monthItems.isEmpty() && sahar.isEmpty()
        val count get() = nightItems.size + dayItems.size
    }

    /**
     * A day's a'mal, [shift] days from today, as the «اليوم» card names them: that day, and the
     * night after it (which, in the Hijri reckoning, belongs to the next day); before dawn, the night still on.
     */
    fun day(all: List<AmalItem>, offset: Int, shift: Int = 0, now: LocalDateTime = LocalDateTime.now()): Day {
        val base = now.toLocalDate().plusDays(shift.toLong())
        val d = hijri(base, offset)
        val n = hijri(if (Sun.beforeFajr(now.atZone(java.time.ZoneId.systemDefault()))) base else base.plusDays(1), offset)
        return Day(d, n,
            all.filter { it.k == "night" && it.m == n.m && it.n == n.d },
            all.filter { it.k == "day" && it.m == d.m && it.n == d.d },
            all.filter { it.k == "month" && it.m == d.m },
            all.filter { it.k == "sahar" && it.m == d.m })
    }
}
