package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.WidgetData
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class WidgetDataTest {
    private fun data(prompts: List<WidgetData.Prompt>, recited: List<Int>) =
        WidgetData(100, emptyList(), null, 3, 100, 0, prompts, recited)

    @Test fun promptsAndWeekSurviveTheJson() {
        val d = WidgetData.parse(data(listOf(WidgetData.Prompt("t", "a b", 4)), listOf(95, 100)).json())!!
        assertEquals("a b", d.prompts.single().lead)
        assertEquals(listOf(false, true, false, false, false, false, true), d.week(100))
    }

    @Test fun promptsTakeTurnsByTheHour() {
        val d = data(listOf(WidgetData.Prompt("a", "x", 1), WidgetData.Prompt("b", "y", 1)), emptyList())
        assertEquals("a", d.prompt(0)!!.title); assertEquals("b", d.prompt(3_600_000L)!!.title); assertEquals("a", d.prompt(2 * 3_600_000L)!!.title)
        assertNull(data(emptyList(), emptyList()).prompt(0))
    }

    @Test fun streakHoldsThroughTheDayAfterAndThenGoes() {
        val d = data(emptyList(), emptyList())
        assertEquals(3, d.streakOn(101)); assertEquals(0, d.streakOn(102))
    }

    @Test fun oldJsonAndStreakWeek() {
        val d = WidgetData(100, emptyList(), null, 5, 100, 0)
        val back = WidgetData.parse(d.json().replace(Regex("\"prompts\":\\[.*?\\],?"), "").replace(Regex("\"recited\":\\[.*?\\],?"), ""))!!
        assertEquals(listOf(false, false, true, true, true, true, true), back.week(100))
    }
}
