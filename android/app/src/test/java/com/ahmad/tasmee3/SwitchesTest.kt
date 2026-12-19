package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.Config
import org.junit.Assert.assertEquals
import org.junit.Test

class SwitchesTest {
    @Test fun offAndDefaultsAreRead() {
        val c = Config.parse("""{"v":1,"off":["quiz","amal"],"defaults":{"fontSize":32,"showTashkeel":false,"appearance":"dark","textFont":"scheherazade","joinLines":true,"strict":true,"useHints":false,"notifyMax":3}}""")!!
        assertEquals(setOf("quiz", "amal"), c.off)
        assertEquals(Config.Defaults(32, false, 2, "scheherazade", true, true, false, 3), c.defaults)
    }

    @Test fun badValuesAndAbsenceLeaveTheAppsOwn() {
        val c = Config.parse("""{"v":1,"defaults":{"fontSize":99,"showTashkeel":"no","appearance":"pink","textFont":"comic","other":1,"joinLines":"yes","strict":1,"useHints":0,"notifyMax":9}}""")!!
        assertEquals(Config.Defaults(), c.defaults)
        assertEquals(emptySet<String>(), c.off)
        assertEquals(Config.Defaults(), Config.parse("""{"v":2}""")!!.defaults)
    }
}
