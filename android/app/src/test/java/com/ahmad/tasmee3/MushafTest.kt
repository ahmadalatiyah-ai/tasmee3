package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Mushaf
import com.ahmad.tasmee3.core.Session
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class MushafTest {
    private val mushaf = Mushaf(File("../../ios/Tasmee3/mushaf.json").readText())
    private val surahs = Texts.quranFrom(File("../../ios/Tasmee3/quran.json").readText()).filter { it.part == 0 }

    /** Every ayah the app shows has its place, and a surah's pages only go forward. */
    @Test fun everyAyahHasItsPlace() {
        assertEquals(2, mushaf.places(2, 1, 1)!![0] / 16)
        assertEquals(3, mushaf.places(2, 6, 9)!![0] / 16)
        surahs.forEachIndexed { k, t ->
            val words = Session().apply { load(t, null) }.words
            var page = 0
            t.marks!!.forEachIndexed { si, mark ->
                if (mark == 0) return@forEachIndexed
                val n = words.count { it.seg == si && !it.glue }
                val p = mushaf.places(k + 1, mark, n)
                assertTrue("${t.title} $mark", p != null && p.size == n)
                for (at in p!!) { assertTrue("${t.title} $mark", at / 16 >= page); page = at / 16 }
            }
        }
        assertEquals(604, mushaf.places(114, 6, 3)!!.last() / 16)
    }
}
