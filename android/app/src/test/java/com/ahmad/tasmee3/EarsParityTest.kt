package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.*
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.util.zip.GZIPInputStream

/**
 * What the engines hear must be made into the same reading as on iOS. The cases (made-up recitals, with slips) come from
 * ios/tools/ears-parity; EARS_CASES=/path/to/more.jsonl runs a bigger set.
 */
class EarsParityTest {
    private fun ints(a: JSONArray) = List(a.length()) { a.getInt(it) }
    private fun ref(a: JSONArray) = TilawaFeed.Ref(a.getInt(0), a.getInt(1), a.getInt(2))
    private fun items(f: String) = File("../../ios/Tasmee3/$f").readText().let { Texts.parse(if (it.startsWith("[")) it else JSONObject(it).getJSONArray("items").toString()) }

    @Test fun readsAsIOS() {
        val texts = (items("texts.json") + items("haqiba.json") + items("quran.json")).associateBy { it.title }
        val lines = System.getenv("EARS_CASES")?.let { File(it).readLines() }
            ?: GZIPInputStream(javaClass.getResourceAsStream("/ears.jsonl.gz")!!).bufferedReader().readLines()
        lines.forEachIndexed { no, line ->
            val c = JSONObject(line); val kind = c.getString("kind"); val title = c.getString("title")
            val ops = c.getJSONArray("ops"); val trace = c.getJSONArray("trace")
            val s = Session(); s.load(texts.getValue(title))
            fun red() = s.pos < s.words.size && s.words[s.pos].state == WState.BAD
            var step: (JSONObject) -> List<Int> = { emptyList() }
            var log: () -> List<String> = { emptyList() }
            when (kind) {
                "sounds" -> {
                    s.strict = c.getBoolean("strict"); s.exactInput = true
                    val f = PhonemeFeed(s.words)
                    f.expected = { s.pos }; f.held = ::red; f.lenient = !s.strict
                    f.onWords = s::feed; f.onTaskStart = s::taskStarted; f.onGoOn = s::goOn; f.onBegin = s::begin
                    s.taskStarted()
                    step = { o ->
                        when {
                            o.has("hear") -> f.hear(o.getString("hear"), o.getDouble("t"))
                            o.has("tick") -> f.tick(o.getDouble("tick"))
                            o.has("finish") -> f.finish()
                            else -> s.restart()
                        }
                        listOf(s.pos, s.errs, s.cursor)
                    }
                }
                "second" -> {
                    var pos = 0; var held = false; val wrong = ArrayList<Int>()
                    val e = PhonemeSecond(s.words); e.pos = { pos }; e.held = { held }
                    e.onWrong = { wrong.add(it); if (c.getBoolean("takes")) pos = it; c.getBoolean("takes") }
                    step = { o ->
                        pos = o.getInt("pos"); held = o.getBoolean("held")
                        if (o.has("hear")) e.hear(o.getString("hear"), o.getDouble("t")) else e.tick(o.getDouble("tick"))
                        wrong.toList()
                    }
                }
                else -> {
                    s.strict = c.getBoolean("strict"); s.exactInput = true
                    val surah = c.getInt("surah"); val start = c.getInt("start")
                    if (start > 0) s.restore(start)
                    val f = TilawaFeed(s.words, s.words.last().seg.let { n -> List(n + 1) { surah to (if (surah == 1 || surah == 9) it + 1 else it) } }, start)
                    f.expected = { s.pos }; f.onWords = s::feed; f.onTaskStart = s::taskStarted; f.onBack = s::back; f.onBegin = s::begin
                    s.taskStarted()
                    log = { f.log }
                    step = { o ->
                        when {
                            o.has("tick") -> f.tick(o.getDouble("tick"))
                            o.has("finish") -> f.finish()
                            o.has("wrong") -> f.wrong(o.getInt("wrong"), "x")
                            o.has("id") -> f.checker(o.getString("id"), ref(o.getJSONArray("at")), o.getString("state"), o.getString("kind"), o.getString("said"), o.getString("heard"), o.getDouble("t"))
                            else -> f.position(ref(o.getJSONArray("at")), ref(o.getJSONArray("from")), o.getBoolean("locked"), o.getDouble("ms"), o.getDouble("t"))
                        }
                        listOf(s.pos, s.errs, s.cursor)
                    }
                }
            }
            for (i in 0 until ops.length()) assertEquals("case $no $kind «$title» step $i ${ops.get(i)} log ${log().takeLast(6)}", ints(trace.getJSONArray(i)), step(ops.getJSONObject(i)))
            if (c.has("states")) assertEquals("states $no", c.getString("states"), s.words.joinToString("") {
                if (it.state == WState.SHOWN && it.wrong) "r" else mapOf(WState.HIDDEN to "h", WState.SHOWN to "s", WState.BAD to "b", WState.SKIPPED to "k", WState.MISSED to "m").getValue(it.state) })
            // (Sorted: doubts dropped at one moment are written in any order on iOS.)
            if (c.has("log")) assertEquals("log $no", c.getJSONArray("log").let { a -> List(a.length()) { a.getString(it) } }.sorted(), log().sorted())
        }
        println("ears: ${lines.size} cases")
    }

    /** As ios/tools/nearby-word: a word heard as another that stands close by is red, the engine's slips are not. */
    @Test fun nearbyWord() {
        fun red(lines: List<String>, vararg heard: String): List<String> {
            val s = Session(); s.exactInput = true; s.load(TextItem(cat = "", title = "", lines = lines)); s.taskStarted()
            val f = PhonemeFeed(s.words)
            f.expected = { s.pos }; f.onTaskStart = { s.taskStarted() }; f.onWords = { w, x -> s.feed(w, x) }
            f.held = { s.pos < s.words.size && s.words[s.pos].state == WState.BAD }
            f.lenient = true; f.onGoOn = { p, read -> s.goOn(p, read) }; f.onBegin = { s.begin(it) }
            heard.forEach { f.hear(it) }; f.finish()
            return s.words.filter { it.wrong || it.state == WState.BAD }.map { it.txt }
        }
        val ask = "لاهممغفرليذنۥبلتۦ"; val say = "اللّهُمَّ اغْفِرْ لِيَ الذُّنُوبَ الَّتِي "
        val dua = listOf(say + "تَهْتِكُ العِصَمَ", say + "تُنْزِلُ النِّقَمَ", say + "تُغَيِّرُ النِّعَمَ", say + "تَحْبِسُ الدُّعاءَ")
        fun kumayl(a: String, b: String, c: String) = red(dua, ask, "تهتك", a, ask, "تنزل", b, ask, "تغير", c, ask, "تحبس", "دعاء")
        assertEquals(emptyList<String>(), kumayl("لعصب", "لنقم", "لنعم"))
        assertEquals(listOf("النِّقَمَ", "النِّعَمَ"), kumayl("لعصم", "لنعم", "لنقم"))
        assertEquals(emptyList<String>(), red(listOf("أَضاءَ لَهُ كُلُّ شَيْءٍ يا نوُرُ يا قُدُّوسُ يا أَوَّلَ الأَوَّلِينَ وَيا آخِرَ الآخرينَ"),
            "ءضاءلهكلشيء", "عۥلر", "ياقدس", "ياوللولين", "وياءاخرلءاخرين"))
    }
}
