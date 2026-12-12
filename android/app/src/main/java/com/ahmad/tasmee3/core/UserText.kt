package com.ahmad.tasmee3.core

/** Same rules as ios/Tasmee3/UserTexts.swift. */
object UserText {
    /**
     * Splits pasted text into segments: one per line; a single long block is cut after
     * punctuation, or every 18 words where there is none.
     */
    fun segments(raw: String): List<String> {
        val lines = raw.split('\n', '\r', ' ', ' ').map { it.trim() }.filter { it.isNotEmpty() }
        if (lines.size > 1) return lines
        val one = lines.firstOrNull() ?: return emptyList()
        val words = one.split(' ').filter { it.isNotEmpty() }
        if (words.size <= 25) return listOf(one)
        val out = mutableListOf<String>()
        var cur = mutableListOf<String>()
        for (w in words) {
            cur.add(w)
            if ((w.last() in "،.؛:!؟?" && cur.size >= 5) || cur.size >= 18) {
                out.add(cur.joinToString(" "))
                cur = mutableListOf()
            }
        }
        if (cur.isNotEmpty()) out.add(cur.joinToString(" "))
        return out
    }
}
