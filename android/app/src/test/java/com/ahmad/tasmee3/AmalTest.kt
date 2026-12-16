package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.TextItem
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.LocalDate
import java.time.LocalDateTime

class AmalTest {
    private val all = Amal.parse(File("../../ios/Tasmee3/amal.json").readText())

    private fun file(name: String, array: Boolean = false): List<TextItem> {
        val t = File("../../ios/Tasmee3/$name").readText()
        return Texts.parse(if (array) t else JSONObject(t).getJSONArray("items").toString())
    }

    /** A text an amal opens is one the app has, so the button never leads nowhere. */
    @Test fun everyOpenedTextExists() {
        val titles = (file("texts.json", array = true) + file("haqiba.json") + file("sahifa.json")).map { it.title }.toSet()
        val opened = all.mapNotNull { it.open }
        assertTrue(opened.size > 30)
        assertEquals(emptySet<String>(), opened.toSet() - titles)
        assertTrue(all.all { it.m in 1..12 && it.n in 0..30 && it.k in setOf("night", "day", "month", "sahar") })
        assertTrue(all.filter { it.open == null }.all { it.lines.isNotEmpty() })
    }

    /** The same date as the iPhone's Umm al-Qura calendar gives. */
    @Test fun hijriDate() {
        assertEquals(Amal.HDate(1448, 7, 7), Amal.hijri(LocalDate.of(2026, 12, 16), 0))
        assertEquals(Amal.HDate(1448, 7, 8), Amal.hijri(LocalDate.of(2026, 12, 16), 1))
        // Before dawn the night is still the one that began yesterday evening.
        val early = Amal.day(all, 0, now = LocalDateTime.of(2026, 12, 16, 3, 0))
        assertEquals(Amal.HDate(1448, 7, 7), early.night)
        val evening = Amal.day(all, 0, now = LocalDateTime.of(2026, 12, 16, 20, 0))
        assertEquals(Amal.HDate(1448, 7, 8), evening.night)
    }

    /** The night of the middle of Sha'ban has its a'mal, the ziyara of al-Husayn among them. */
    @Test fun midShaban() {
        val n = all.filter { it.k == "night" && it.m == 8 && it.n == 15 }
        assertTrue(n.any { it.open?.contains("الحسين") == true })
        assertTrue(n.any { it.open == "دعاء كميل بن زياد" })
    }
}

class ConfigTest {
    @org.junit.Test fun parse() {
        val c = com.ahmad.tasmee3.core.Config.parse("""{"v":3,"at":1,"notice":{"text":"مرحبا","until":2000},"sections":[{"name":"الزيارات","subs":[{"name":"","cats":["زيارات"]}]},{"name":"الأدعية","hidden":true,"subs":[{"name":"","cats":["أدعية"]}]}]}""")!!
        org.junit.Assert.assertEquals(3, c.v)
        org.junit.Assert.assertEquals("مرحبا", c.noticeNow(now = 1000)?.text)
        org.junit.Assert.assertNull(c.noticeNow(now = 3000))
        org.junit.Assert.assertNull(c.noticeNow(now = 1000, closed = "مرحبا"))
        val texts = listOf(com.ahmad.tasmee3.core.TextItem("أدعية", "أ", emptyList()), com.ahmad.tasmee3.core.TextItem("زيارات", "ز", emptyList()))
        // A hidden section is not shown, and its category doesn't come back as a section of its own.
        org.junit.Assert.assertEquals(listOf("الزيارات"), com.ahmad.tasmee3.core.Sections.arrange(texts, c.sections!!).map { it.name })
        val bare = com.ahmad.tasmee3.core.Config.parse("""{"v":1,"notice":null}""")!!
        org.junit.Assert.assertNull(bare.sections)
        org.junit.Assert.assertNull(bare.noticeNow())
    }
}
