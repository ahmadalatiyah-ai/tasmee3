package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Session
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class QuranTest {
    private val file = JSONObject(File("../../ios/Tasmee3/quran.json").readText())
    private val all = Texts.parse(file.getJSONArray("items").toString())

    /** The whole Qur'an, with Tanzil's notice kept, as its terms ask. Every surah but the first and
     *  ninth has the basmala as a line of its own. */
    @Test fun wholeWithItsNotice() {
        assertEquals(114, all.size)
        assertEquals(6236 + 112, all.sumOf { it.lines.size })
        assertTrue(file.getJSONArray("notice").toString().contains("Tanzil Project"))
    }

    /** Progress is kept by title, so a surah may not share one with another text. */
    @Test fun titlesAreTheirOwn() {
        val others = Texts.parse(File("../../ios/Tasmee3/texts.json").readText()).map { it.title } +
            Hadiths.parse(File("../../ios/Tasmee3/hadith.json").readText()).all.map { it.title }
        assertEquals(all.size, all.map { it.title }.toSet().size)
        assertTrue(all.none { it.title in others })
    }

    private val built = Texts.quranFrom(File("../../ios/Tasmee3/quran.json").readText())
    private val parts = built.filter { it.part > 0 }

    /** Every ayah has its number, counting from 1 in each surah; a basmala line has none. */
    @Test fun ayahNumbers() {
        val surahs = built.filter { it.part == 0 }
        assertEquals(114, surahs.size)
        surahs.forEachIndexed { k, s ->
            val m = s.marks!!
            val first = if (k == 0 || k == 8) 1 else 0
            assertEquals(s.title, (first until first + m.size).toList(), m)
        }
        assertEquals(6236, surahs.sumOf { s -> s.marks!!.count { it > 0 } })
    }

    /** The thirty ajza' hold the whole Qur'an once, in order, each starting where it should. */
    @Test fun thirtyAjzaa() {
        assertEquals(30, parts.size)
        assertEquals((1..30).toList(), parts.map { it.part })
        assertEquals(all.flatMap { it.lines }, parts.flatMap { it.lines })
        assertEquals("الجزء الثلاثون", parts.last().title)
        assertEquals(listOf("سورة الفاتحة", "سورة البقرة"), parts[0].heads!!.filter { it.isNotEmpty() })
        assertEquals("سورة البقرة" to 142, parts[1].heads!![0] to parts[1].marks!![0])
        assertEquals("سورة النبأ" to 0, parts[29].heads!![0] to parts[29].marks!![0])
        assertEquals(37, parts[29].heads!!.count { it.isNotEmpty() })
        val others = all.map { it.title } + Texts.parse(File("../../ios/Tasmee3/texts.json").readText()).map { it.title }
        assertTrue(parts.none { it.title in others })
        for (t in parts) {
            val s = Session().apply { load(t, null); taskStarted() }
            val said = s.words.map { AR.stripDiacritics(it.txt) }
            for (n in 1..said.size) s.feed(said.take(n), n == said.size)
            assertTrue(t.title, s.finished && s.errs == 0 && s.missedCount == 0)
        }
    }

    /** Every word has its Uthmani form on screen, or is written together with the word before
     *  it («يَـٰٓأَيُّهَا»); none falls back to the plain script. */
    @Test fun uthmaniForEveryWord() {
        var glued = 0
        for (t in built) {
            val words = Session.wordsOf(t)
            assertTrue(t.title, words.all { it.shown.isNotEmpty() || it.glue })
            assertTrue(t.title, words.all { it.glue || it.shownAlt.isNotEmpty() })
            assertTrue(t.title, words.firstOrNull()?.glue != true)
            glued += words.count { it.glue }
        }
        assertEquals(2 * 368, glued)
        // On screen, the Complex's text with its own sukun (ۡ); for Amiri, Tanzil's.
        val fatiha = Session.wordsOf(built.first { it.title == "سورة الفاتحة" })
        assertEquals("بِسۡمِ", fatiha[0].shown)
        assertEquals("بِسْمِ", fatiha[0].shownAlt)   // each glued word once in its surah and once in its juz'
        assertTrue(file.getString("notice_uthmani").contains("Tanzil Quran Text (Uthmani"))
    }

    /** Read right, each surah is finished with every word heard, in the strict way too. */
    @Test fun readRightEachIsFinished() {
        for (strict in listOf(false, true)) for (t in all) {
            val s = Session().apply { this.strict = strict; load(t, null); taskStarted() }
            val said = s.words.map { AR.stripDiacritics(it.txt) }
            for (n in 1..said.size) s.feed(said.take(n), n == said.size)
            assertTrue("${t.title} $strict ${s.pos}/${s.words.size}", s.finished)
            assertTrue(t.title, s.errs == 0 && s.missedCount == 0)
        }
    }
}
