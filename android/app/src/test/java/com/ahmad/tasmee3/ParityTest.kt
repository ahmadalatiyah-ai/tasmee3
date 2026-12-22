package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.*
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * The matcher must do exactly what the iOS one does. The cases come from ios/tools/parity;
 * PARITY=/path/to/more.jsonl runs a bigger set.
 */
class ParityTest {
    private fun texts(): List<TextItem> {
        val a = JSONArray(File("../../ios/Tasmee3/texts.json").readText())
        return List(a.length()) { i ->
            val o = a.getJSONObject(i)
            TextItem(o.getString("cat"), o.getString("title"), o.getJSONArray("lines").map { it as String })
        }
    }

    @Test fun matchesIOS() {
        val texts = texts().associateBy { it.title }
        val file = System.getProperty("parity").orEmpty()
        val lines = if (file.isNotEmpty()) File(file).readLines()
            else javaClass.getResourceAsStream("/parity.jsonl")!!.bufferedReader().readLines()
        var steps = 0
        lines.forEachIndexed { n, line ->
            val c = JSONObject(line)
            val s = Session()
            s.autoSkip = c.getBoolean("autoSkip")
            s.strict = c.getBoolean("strict")
            s.load(texts.getValue(c.getString("title")), (c.getInt("from")..c.getInt("to")).toSet())
            val trace = c.getJSONArray("trace")
            c.getJSONArray("ops").forEachIndexed { i, o ->
                o as JSONObject
                when {
                    o.has("heard") -> s.feed(o.getString("heard").split(' ').filter { it.isNotEmpty() }, o.getBoolean("final"))
                    o.has("task") -> s.taskStarted()
                    o.has("restore") -> s.restore(o.getInt("restore"))
                    o.has("reveal") -> s.revealWord()
                    o.has("sentence") -> s.revealSentence()
                }
                val want = trace.getJSONArray(i).map { it as Int }
                assertEquals("case $n step $i $o", want, listOf(s.pos, s.errs, s.cursor, s.missedCount))
                steps++
            }
            val code = mapOf(WState.HIDDEN to 'h', WState.SHOWN to 's', WState.BAD to 'b', WState.SKIPPED to 'k', WState.MISSED to 'm')
            assertEquals("states $n", c.getString("states"), s.words.map { if (it.state == WState.SHOWN && it.wrong) 'r' else code.getValue(it.state) }.joinToString(""))
            assertEquals("norms $n", c.getString("norms"), s.words.joinToString(" ") { it.n })
            assertEquals("gids $n", c.getJSONArray("gids").map { it }, s.words.map { it.gid })
            assertEquals("errAt $n", c.getJSONArray("errAt").map { it }, s.errAt.sorted())
            assertEquals("weak $n", c.getJSONArray("weak").map { it }, s.weakIDs)
            assertEquals("weakSegs $n", c.getJSONArray("weakSegs").map { it }, s.weakSegs)
            assertEquals("accuracy $n", c.getInt("accuracy"), s.accuracy ?: -1)
            assertEquals("message $n", c.getString("message"), s.message)
            assertEquals("log $n", c.getJSONArray("log").map { it }, s.log.toList())
        }
        println("parity: ${lines.size} recitals, $steps steps")
    }

    /** A question read right comes out right, with the opening read aloud or not. */
    @Test fun quiz() {
        for (t in texts()) for (length in 1..3) for (st in t.lines.indices step 5) for (c in Quiz.make(listOf(QuizPool(t, listOf(st))), 1, length)) for (from in listOf(0, c.prompt)) {
            val s = Session()
            s.load(c.item, c.segs.toSet())
            s.restore(c.prompt)
            val said = s.words.drop(from).map { AR.stripDiacritics(it.txt) }
            for (k in 1..said.size) s.feed(Quiz.afterPrompt(said.take(k), s.words, c.prompt, k == said.size), k == said.size)
            assertTrue("${c.id} from $from", s.finished && QuizResult(c, s, false).ok)
        }
    }
}

// (The phone's JSONArray, which the tests compile against, can't be walked over.)
private fun <T> JSONArray.map(f: (Any) -> T): List<T> = List(length()) { f(get(it)) }
private fun JSONArray.forEachIndexed(f: (Int, Any) -> Unit) { for (i in 0 until length()) f(i, get(i)) }
