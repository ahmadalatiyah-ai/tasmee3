package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.Config
import com.ahmad.tasmee3.core.Quiz
import com.ahmad.tasmee3.core.QuizPool
import com.ahmad.tasmee3.core.TextItem
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import kotlin.random.Random

class QuranQuizTest {
    private val built = Texts.quranFrom(File("../../ios/Tasmee3/quran.json").readText())
    private fun n(t: TextItem, i: Int) = AR.wordCount(t.lines[i], t.shown != null)
    private fun all(t: TextItem, length: Int = 1) = Quiz.makeQuran(listOf(QuizPool(t, null)), 1000, length, Random(7))

    /** Juz' 'Amma: every question starts at an ayah, never at a basmala line, shows the line before
     *  whole, and stays inside the juz'. */
    @Test fun startsAtAyahAfterTheLineBefore() {
        val amma = built.first { it.part == 30 }
        val cards = all(amma)
        assertTrue(cards.size > 100)
        for (c in cards) {
            val a = c.ayah!!
            assertTrue(amma.marks!![a] > 0)
            assertTrue(c.segs.last <= amma.lines.size - 1)
            if (c.middle) { assertEquals(a..a, c.segs); assertEquals(n(amma, a) / 2, c.prompt) }
            else if (a == 0) { assertEquals(0, c.segs.first); assertEquals(0, c.prompt) }
            else { assertEquals(a - 1, c.segs.first); assertEquals(n(amma, a - 1), c.prompt) }
        }
        // No two questions share a line.
        assertEquals(cards.sumOf { it.segs.count() }, cards.flatMap { it.segs }.toSet().size)
    }

    /** Al-Fatiha has no line before its first ayah: that question shows nothing. */
    @Test fun firstLineHasNoOpening() {
        val first = Quiz.makeQuran(listOf(QuizPool(built[0], listOf(0))), 5, 1, Random(1)).single()
        assertEquals(0, first.prompt)
        assertEquals(0, first.segs.first)
    }

    /** A short ayah is not a question alone: the next ones are added, and the last, with none to add, is dropped. */
    @Test fun shortAyahsAreExtended() {
        val t = TextItem("القرآن الكريم", "س", listOf("بسم الله الرحمن الرحيم", "طه", "ما أنزلنا عليك القرآن لتشقى", "كلا"), marks = listOf(0, 1, 2, 3))
        val cards = Quiz.makeQuran(listOf(QuizPool(t, listOf(1))), 5, 1, Random(1))
        assertEquals(0..2, cards.single().segs)
        assertEquals(4, cards.single().prompt)
        assertTrue(Quiz.makeQuran(listOf(QuizPool(t, listOf(3))), 5, 1, Random(1)).isEmpty())
        assertTrue(Quiz.makeQuran(listOf(QuizPool(t, listOf(0))), 5, 1, Random(1)).isEmpty())
    }

    /** Only a very long ayah is ever asked from its middle. */
    @Test fun middleOnlyOfLongAyahs() {
        val baqara = built[1]
        val cards = all(baqara, 2)
        assertTrue(cards.any { it.middle })
        assertTrue(cards.filter { it.middle }.all { n(baqara, it.ayah!!) >= 40 })
    }

    @Test fun panelTurnsOwnTextsOff() {
        assertTrue(Config.parse("""{"v":1}""")!!.userTexts)
        assertTrue(Config.parse("""{"v":1,"userTexts":true}""")!!.userTexts)
        assertFalse(Config.parse("""{"v":1,"userTexts":false}""")!!.userTexts)
    }
}
