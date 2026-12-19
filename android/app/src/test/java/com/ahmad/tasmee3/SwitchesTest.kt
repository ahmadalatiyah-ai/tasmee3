package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Config
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SwitchesTest {
    @Test fun offAndDefaultsAreRead() {
        val c = Config.parse("""{"v":1,"off":["quiz","amal"],"defaults":{"fontSize":32,"showTashkeel":false,"appearance":"dark","textFont":"scheherazade","joinLines":true,"strict":true,"useHints":false,"notifyMax":3}}""")!!
        assertEquals(setOf("quiz", "amal"), c.off)
        assertEquals(Config.Defaults(32, false, 2, "scheherazade", true, true, false, 3), c.defaults)
    }

    @Test fun badValuesAndAbsenceLeaveTheAppsOwn() {
        val c = Config.parse("""{"v":1,"defaults":{"fontSize":99,"showTashkeel":"no","appearance":"pink","textFont":"comic","other":1,"joinLines":"yes","strict":1,"useHints":0,"notifyMax":9}}""")!!
        assertEquals(Config.Defaults(), c.defaults)
        assertEquals(emptySet<String>(), c.off)
        assertEquals(Config.Defaults(), Config.parse("""{"v":2}""")!!.defaults)
    }

    @Test fun olderVersion() {
        assertTrue(Config.older("1.0", "1.1"))
        assertTrue(Config.older("1.9", "1.10"))
        assertTrue(Config.older("1", "1.0.1"))
        assertFalse(Config.older("1.0", "1.0"))
        assertFalse(Config.older("1.0.0", "1"))
        assertFalse(Config.older("2.0", "1.9"))
        assertFalse(Config.older("1.0", "abc"))
        assertFalse(Config.older("1.0-beta", "2.0"))
    }

    @Test fun offForOnePlatform() {
        val c = Config.parse("""{"v":1,"off":["quiz@android","hadith@ios","amal"]}""")!!
        assertEquals(setOf("quiz", "amal"), c.off)
    }

    @Test fun noticeFrom() {
        val c = Config.parse("""{"v":1,"notice":{"text":"x","from":1000,"until":2000}}""")!!
        assertNull(c.noticeNow(now = 999))
        assertNotNull(c.noticeNow(now = 1500))
        assertNull(c.noticeNow(now = 2001))
    }

    @Test fun hadithOfDay() {
        val t = listOf("a", "b", "c")
        val utc = java.util.TimeZone.getTimeZone("UTC")
        val day = 86_400_000L
        assertEquals("a", Config.hadithOfDay(t, null, 0, utc))
        assertEquals("b", Config.hadithOfDay(t, null, day, utc))
        assertEquals("a", Config.hadithOfDay(t, null, 3 * day + 5, utc))
        // Kuwait is a day ahead of UTC late in the evening.
        assertEquals("b", Config.hadithOfDay(t, null, day - 3_600_000, java.util.TimeZone.getTimeZone("Asia/Kuwait")))
        assertEquals("c", Config.hadithOfDay(t, Config.HadithDay("c", null), 0, utc))
        assertEquals("c", Config.hadithOfDay(t, Config.HadithDay("c", 10), 10, utc))
        assertEquals("a", Config.hadithOfDay(t, Config.HadithDay("c", 10), 11, utc))
        assertEquals("a", Config.hadithOfDay(t, Config.HadithDay("gone", null), 0, utc))
        assertNull(Config.hadithOfDay(emptyList(), null))
    }

    @Test fun minHadithDayAndTour() {
        val c = Config.parse("""{"v":1,"min":{"android":"1.2","androidUrl":"http://x","iosUrl":"https://i"},"hadithDay":{"title":"t","until":5},"tour":{"mic":"قل","row":" "}}""")!!
        assertEquals("1.2", c.minVersion)
        assertNull(c.updateUrl)
        assertEquals(Config.HadithDay("t", 5), c.hadithDay)
        assertEquals(mapOf("mic" to "قل"), c.tour)
        assertEquals("https://p", Config.parse("""{"v":1,"min":{"android":"1.2","androidUrl":"https://p"}}""")!!.updateUrl)
    }
}
