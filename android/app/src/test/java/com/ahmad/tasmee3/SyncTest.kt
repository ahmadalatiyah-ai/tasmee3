package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.TextItem
import org.junit.Assert.assertEquals
import org.junit.Test

class SyncTest {
    private fun m(pos: Int, t: Long = 0, done: Boolean = false, weak: List<Int> = emptyList()) = Mark(t, pos, done, weak)

    @Test fun firstSignInKeepsTheFurthest() {
        val phone = ProgressDoc.local(mapOf("أ" to m(3, weak = listOf(1)), "ب" to m(9)), "أ", emptyList(), null, 50)
        val got = phone.merged(ProgressDoc(mapOf("أ" to m(200, 10, weak = listOf(7))), Last(10, "ج")), 50)
        assertEquals(m(200, 50, weak = listOf(1, 7)), got.p["أ"])
        assertEquals(m(9, 50), got.p["ب"])
        assertEquals("ج", got.last?.title)
    }

    @Test fun laterTheNewerWinsEvenIfBehind() {
        val known = ProgressDoc(mapOf("أ" to m(200, 10), "ب" to m(5, 10)))
        // Started «أ» over here; «ب» untouched here but read on another phone.
        val phone = ProgressDoc.local(mapOf("ب" to m(5)), null, emptyList(), known, 50)
        val got = phone.merged(ProgressDoc(mapOf("أ" to m(210, 40), "ب" to m(8, 40))), 50)
        assertEquals(m(0, 50), got.p["أ"])
        assertEquals(m(8, 40), got.p["ب"])
        assertEquals(got, ProgressDoc.parse(got.toJson()))
    }

    @Test fun favouritesJoinAndLeave() {
        fun local(favs: List<String>, known: ProgressDoc?, now: Long) = ProgressDoc.local(emptyMap(), null, favs, known, now)
        // The account was last written by an app without favourites.
        val first = local(listOf("ب", "أ"), null, 50).merged(ProgressDoc.parse("{\"p\":{}}"), 50)
        assertEquals(setOf("أ", "ب"), first.fav.keys)
        assertEquals(first, ProgressDoc.parse(first.toJson()))
        assertEquals(listOf("ب", "أ"), first.favs(listOf("ب", "أ")))
        // «أ» taken off here while another phone added «ج».
        val there = first.merged(local(listOf("أ", "ب", "ج"), first, 60), 60)
        val got = local(listOf("ب"), first, 70).merged(there, 70)
        assertEquals(listOf("ب", "ج"), got.favs(listOf("ب")))
        assertEquals(Fav(70, false), got.fav["أ"])
        // Put back later, it wins.
        assertEquals(true, local(listOf("ب", "ج", "أ"), got, 80).merged(got, 80).fav["أ"]?.on)
        assertEquals(got, local(listOf("ب", "ج"), got, 90).merged(got, 90))
    }

    @Test fun narrationsKeepTheNewer() {
        fun local(recall: Map<String, Recall>, plan: HadithPlan?) = ProgressDoc.local(emptyMap(), null, emptyList(), null, 50, recall, plan)
        val mine = local(mapOf("أ" to Recall(20, 1, 103), "ب" to Recall(5, 0, 101)), HadithPlan(20, listOf("أ", "ب"), 1))
        // The account was last written by an app without them.
        assertEquals(mine, mine.merged(ProgressDoc.parse("{\"p\":{}}"), 50))
        assertEquals(mine, ProgressDoc.parse(mine.toJson()))
        val there = local(mapOf("أ" to Recall(10, 0, 101), "ب" to Recall(30, 2, 110), "ج" to Recall(1, 0, 90)), HadithPlan(30, listOf("ج"), 2))
        val got = mine.merged(there, 50)
        assertEquals(mapOf("أ" to 1, "ب" to 2, "ج" to 0), got.recall.mapValues { it.value.step })
        assertEquals(2, got.plan?.round)
        assertEquals(got, there.merged(mine, 50))
    }

    @Test fun textsAreAddedDeletedAndNeverLost() {
        val a = TextItem(MINE, "نص", listOf("س"))
        val known = TextsDoc(mapOf("نص" to Own(10, MINE, listOf("س")), "ثان" to Own(10, MINE, listOf("ص"))))
        val got = TextsDoc.local(listOf(a), known, 50).merged(known, 50)
        assertEquals(Own(50, null, null), got.x["ثان"])
        assertEquals(listOf(a), got.items(listOf(a, TextItem(MINE, "ثان", listOf("ص")))))
        assertEquals(got, TextsDoc.parse(got.toJson()))
        // The phone that still held it is told, to keep it in its own bin.
        assertEquals(listOf("ثان"), got.gone(listOf(a, TextItem(MINE, "ثان", listOf("ص")))).map { it.title })
        // Brought back from the bin, it wins over its own deletion.
        assertEquals(listOf("ص"), TextsDoc.local(listOf(a, TextItem(MINE, "ثان", listOf("ص"))), got, 70).merged(got, 70).x["ثان"]?.lines)
        // Before signing in, another text of the same name.
        val both = TextsDoc.local(listOf(TextItem(MINE, "نص", listOf("غيره"))), null, 60).merged(got, 60)
        assertEquals(setOf("نص", "ثان", "نص (٢)"), both.x.keys)
        assertEquals(both, TextsDoc.local(listOf(TextItem(MINE, "نص", listOf("غيره"))), null, 60).merged(both, 60))
    }

    @Test fun chronicWords() {
        var c = HashMap<Int, List<Int>>()
        var h = emptyMap<String, List<Int>>()
        repeat(3) { c = HashMap(); h = Progress.tally(h, listOf(7), emptyList(), true, c, 1) }
        assertEquals(setOf(7), Progress.chronic(h))
        // Saved twice in one recital: counted once. Then forgiven: back to what it had, and read right.
        c = HashMap()
        var g = Progress.tally(h, listOf(7), emptyList(), true, c, 2)
        g = Progress.tally(g, listOf(7), emptyList(), true, c, 2)
        assertEquals(listOf(4, 0, 0), g["7"])
        g = Progress.tally(g, emptyList(), listOf(7), true, c, 2)
        assertEquals(listOf(3, 1, 2), g["7"])
        // Right twice on one day is one day; the text open counts for nothing; the third day clears it.
        c = HashMap()
        g = Progress.tally(g, emptyList(), listOf(7), true, c, 2)
        g = Progress.tally(g, emptyList(), listOf(7), false, c, 3)
        assertEquals(listOf(3, 1, 2), g["7"])
        g = Progress.tally(g, emptyList(), listOf(7), true, c, 3)
        g = Progress.tally(g, emptyList(), listOf(7), true, c, 4)
        assertEquals(null, g["7"])
    }

    @Test fun hardWordsTravel() {
        // An app from before them leaves no `hard`; a new one's goes through the account's text whole.
        val old = ProgressDoc.parse("""{"p":{"أ":{"t":5,"pos":1,"done":false,"weak":[]}}}""")
        assertEquals(null, old.p["أ"]?.hard)
        val doc = ProgressDoc(mapOf("أ" to Mark(5, 1, false, emptyList(), mapOf("7" to listOf(3, 1, 20261220)))))
        assertEquals(doc, ProgressDoc.parse(doc.toJson()))
        // Read here before signing in: of the two, the word's larger count.
        val phone = ProgressDoc(mapOf("أ" to Mark(0, 1, false, emptyList(), mapOf("7" to listOf(1, 0, 0), "9" to listOf(2, 0, 0)))))
        assertEquals(mapOf("7" to listOf(3, 1, 20261220), "9" to listOf(2, 0, 0)), phone.merged(doc, 50).p["أ"]?.hard)
    }
}
