package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Session
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class HadithTest {
    /** With the archive (admin/archive.json): any of it may be added from the panel later. */
    private val all = Hadiths.parse(File("../../ios/Tasmee3/hadith.json").readText()).all +
        Hadiths.parse(File("../../admin/archive.json").readText()).all

    /** Progress is kept by title, so a narration may not share one with another text. */
    @Test fun titlesAreTheirOwn() {
        val texts = Texts.parse(File("../../ios/Tasmee3/texts.json").readText()).map { it.title }
        assertEquals(all.size, all.map { it.title }.toSet().size)
        assertTrue(all.none { it.title in texts })
    }

    /** None goes in unless it is known who said it, and where it is from. */
    @Test fun eachNamesWhoSaidIt() {
        val who = setOf("رسول الله صلى الله عليه وآله وسلم", "أمير المؤمنين الإمام علي بن أبي طالب عليه السلام",
            "الإمام الحسين عليه السلام", "الإمام السجاد عليه السلام",
            "الإمام الباقر عليه السلام", "الإمام الصادق عليه السلام",
            "الإمام الكاظم عليه السلام", "الإمام الرضا عليه السلام", "الإمام الجواد عليه السلام", "الإمام الهادي عليه السلام")
        for (h in all) assertTrue(h.title, h.by in who && h.src.isNotBlank() && h.text.isNotBlank())
        // An Imam is never named without «الإمام» in what the app itself writes.
        val bare = Regex("(?<!الإمام |للإمام )(الحسين|السجاد|الباقر|الصادق|الكاظم|الرضا|الجواد|الهادي) عليه السلام")
        for (h in all) for (s in listOf(h.title, h.cat, h.by)) assertTrue(s, !bare.containsMatchIn(s))
        assertEquals("the same words twice", all.size, all.map { com.ahmad.tasmee3.core.AR.stripDiacritics(it.text) }.toSet().size)
    }

    /** Read right, each is finished with every word heard, in the strict way too. */
    @Test fun readRightEachIsFinished() {
        for (strict in listOf(false, true)) for (h in all) {
            val s = Session().apply { this.strict = strict; load(h.item, null); taskStarted() }
            val said = s.words.map { com.ahmad.tasmee3.core.AR.stripDiacritics(it.txt) }
            for (n in 1..said.size) s.feed(said.take(n), n == said.size)
            assertTrue("${h.title} $strict ${s.pos}/${s.words.size}", s.finished)
            assertTrue(h.title, s.errs == 0 && s.missedCount == 0)
        }
    }
}
