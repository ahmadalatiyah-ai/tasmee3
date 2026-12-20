package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.WState
import com.ahmad.tasmee3.core.Word
import org.junit.Assert.assertEquals
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder

class ContributeTest {
    private fun w(s: WState, revealed: Boolean = false, wrong: Boolean = false) = Word(0, 0, "x", "x", false, s, revealed = revealed, wrong = wrong)

    @Test fun marks() = assertEquals(listOf("ok", "revealed", "wrong", "bad", "skipped", "missed", "-"),
        marked(listOf(w(WState.SHOWN), w(WState.SHOWN, revealed = true), w(WState.SHOWN, wrong = true), w(WState.BAD), w(WState.SKIPPED), w(WState.MISSED), w(WState.HIDDEN))))

    @Test fun wav() {
        val h = ByteBuffer.wrap(Contribute.header(32_000)).order(ByteOrder.LITTLE_ENDIAN)
        assertEquals("RIFF", String(h.array(), 0, 4)); assertEquals("data", String(h.array(), 36, 4))
        assertEquals(32_036, h.getInt(4)); assertEquals(16_000, h.getInt(24)); assertEquals(32_000, h.getInt(28)); assertEquals(32_000, h.getInt(40))
    }
}
