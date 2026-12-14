package com.ahmad.tasmee3

import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.ahmad.tasmee3.core.AR
import com.ahmad.tasmee3.core.HadithAsk
import com.ahmad.tasmee3.core.HadithQuestion
import com.ahmad.tasmee3.core.QuizCard
import org.json.JSONArray
import org.json.JSONObject
import java.util.TimeZone
import kotlin.math.pow
import kotlin.random.Random

// Learning narrations by heart: the forty the reader set out to learn, when each known one
// comes back, and the questions about them. The same rules as ios/Tasmee3/HadithPlan.swift.

/**
 * When a known narration is to be recited again: after a day, then three, a week, a month.
 * [t]: when it changed (ms), for the account; [step]: which of the gaps it is in; [due]: the
 * day it comes back, counted as in [today].
 */
data class Recall(val t: Long, val step: Int, val due: Int) {
    companion object {
        val gaps = listOf(1, 3, 7, 30)

        fun today(): Int = System.currentTimeMillis().let { Math.floorDiv(it + TimeZone.getDefault().getOffset(it), 86_400_000L).toInt() }

        /** After reciting it; null: nothing changes, it was right but not yet due. */
        fun after(r: Recall?, right: Boolean, today: Int, now: Long): Recall? {
            if (r != null && right) {
                if (r.due > today) return null
                val step = minOf(r.step + 1, gaps.size - 1)
                return Recall(now, step, today + gaps[step])
            }
            return Recall(now, 0, today + gaps[0])
        }

        fun toJson(all: Map<String, Recall>) = JSONObject().also { o ->
            for ((title, r) in all) o.put(title, JSONObject().put("t", r.t).put("step", r.step).put("due", r.due))
        }

        fun parse(o: JSONObject?): Map<String, Recall> = o?.let {
            it.keys().asSequence().associateWith { k -> it.getJSONObject(k).let { r -> Recall(r.getLong("t"), r.getInt("step"), r.getInt("due")) } }
        }.orEmpty()
    }
}

/** The narrations chosen to learn, in order. [round]: 1 for the first forty; those already known count in the first only. */
data class HadithPlan(val t: Long, val titles: List<String>, val round: Int) {
    fun toJson(): JSONObject = JSONObject().put("t", t).put("titles", JSONArray(titles)).put("round", round)

    companion object {
        const val SIZE = 40

        fun parse(o: JSONObject?): HadithPlan? = o?.let {
            val a = it.getJSONArray("titles")
            HadithPlan(it.getLong("t"), List(a.length()) { i -> a.getString(i) }, it.getInt("round"))
        }

        /** Up to forty of [pool]: what is known first, then from each category in turn. */
        fun pick(pool: List<Hadith>, round: Int, known: (String) -> Boolean): List<String> {
            val (done, new) = pool.partition { known(it.title) }
            return ((if (round == 1) done else emptyList()) + inTurn(new)).take(SIZE).map { it.title }
        }

        private fun inTurn(list: List<Hadith>): List<Hadith> {
            val by = list.groupBy { it.cat }.values
            return (0 until (by.maxOfOrNull { it.size } ?: 0)).flatMap { i -> by.mapNotNull { it.getOrNull(i) } }
        }
    }
}

/** What the phone keeps of all this; the screens watch it. */
class HadithStore(private val d: SharedPreferences) {
    private var recallNow by mutableStateOf(runCatching { Recall.parse(d.getString("recall", null)?.let(::JSONObject)) }.getOrDefault(emptyMap()))
    private var planNow by mutableStateOf(runCatching { HadithPlan.parse(d.getString("plan", null)?.let(::JSONObject)) }.getOrNull())

    var recall: Map<String, Recall>
        get() = recallNow
        set(v) { recallNow = v; d.edit().putString("recall", Recall.toJson(v).toString()).apply() }
    var plan: HadithPlan?
        get() = planNow
        set(v) { planNow = v; d.edit().apply { if (v == null) remove("plan") else putString("plan", v.toJson().toString()) }.apply() }

    /** Of the [known] ones those whose day has come, the longest waiting first. */
    fun due(known: List<Hadith>): List<Hadith> {
        val today = Recall.today()
        return known.filter { (recall[it.title]?.due ?: 0) <= today }.sortedBy { recall[it.title]?.due ?: 0 }
    }

    /** A narration was recited from memory. */
    fun recited(title: String, right: Boolean) {
        Recall.after(recall[title], right, Recall.today(), System.currentTimeMillis())?.let { recall = recall + (title to it) }
    }
}

object HadithQuiz {
    /**
     * One question about each of up to [count] of the known narrations, those that are still
     * weak more often than the rest.
     */
    fun make(known: List<Hadith>, all: List<Hadith>, count: Int, asks: Int, recall: Map<String, Recall>, weak: (String) -> Boolean): List<QuizCard> {
        val kinds = HadithAsk.entries.filter { asks and it.bit != 0 }
        if (kinds.isEmpty()) return emptyList()
        fun weight(h: Hadith) = 4.0 - minOf(3, recall[h.title]?.step ?: 0) + (if (weak(h.title)) 3 else 0)
        val order = known.map { it to Random.nextDouble(0.0001, 1.0).pow(1 / weight(it)) }.sortedByDescending { it.second }.map { it.first }
        // The kinds in turn, so a short test has some of each.
        val first = kinds.indices.random()
        return order.take(count).mapIndexed { i, h -> card(h, kinds[(first + i) % kinds.size], all) }
    }

    fun card(h: Hadith, ask: HadithAsk, all: List<Hadith>): QuizCard {
        val names = if (ask != HadithAsk.WHO) emptyList()
            else ((all.map { it.by }.toSet() - h.by).shuffled().take(3) + h.by).shuffled()
        return QuizCard(h.item, 0..0, if (ask == HadithAsk.REST) opening(h, all) else 0, HadithQuestion(h.by, h.text, ask, names))
    }

    /** How many words to show: up to three, or as many as tell it apart from the others. */
    fun opening(h: Hadith, all: List<Hadith>): Int {
        fun norms(x: Hadith) = x.text.split(" ").map { AR.norm(it) }.filter { it.isNotEmpty() }
        val mine = norms(h)
        val others = all.filter { it.title != h.title }.map(::norms)
        var n = (mine.size / 3).coerceIn(1, 3)
        while (n < mine.size - 2 && others.any { it.take(n) == mine.take(n) }) n += 1
        return n
    }
}
