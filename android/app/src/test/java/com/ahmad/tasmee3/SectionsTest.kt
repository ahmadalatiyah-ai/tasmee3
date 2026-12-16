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
        assertEquals(listOf("الأدعية", "الزيارات", "المناجاة", "الخطب", "الصحيفة السجادية", "القرآن الكريم"), Sections.arrange(texts, all).map { it.name })
    }

    @Test fun maSuminUnderTheirHeadings() {
        val duas = all.first { it.name == "الأدعية" }
        val rows = Sections.rows(duas, "المعصومين", texts)
        val heads = rows.filterIsInstance<Sections.Row.Head>().map { it.text }
        assertEquals("النبي الأكرم صلى الله عليه وآله", heads.first())
        assertEquals(14, heads.size)
        assertTrue(heads.all { it.startsWith("الإمام") || it.startsWith("النبي") || it.startsWith("السيدة") })
        // Under «الكل» every sub-section has a heading.
        assertEquals(duas.subs.map { it.name }, Sections.rows(duas, null, texts).filterIsInstance<Sections.Row.Head>().map { it.text }.filter { it in duas.subs.map { s -> s.name } })
        val shrines = Sections.rows(all.first { it.name == "الزيارات" }, "المراقد", texts).filterIsInstance<Sections.Row.Head>().map { it.text }
        assertTrue("مكة المكرمة" in shrines && "كربلاء المقدسة" in shrines)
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
}
