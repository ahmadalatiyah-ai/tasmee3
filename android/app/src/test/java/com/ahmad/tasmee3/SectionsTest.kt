package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Sections
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.Today
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Calendar

class SectionsTest {
    private val all = Sections.parse(File("../../ios/Tasmee3/sections.json").readText())

    private fun file(name: String, array: Boolean = false): List<TextItem> {
        val t = File("../../ios/Tasmee3/$name").readText()
        return Texts.parse(if (array) t else JSONObject(t).getJSONArray("items").toString())
    }

    private val texts = file("texts.json", array = true) + file("haqiba.json") + file("sahifa.json") +
        JSONObject(File("../../ios/Tasmee3/quran.json").readText()).getJSONArray("items").let { a ->
            List(a.length()) { TextItem(a.getJSONObject(it).getString("cat"), a.getJSONObject(it).getString("title"), emptyList()) } }

    /** Every text the app comes with is in one of sections.json's sections. */
    @Test fun everyTextHasItsPlace() {
        val placed = all.flatMap { it.cats }.toSet()
        assertEquals(emptySet<String>(), texts.map { it.cat }.toSet() - placed)
        assertEquals(listOf("الأدعية", "الزيارات", "المناجاة", "الخطب", "الصحيفة السجادية", "القرآن الكريم", "الرثاء والشعر"), Sections.arrange(texts, all).map { it.name })
    }

    @Test fun maSuminUnderTheirHeadings() {
        val duas = all.first { it.name == "الأدعية" }
        val rows = Sections.rows(duas, "المعصومين عليهم السلام", texts)
        val heads = rows.filterIsInstance<Sections.Row.Head>().map { it.text }
        assertEquals("النبي الأكرم صلى الله عليه وآله", heads.first())
        assertEquals(14, heads.size)
        assertTrue(rows.filterIsInstance<Sections.Row.Head>().all { it.group })
        assertTrue(heads.all { it.startsWith("الإمام") || it.startsWith("النبي") || it.startsWith("السيدة") })
        // Under «الكل» every sub-section has a heading.
        assertEquals(duas.subs.map { it.name }, Sections.rows(duas, null, texts).filterIsInstance<Sections.Row.Head>().map { it.text }.filter { it in duas.subs.map { s -> s.name } })
        val shrines = Sections.rows(all.first { it.name == "الزيارات" }, "المراقد", texts).filterIsInstance<Sections.Row.Head>().map { it.text }
        assertTrue("مكة المكرمة" in shrines && "كربلاء المقدسة" in shrines)
    }

    /** A ziyara of the published list goes under its Ma'sum, first there; no ziyara of a Ma'sum is left in «العامة». */
    @Test fun ziyaratPlacedUnderTheirMasum() {
        val placed = Sections.place(texts, { it }, { _, t -> t }, Sections.parsePlace(File("../../ios/Tasmee3/sections.json").readText()))
        val ziyarat = all.first { it.name == "الزيارات" }
        assertEquals("المعصومين عليهم السلام", ziyarat.subs.first().name)
        val rows = Sections.rows(ziyarat, "المعصومين عليهم السلام", placed)
        val husayn = rows.indexOfFirst { it is Sections.Row.Head && it.text == "الإمام الحسين عليه السلام" }
        assertEquals("زيارة الإمام الحسين عليه السلام", (rows[husayn + 1] as Sections.Row.Text).item.title)
        assertTrue(rows.any { it is Sections.Row.Text && it.item.title == "زيارة عاشوراء" })
        val general = placed.filter { it.cat == "الزيارات العامة" }.map { it.title }
        assertEquals(listOf("زيارة أئمة البقيع عليهم السلام", "الزيارة الجامعة الكبيرة"), general)
        // The copies that were the same word for word are gone.
        assertTrue(placed.none { it.title == "زيارة النبي يوم المبعث" || it.title == "الزيارة الجوادية الأولى" })
        assertTrue(placed.any { it.cat == "الصلوات على المعصومين عليهم السلام" })
    }

    @Test fun anOtherCategoryGetsItsOwnSection() {
        val extra = texts + TextItem("أدعية جديدة", "دعاء جديد", listOf("اللهم"))
        assertEquals("أدعية جديدة", Sections.arrange(extra, all).last().name)
    }

    @Test fun todayEveryDay() {
        for (d in 0 until 7) {
            val c = Calendar.getInstance().apply { set(2026, 11, 13 + d, 10, 0) } // Sunday 13 December 2026
            val items = Today.items("all", texts, c)
            assertEquals(Today.days[d], Today.names(c).first)
            assertEquals(listOf("دعاء اليوم", "دعاء الليلة", "زيارة اليوم"), items.map { it.first })
            assertTrue(items[1].second.title.endsWith(Today.days[(d + 1) % 7].replace("الاثنين", "الإثنين")))
        }
        // Before dawn it is still the night that began the evening before.
        val early = Calendar.getInstance().apply { set(2026, 11, 16, 3, 0) } // Wednesday, 3 at night
        assertEquals("دعاء ليلة الأربعاء", Today.items("duas", texts, early)[1].second.title)
    }

    /** A build newer than the panel's list still shows what it brought. */
    @Test fun panelListGetsWhatTheBuildAdded() {
        fun sec(name: String, vararg cats: String) = Sections.Section(name, null, cats.map { Sections.Sub(it, listOf(it)) })
        val out = Sections.merged(listOf(sec("الأدعية", "العامة"), sec("الزيارات", "ز")), listOf(sec("الأدعية", "العامة", "قصار الأدعية"), sec("الرثاء والشعر", "الرثاء والشعر")))
        assertEquals(listOf("الأدعية", "الزيارات", "الرثاء والشعر"), out.map { it.name })
        assertEquals(listOf("العامة", "قصار الأدعية"), out[0].cats)
        assertEquals(listOf("ز"), out[1].cats)
    }
}
