package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Session
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class HaqibaTest {
    private val all = Texts.parse(JSONObject(File("../../ios/Tasmee3/haqiba.json").readText()).getJSONArray("items").toString())

    /** Its categories, in lines short enough to uncover one at a time, each note beside its line. */
    @Test fun shortLinesAndNotes() {
        assertTrue(all.size > 210)
        assertEquals(setOf("أدعية المعصومين", "زيارات المعصومين", "الصلوات على المعصومين عليهم السلام", "العوذات", "زيارات المراقد",
            "قصار الأدعية", "الأحراز", "الرثاء والشعر", "الشعر الشعبي", "المناجاة"), all.map { it.cat }.toSet())
        // («(..)»: half a verse the diwan itself leaves out.)
        assertTrue(all.flatMap { it.lines }.all { AR.wordCount(it) in 1..30 || it == "(..)" })
        assertTrue(all.flatMap { it.lines }.none { l -> l.split(" ").any { it == "و" || it == "وَ" } })
        assertTrue(all.all { t -> t.notes == null || t.notes!!.size == t.lines.size })
        assertTrue(all.any { it.notes != null })
    }

    /** Progress is kept by title, so a text may not share one with another. */
    @Test fun titlesAreTheirOwn() {
        val others = Texts.parse(File("../../ios/Tasmee3/texts.json").readText()).map { it.title } +
            Texts.parse(JSONObject(File("../../ios/Tasmee3/sahifa.json").readText()).getJSONArray("items").toString()).map { it.title } +
            Texts.parse(JSONObject(File("../../ios/Tasmee3/quran.json").readText()).getJSONArray("items").toString()).map { it.title } +
            Hadiths.parse(File("../../ios/Tasmee3/hadith.json").readText()).all.map { it.title }
        assertEquals(all.size, all.map { it.title }.toSet().size)
        assertTrue(all.none { it.title in others })
    }

    /** Read right, each text is finished with every word heard and none marked wrong. */
    @Test fun readRightEachIsFinished() {
        for (t in all) {
            val s = Session().apply { load(t, null); taskStarted() }
            val said = s.words.map { AR.stripDiacritics(it.txt) }
            for (n in 1..said.size) s.feed(said.take(n), n == said.size)
            assertTrue("${t.title} ${s.pos}/${s.words.size}", s.finished)
            assertTrue(t.title, s.errs == 0 && s.missedCount == 0)
        }
    }
}
