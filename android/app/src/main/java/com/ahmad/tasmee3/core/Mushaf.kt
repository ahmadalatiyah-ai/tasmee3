package com.ahmad.tasmee3.core

import org.json.JSONObject

/**
 * Where each word of the Qur'an sits in the Madina mushaf (604 pages of 15 lines), from
 * mushaf.json. A place is `page * 16 + line`. The same as ios/Tasmee3/Mushaf.swift.
 */
class Mushaf(json: String, glyphs: String? = null) {
    private val file = JSONObject(json)
    private val ayat = file.getJSONArray("ayat")
    private val runs = file.getJSONArray("runs")
    private val ends = file.getJSONArray("ends").let { e -> List(e.length()) { s -> e.getJSONArray(s).let { a -> HashSet<Int>().apply { for (i in 0 until a.length()) add(a.getInt(i)) } } } }

    /** The number that ends ayah [a] of surah [s] did not fit its last word's line: it begins the next one. */
    fun signIsNext(s: Int, a: Int) = a in ends.getOrElse(s - 1) { emptySet<Int>() }

    /** Per surah, once asked for: the place of each of its words, and where each ayah starts in them. */
    private val kept = HashMap<Int, Pair<IntArray, IntArray>>()

    private fun surah(s: Int): Pair<IntArray, IntArray>? {
        if (s < 1 || s > runs.length() || s > ayat.length()) return null
        return kept.getOrPut(s) {
            val r = runs.getJSONArray(s - 1)
            val places = ArrayList<Int>()
            for (i in 0 until r.length() - 1 step 2) repeat(r.getInt(i + 1)) { places += r.getInt(i) }
            val a = ayat.getJSONArray(s - 1)
            val starts = IntArray(a.length() + 1)
            for (i in 0 until a.length()) starts[i + 1] = starts[i] + a.getInt(i)
            places.toIntArray() to starts
        }
    }

    /**
     * The places of the [count] words the app shows for ayah [a] of surah [s]. Where the app
     * splits an ayah into one word more or fewer than the mushaf's count, they are spread over it.
     */
    fun places(s: Int, a: Int, count: Int): List<Int>? {
        val (places, starts) = surah(s) ?: return null
        if (count <= 0 || a < 1 || a >= starts.size) return null
        val from = starts[a - 1]
        val n = starts[a] - from
        if (n <= 0 || from + n > places.size) return null
        return List(count) { places[from + minOf(n - 1, it * n / count)] }
    }

    private val glyphFile = glyphs?.let { JSONObject(it).getJSONArray("s") }

    /**
     * The glyphs of ayah [a] of surah [s] in its page's font (mushafGlyphs.json): one for each of
     * its words, then the sign that ends it. Null unless the app shows the ayah in as many words
     * as the mushaf counts.
     */
    fun glyphs(s: Int, a: Int, count: Int): List<String>? {
        val f = glyphFile ?: return null
        if (s < 1 || s > f.length() || a < 1 || a > f.getJSONArray(s - 1).length()) return null
        return f.getJSONArray(s - 1).getString(a - 1).split("|").takeIf { it.size == count + 1 }
    }
}
