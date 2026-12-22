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
        assertEquals(Config.Defaults(32, false, 2, "scheherazade", true, true, false), c.defaults)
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

    @Test fun wordingOfThePanel() {
        val w = Config.parse("""{"v":1,"words":{"الإعدادات":"الضبط","تم":"  "}}""")!!.words
        assertEquals("الضبط", worded("الإعدادات", w))
        assertEquals("تم", worded("تم", w))
        assertEquals("غير مذكور", worded("غير مذكور", w))
    }

    @Test fun scheduledChangesApplyWhenDue() {
        val json = """{"v":1,"hijri":0,"notice":{"text":"a"},"later":[{"from":900,"set":{"hijri":2}},{"from":100,"set":{"hijri":1,"notice":null,"v":9}}]}"""
        val c = Config.parse(json, now = 500)!!
        assertEquals(1, c.hijri); assertEquals(null, c.notice); assertEquals(1, c.v); assertEquals(900L, c.next)
        val late = Config.parse(json, now = 900)!!
        assertEquals(2, late.hijri); assertEquals(Long.MAX_VALUE, late.next)
        assertEquals(0, Config.parse(json, now = 50)!!.hijri)
    }

    @org.junit.Test fun panelAmalTodayColours() {
        val c = com.ahmad.tasmee3.core.Config.parse("""{"v":1,
            "amal":{"off":["7|13|day|أ"],"set":[{"m":7,"n":13,"k":"day","title":"ج"},{"bad":1}]},
            "today":{"hide":["night"],"extra":[{"label":"ل","title":"نص","weekday":1},{"label":"ه","title":"نص","m":7,"d":13},{"label":"غ","title":"غائب"},{"label":"","title":"نص"}]},
            "colors":{"teal":{"light":"#112233","dark":"oops"},"gold":{"dark":"#FFFFFF"}}}""")!!
        fun a(t: String) = com.ahmad.tasmee3.core.AmalItem(7, 13, "day", t, emptyList(), null)
        val all = com.ahmad.tasmee3.core.Amal.merged(listOf(a("أ"), a("ب")), c.amalOff, c.amalSet)
        org.junit.Assert.assertEquals(listOf("ب", "ج"), all.map { it.title })
        org.junit.Assert.assertEquals(0xFF112233 to null, c.colors["teal"]!!.let { it.second to it.first })
        org.junit.Assert.assertEquals(0xFFFFFFFF, c.colors["gold"]!!.first)
        org.junit.Assert.assertNull(com.ahmad.tasmee3.core.Config.shade("#12345"))
        val texts = listOf(com.ahmad.tasmee3.core.TextItem("أدعية الليالي", "دعاء ليلة الاثنين", emptyList()), com.ahmad.tasmee3.core.TextItem("x", "نص", emptyList()))
        // 2026-12-20 is a Sunday.
        val sun = java.util.Calendar.getInstance().apply { set(2026, 11, 20, 12, 0) }
        fun rows(hm: Int, hd: Int, kind: String = "all", cal: java.util.Calendar = sun) =
            com.ahmad.tasmee3.core.Today.items(kind, texts, cal, c.todayHide, c.todayExtra, hm, hd).map { it.first }
        org.junit.Assert.assertEquals(listOf("ل", "ه"), rows(7, 13))
        org.junit.Assert.assertEquals(listOf("ل"), rows(7, 14))
        org.junit.Assert.assertEquals(emptyList<String>(), rows(7, 14, "duas"))
        val mon = java.util.Calendar.getInstance().apply { set(2026, 11, 21, 12, 0) }
        org.junit.Assert.assertEquals(listOf("ه"), rows(7, 13, cal = mon))
        org.junit.Assert.assertEquals(listOf("دعاء الليلة"), com.ahmad.tasmee3.core.Today.items("all", texts, sun).map { it.first })
    }

    @org.junit.Test fun aNumberThatIsNotWholeDropsOnlyItsItem() {
        val c = com.ahmad.tasmee3.core.Config.parse("""{"v":1,
            "amal":{"set":[{"m":7,"n":1.5,"k":"day","title":"أ"},{"m":7,"n":13,"k":"day","title":"ب"},{"m":"x","n":1,"k":"day","title":"ج"}]},
            "today":{"extra":[{"label":"ل","title":"أ","weekday":1.5},{"label":"ل","title":"ب","d":"x"},{"label":"ل","title":"ج","weekday":2.0},{"label":"ل","title":"د"}]}}""")!!
        org.junit.Assert.assertEquals(listOf("ب"), c.amalSet.map { it.title })
        org.junit.Assert.assertEquals(listOf("ج" to 2, "د" to null), c.todayExtra.map { it.title to it.weekday })
    }

    @org.junit.Test fun daysInARowAndWhatTheWidgetsRead() {
        val s = com.ahmad.tasmee3.core.Streak
        org.junit.Assert.assertEquals(listOf(4, 3, 1, 1), listOf(s.next(3, 9, 10), s.next(3, 9, 9), s.next(3, 9, 12), s.next(0, 0, 9)))
        org.junit.Assert.assertEquals(listOf(3, 3, 0), listOf(s.live(3, 9, 9), s.live(3, 9, 10), s.live(3, 9, 11)))
        val w = com.ahmad.tasmee3.core.WidgetData
        // 2026-12-20 00:30 in Kuwait (UTC+3) is still the 19th in UTC.
        val utc = java.util.Calendar.getInstance(java.util.TimeZone.getTimeZone("UTC")).apply { set(2026, 11, 19, 21, 30) }.timeInMillis
        org.junit.Assert.assertEquals(w.dayNumber(utc, 0) + 1, w.dayNumber(utc, 3 * 3600_000))
        val d = w.parse(com.ahmad.tasmee3.core.WidgetData(100, listOf(com.ahmad.tasmee3.core.WidgetData.Day("الأحد", listOf("دعاء اليوم" to "دعاء يوم الأحد"), "الإمام" to "نص"), com.ahmad.tasmee3.core.WidgetData.Day("الاثنين", emptyList(), null)),
            com.ahmad.tasmee3.core.WidgetData.Last("دعاء كميل", 5, 9), 2, 100, 40).json())!!
        org.junit.Assert.assertEquals("دعاء يوم الأحد", d.day(100)!!.rows[0].second)
        org.junit.Assert.assertEquals("نص", d.day(100)!!.hadith!!.second)
        org.junit.Assert.assertNull(d.day(101)!!.hadith)
        org.junit.Assert.assertNull(d.day(102))
        // An occasion is on from maghrib of its eve to its own maghrib.
        val o = w.parse(com.ahmad.tasmee3.core.WidgetData(100, listOf(com.ahmad.tasmee3.core.WidgetData.Day("الأحد", emptyList(), null, "٢ جمادى الآخرة", null, 1000),
            com.ahmad.tasmee3.core.WidgetData.Day("الاثنين", emptyList(), null, "٣ جمادى الآخرة", "شهادة" to false, 2000), com.ahmad.tasmee3.core.WidgetData.Day("الثلاثاء", emptyList(), null, "٤ جمادى الآخرة", null, 3000)), null, 0, 0, 0).json())!!
        org.junit.Assert.assertEquals(listOf(null, "شهادة" to false, "شهادة" to false, null), listOf(o.occasion(100, 999), o.occasion(100, 1000), o.occasion(101, 1999), o.occasion(101, 2000)))
        org.junit.Assert.assertEquals(listOf(5, 9, 2, 40), listOf(d.last!!.pos, d.last!!.total, d.streak, d.words))
        org.junit.Assert.assertNull(w.parse("x"))
    }
}
