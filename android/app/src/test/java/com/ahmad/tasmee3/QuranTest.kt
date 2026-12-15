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
