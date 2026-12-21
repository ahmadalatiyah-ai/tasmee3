package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Sun
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

class SunTest {
    private val kw = ZoneId.of("Asia/Kuwait")
    private val zones = JSONObject(File("../../ios/Tasmee3/zones.json").readText())
    private fun maghrib(day: LocalDate) = Instant.ofEpochSecond(Sun.maghrib(day.atTime(12, 0).atZone(kw).toEpochSecond(), 29.33, 47.98)!!).atZone(kw)

    @Test fun kuwaitInDecember() {
        val t = maghrib(LocalDate.of(2026, 12, 20))
        println("Kuwait maghrib 2026-12-20: ${t.toLocalTime()}")
        assertEquals(LocalDate.of(2026, 12, 20), t.toLocalDate())
        assertTrue(t.hour == 17 && t.minute in 0..20)
    }

    /** Kuwait in December: fajr (16°) is a little before 5:15, and a time between it and the next maghrib belongs to the day, not the night before. */
    @Test fun fajrKuwait() {
        val d = LocalDate.of(2026, 12, 20)
        val f = Instant.ofEpochSecond(Sun.fajr(d, kw, zones)).atZone(kw)
        println("Kuwait fajr 2026-12-20: ${f.toLocalTime()}")
        assertEquals(d, f.toLocalDate())
        assertTrue(f.hour == 5 && f.minute in 0..30 || f.hour == 4 && f.minute >= 50)
    }

    @Test fun noSunsetAtThePole() = assertNull(Sun.maghrib(LocalDate.of(2026, 6, 21).atTime(12, 0).atZone(kw).toEpochSecond(), 80.0, 47.98))

    /** The occasion of the 22nd runs from maghrib on the 21st to maghrib on the 22nd. */
    @Test fun fromMaghribToMaghrib() {
        val eve = maghrib(LocalDate.of(2026, 12, 21)); val day = maghrib(LocalDate.of(2026, 12, 22)); val d = LocalDate.of(2026, 12, 22)
        assertTrue(Sun.occasionDay(eve.minusMinutes(1), zones) != d)
        assertEquals(d, Sun.occasionDay(eve.plusMinutes(1), zones))
        assertEquals(d, Sun.occasionDay(day.minusMinutes(1), zones))
        assertTrue(Sun.occasionDay(day.plusMinutes(1), zones) != d)
    }

    @Test fun unknownZoneFallsBack() {
        val z = ZoneId.of("+03:00")
        val (lat, lon) = Sun.place(zones, z, LocalDate.of(2026, 12, 20).atTime(12, 0).atZone(z))
        assertEquals(30.0, lat, 0.0); assertEquals(45.0, lon, 0.0)
    }
}
