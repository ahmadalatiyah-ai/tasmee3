package com.ahmad.tasmee3.core

import org.json.JSONObject
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.*

/**
 * Maghrib worked out on the phone: the sun 4° below the horizon (the Ja'fari convention), at the
 * city of the phone's time zone (zones.json). The same sums as ios/Tasmee3/Sun.swift.
 */
object Sun {
    private fun rad(d: Double) = d * PI / 180
    private fun sinD(d: Double) = sin(rad(d))

    /** Unix seconds of maghrib on the day whose local noon is [noon] (unix seconds); null where the sun does not go that low. */
    fun maghrib(noon: Long, lat: Double, lon: Double): Long? = event(noon, lat, lon, 4.0, false)

    /** The sun [angle]° below the horizon, going down (evening) or up (morning). */
    fun event(noon: Long, lat: Double, lon: Double, angle: Double, rising: Boolean): Long? {
        val jd = noon / 86400.0 + 2440587.5
        val j = (jd - 2451545.0 + lon / 360).roundToLong() - lon / 360
        val m = (357.5291 + 0.98560028 * j).mod(360.0)
        val c = 1.9148 * sinD(m) + 0.02 * sinD(2 * m) + 0.0003 * sinD(3 * m)
        val l = (m + c + 180 + 102.9372).mod(360.0)
        val transit = 2451545.0 + j + 0.0053 * sinD(m) - 0.0069 * sinD(2 * l)
        val sinDec = sinD(l) * sinD(23.44)
        val cosDec = cos(asin(sinDec))
        val cosW = (sinD(-angle) - sinD(lat) * sinDec) / (cos(rad(lat)) * cosDec)
        if (abs(cosW) > 1) return null
        return ((transit + (if (rising) -1 else 1) * acos(cosW) * 180 / PI / 360 - 2440587.5) * 86400).roundToLong()
    }

    /** Where the zone's city is: [lat, lon]. A zone not in the table: latitude 30, on its offset's meridian. */
    fun place(zones: JSONObject?, zone: ZoneId, noon: ZonedDateTime): Pair<Double, Double> =
        zones?.optJSONArray(zone.id)?.let { it.getDouble(0) to it.getDouble(1) }
            ?: (30.0 to noon.offset.totalSeconds / 3600.0 * 15)

    /** Unix seconds of maghrib on [day] in [zone] (18:00 where the sun does not set). */
    fun maghrib(day: LocalDate, zone: ZoneId, zones: JSONObject?): Long {
        val noon = day.atTime(12, 0).atZone(zone)
        val (lat, lon) = place(zones, zone, noon)
        return maghrib(noon.toEpochSecond(), lat, lon) ?: day.atTime(18, 0).atZone(zone).toEpochSecond()
    }

    /** The phone's zones table, set once at start; unset, a zone's city is taken at latitude 30. */
    @Volatile var zones: JSONObject? = null

    /** Unix seconds of fajr on [day] in [zone]: the sun 16° below the horizon (the Ja'fari reckoning); 4:00 where it never gets that low. */
    fun fajr(day: LocalDate, zone: ZoneId, zones: JSONObject? = this.zones): Long {
        val noon = day.atTime(12, 0).atZone(zone)
        val (lat, lon) = place(zones, zone, noon)
        return event(noon.toEpochSecond(), lat, lon, 16.0, true) ?: day.atTime(4, 0).atZone(zone).toEpochSecond()
    }

    /** The night's still on: before fajr of [now]'s day. */
    fun beforeFajr(now: ZonedDateTime) = now.toEpochSecond() < fajr(now.toLocalDate(), now.zone)

    /** The day whose occasion is on: today until maghrib, tomorrow after it. */
    fun occasionDay(now: ZonedDateTime, zones: JSONObject?): LocalDate {
        val day = now.toLocalDate()
        return if (now.toEpochSecond() < maghrib(day, now.zone, zones)) day else day.plusDays(1)
    }
}
