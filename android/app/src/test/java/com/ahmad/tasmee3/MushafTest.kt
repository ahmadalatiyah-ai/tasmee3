package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Mushaf
import com.ahmad.tasmee3.core.Session
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class MushafTest {
    private val mushaf = Mushaf(File("../../ios/Tasmee3/mushaf.json").readText(), File("../../ios/Tasmee3/mushafGlyphs.json").readText())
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

    /** Every ayah has its glyphs in its page's font: one for each word, then the sign that ends it. */
    @Test fun everyAyahHasItsGlyphs() {
        assertEquals(2, mushaf.glyphs(36, 1, 1)!!.size)
        assertEquals(null, mushaf.glyphs(36, 1, 2))
        var same = 0; var all = 0
        surahs.forEachIndexed { k, t ->
            val words = Session().apply { load(t, null) }.words
            t.marks!!.forEachIndexed { si, mark ->
                if (mark == 0) return@forEachIndexed
                all++
                val n = words.count { it.seg == si && !it.glue }
                val g = mushaf.glyphs(k + 1, mark, n)
                if (g != null) { same++; assertTrue("${t.title} $mark", g.size >= 2 && g.all { it.isNotEmpty() }) }
            }
        }
        // (A handful of ayat are split by the app into one word more or fewer: those keep the app's font.)
        assertTrue("$same of $all", all == 6236 && same >= 6225)
    }
}
