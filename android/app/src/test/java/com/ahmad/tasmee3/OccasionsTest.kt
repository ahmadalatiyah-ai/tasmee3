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

    /** 13 Rajab 1448 is 22 December 2026 (a birth), and the night of the 15th begins on the evening of the 23rd. */
    @Test fun plan() {
        val now = LocalDateTime.of(2026, 12, 16, 0, 0)
        val birth = LocalDate.of(2026, 12, 22)
        val joy = all.first { it.m == 7 && it.d == 13 && it.kind == "joy" }
        // With room for one notice only, the occasion is the one kept.
        val one = Notices.plan(now, 10, all, Notices.Prefs(max = 1), 0)
        assertEquals(listOf(joy.title), one.filter { it.at.toLocalDate() == birth }.map { it.title })
        assertEquals(10, one.size)
        val two = Notices.plan(now, 10, all, Notices.Prefs(), 0)
        assertEquals(listOf(birth.atTime(8, 0), birth.atTime(9, 0)), two.filter { it.at.toLocalDate() == birth }.map { it.at })
        assertTrue(two.groupBy { it.at.toLocalDate() }.all { it.value.size <= 2 })
        // The night's a'mal are announced the afternoon before, not on the day itself.
        val night = two.filter { it.title.startsWith("الليلة ") && it.at.toLocalDate() in birth..birth.plusDays(2) }
        assertEquals(listOf(LocalDateTime.of(2026, 12, 23, 16, 0)), night.map { it.at })
        // What has passed today is not set.
        assertTrue(Notices.plan(now.withHour(12), 1, all, Notices.Prefs(), 0).isEmpty())
    }
}
