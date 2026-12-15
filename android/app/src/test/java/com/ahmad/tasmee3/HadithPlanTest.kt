package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.HadithAsk
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class HadithPlanTest {
    private val all = Hadiths.parse(File("../../ios/Tasmee3/hadith.json").readText()).all
    private val everything = all + Hadiths.parse(File("../../admin/archive.json").readText()).all

    @Test fun comesBackLaterEachTime() {
        var day = 100
        var r: Recall? = null
        val gaps = List(6) {
            r = Recall.after(r, true, day, 1)!!
            (r!!.due - day).also { day = r!!.due }
        }
        assertEquals(listOf(1, 3, 7, 30, 30, 30), gaps)
        // Right before its day changes nothing; wrong brings it back tomorrow.
        assertNull(Recall.after(r, true, day - 1, 1))
        assertEquals(Recall(9, 0, day), Recall.after(r, false, day - 1, 9))
    }

    @Test fun plans() {
        val some = setOf(all[3].title, all[39].title)
        // The first forty begin with what is known, then go round the categories.
        val first = HadithPlan.pick(all, 1) { it in some }
        assertEquals(40, first.toSet().size)
        assertEquals(some, first.take(2).toSet())
        assertEquals(5, first.drop(2).take(5).map { t -> all.first { it.title == t }.cat }.toSet().size)
        // Later ones leave it out.
        val next = HadithPlan.pick(all, 2) { it in some }
        assertEquals(40, next.toSet().size)
        assertTrue(next.none { it in some })
        assertEquals(1, HadithPlan.pick(all.take(40), 2) { it != all[7].title }.size)
        assertTrue(HadithPlan.pick(all, 2) { true }.isEmpty())
        val one = all.filter { it.cat == "العلم والعقل" }.take(30)
        assertEquals(one.map { it.title }, HadithPlan.pick(one, 1) { false })
    }

    @Test fun questions() {
        // The archive too: what is shown must stay its own once some of it is added.
        for (h in everything) {
            val n = HadithQuiz.opening(h, everything)
            val words = com.ahmad.tasmee3.core.Session.wordsOf(h.item)
            assertTrue("${h.title} $n/${words.size}", n >= 1 && n < words.size)
            // What is shown belongs to this one alone.
            val shown = h.text.split(" ").take(n).map { com.ahmad.tasmee3.core.AR.norm(it) }
            assertTrue(h.text, everything.none { o -> o.title != h.title && o.text.split(" ").take(n).map { com.ahmad.tasmee3.core.AR.norm(it) } == shown })
            val who = HadithQuiz.card(h, HadithAsk.WHO, everything).hadith!!
            assertEquals(4, who.names.toSet().size)
            assertTrue(h.by in who.names)
        }
        val known = all.take(7)
        val cards = HadithQuiz.make(known, all, 5, 7, emptyMap()) { false }
        assertEquals(5, cards.map { it.item.title }.toSet().size)
        assertEquals(3, cards.map { it.hadith!!.ask }.toSet().size)
        assertEquals(7, HadithQuiz.make(known, all, 20, HadithAsk.WHO.bit, emptyMap()) { false }.size)
        // The weak one is asked about more often than one known for long.
        val recall = known.drop(1).associate { it.title to Recall(1, 3, 500) }
        val times = (1..1000).count { HadithQuiz.make(known, all, 1, 1, recall) { false }[0].item.title == known[0].title }
        assertTrue("$times", times in 300..500)
    }
}
