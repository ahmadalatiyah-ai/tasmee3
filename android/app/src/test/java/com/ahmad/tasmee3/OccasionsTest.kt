package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Notices
import com.ahmad.tasmee3.core.Occasions
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime

class OccasionsTest {
    private val all = Occasions.parse(File("../../ios/Tasmee3/occasions.json").readText())

    @Test fun fileIsSound() {
        assertTrue(all.size > 20)
        assertTrue(all.all { it.m in 1..12 && it.d in 1..30 && it.kind in setOf("joy", "sorrow", "amal") && it.title.isNotBlank() })
    }

    /** The film of 13 Rajab (22 December 2026) is wanted from a week before it to its day, then goes. */
    @Test fun films() {
        fun wanted(d: Int) = "occasion-7-13.mp4" in OccasionFilms.near(all, 0, LocalDate.of(2026, 12, d))
        assertEquals(listOf(false, true, true, false), listOf(14, 15, 22, 23).map(::wanted))
    }

    /** 13 Rajab 1448 is 22 December 2026 (a birth, announced at maghrib the evening before), and the night of the 15th begins on the evening of the 23rd. */
    @Test fun plan() {
        val now = LocalDateTime.of(2026, 12, 16, 0, 0)
        val birth = LocalDate.of(2026, 12, 22)
        val joy = all.first { it.m == 7 && it.d == 13 && it.kind == "joy" }
        // The panel's reminders join them on their weekdays, and today's is not given once read.
        val r = com.ahmad.tasmee3.core.Config.Reminder("كميل", "", 1200, setOf(5), "دعاء كميل بن زياد", true)
        val own = Notices.plan(now, 10, all, Notices.Prefs(), 0, reminders = listOf(r))
        assertTrue(own.filter { it.title == "كميل" }.all { it.at.dayOfWeek == java.time.DayOfWeek.THURSDAY })
        assertTrue(own.any { it.title == "كميل" })
        // A night's du'a comes after maghrib of its eve (Thursday evening is the night of Friday), five minutes after.
        val eveR = com.ahmad.tasmee3.core.Config.Reminder("ليلة", "", 0, setOf(5), null, false, 5)
        val after = Notices.plan(now, 10, all, Notices.Prefs(), 0, reminders = listOf(eveR)).first { it.title == "ليلة" }
        assertEquals(java.time.DayOfWeek.THURSDAY, after.at.dayOfWeek)
        assertEquals(java.time.LocalTime.of(18, 5), after.at.toLocalTime())
        val eve = birth.minusDays(1)
        val two = Notices.plan(now, 10, all, Notices.Prefs(), 0)
        assertEquals(listOf(eve.atTime(8, 0), eve.atTime(18, 5)), two.filter { it.at.toLocalDate() == eve }.map { it.at })
        assertTrue(two.none { it.title == joy.title && it.at.toLocalDate() == birth })
        // With the sun's maghrib for Kuwait: a little after five on the eve.
        val kw = java.time.ZoneId.of("Asia/Kuwait")
        val sun = Notices.plan(now, 10, all, Notices.Prefs(), 0) {
            LocalDateTime.ofInstant(java.time.Instant.ofEpochSecond(com.ahmad.tasmee3.core.Sun.maghrib(it.atTime(12, 0).atZone(kw).toEpochSecond(), 29.33, 47.98)!!), kw) }
        val at = sun.first { it.title == joy.title }.at
        assertTrue(at.toLocalDate() == eve && at.toLocalTime() > java.time.LocalTime.of(17, 0) && at.toLocalTime() < java.time.LocalTime.of(17, 25))
        assertTrue(two.groupBy { it.at.toLocalDate() }.all { it.value.size <= 2 })
        // The night's a'mal are announced the afternoon before, not on the day itself.
        val night = two.filter { it.title.startsWith("الليلة ") && it.at.toLocalDate() in birth..birth.plusDays(2) }
        assertEquals(listOf(LocalDateTime.of(2026, 12, 23, 18, 5)), night.map { it.at })
        // What has passed today is not set.
        assertTrue(Notices.plan(now.withHour(12), 1, all, Notices.Prefs(), 0).isEmpty())
    }
}
