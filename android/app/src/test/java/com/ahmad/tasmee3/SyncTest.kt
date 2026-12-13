package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.TextItem
import org.junit.Assert.assertEquals
import org.junit.Test

class SyncTest {
    private fun m(pos: Int, t: Long = 0, done: Boolean = false, weak: List<Int> = emptyList()) = Mark(t, pos, done, weak)

    @Test fun firstSignInKeepsTheFurthest() {
        val phone = ProgressDoc.local(mapOf("أ" to m(3, weak = listOf(1)), "ب" to m(9)), "أ", null, 50)
        val got = phone.merged(ProgressDoc(mapOf("أ" to m(200, 10, weak = listOf(7))), Last(10, "ج")), 50)
        assertEquals(m(200, 50, weak = listOf(1, 7)), got.p["أ"])
        assertEquals(m(9, 50), got.p["ب"])
        assertEquals("ج", got.last?.title)
    }

    @Test fun laterTheNewerWinsEvenIfBehind() {
        val known = ProgressDoc(mapOf("أ" to m(200, 10), "ب" to m(5, 10)))
        // Started «أ» over here; «ب» untouched here but read on another phone.
        val phone = ProgressDoc.local(mapOf("ب" to m(5)), null, known, 50)
        val got = phone.merged(ProgressDoc(mapOf("أ" to m(210, 40), "ب" to m(8, 40))), 50)
        assertEquals(m(0, 50), got.p["أ"])
        assertEquals(m(8, 40), got.p["ب"])
        assertEquals(got, ProgressDoc.parse(got.toJson()))
    }

    @Test fun textsAreAddedDeletedAndNeverLost() {
        val a = TextItem(MINE, "نص", listOf("س"))
        val known = TextsDoc(mapOf("نص" to Own(10, MINE, listOf("س")), "ثان" to Own(10, MINE, listOf("ص"))))
        val got = TextsDoc.local(listOf(a), known, 50).merged(known, 50)
        assertEquals(Own(50, null, null), got.x["ثان"])
        assertEquals(listOf(a), got.items(listOf(a, TextItem(MINE, "ثان", listOf("ص")))))
        assertEquals(got, TextsDoc.parse(got.toJson()))
        // Before signing in, another text of the same name.
        val both = TextsDoc.local(listOf(TextItem(MINE, "نص", listOf("غيره"))), null, 60).merged(got, 60)
        assertEquals(setOf("نص", "ثان", "نص (٢)"), both.x.keys)
        assertEquals(both, TextsDoc.local(listOf(TextItem(MINE, "نص", listOf("غيره"))), null, 60).merged(both, 60))
    }
}
