package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Config
import com.ahmad.tasmee3.core.Doors
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class DoorsTest {
    private val shipped = Doors.groups(JSONObject(File("../../ios/Tasmee3/hadithGroups.json").readText()).getJSONArray("groups"))!!
    private val hadiths = Hadiths.parse(File("../../ios/Tasmee3/hadith.json").readText())

    /** Every door of the shipped narrations is in one group, so «أخرى» is for what comes later. */
    @Test fun shippedDoorsAllGrouped() {
        val out = Doors.arrange(shipped, hadiths.all.map { it.cat }.distinct())
        assertTrue(out.none { it.name == Doors.OTHER })
        assertEquals(hadiths.all.map { it.cat }.toSet(), out.flatMap { it.cats }.toSet())
    }

    @Test fun doorWithoutGroupGoesUnderOther() {
        val out = Doors.arrange(listOf(Doors.Group("أ", listOf("س", "غائب"))), listOf("س", "جديد"))
        assertEquals(listOf("أ" to listOf("س"), Doors.OTHER to listOf("جديد")), out.map { it.name to it.cats })
    }

    @Test fun panelMovesNarrationAndNamesGroups() {
        val h = hadiths.all.first()
        val c = Config.parse("""{"v":3,"future":1,"doors":{"groups":[{"name":"م","cats":["باب"]}],"moved":{"${h.title}":"باب"}}}""")!!
        assertEquals("م", c.doors!!.groups!!.single().name)
        val moved = hadiths.moved(c.doors!!.moved)
        assertEquals("باب", moved.all.first().cat)
        assertEquals(hadiths.all[1].cat, moved.all[1].cat)
        // An empty list of groups leaves the app's own; a broken «doors» does not lose the rest.
        assertEquals(null, Config.parse("""{"v":4,"doors":{"groups":[]}}""")!!.doors!!.groups)
        assertEquals(5, Config.parse("""{"v":5,"doors":{"groups":[{"cats":1}]}}""")!!.v)
    }
}
