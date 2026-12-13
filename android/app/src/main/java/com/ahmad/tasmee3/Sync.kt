package com.ahmad.tasmee3

import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.arNum
import org.json.JSONArray
import org.json.JSONObject

// What an account keeps: how far the reader got in each text, and the texts they added.
// Each entry carries the time it last changed and the newer one wins. The same as
// ios/Tasmee3/Sync.swift; both apps read and write these two documents.

/** [t]: when it changed; 0 for what was here before signing in. */
data class Mark(val t: Long, val pos: Int, val done: Boolean, val weak: List<Int>) {
    fun same(o: Mark) = pos == o.pos && done == o.done && weak == o.weak
}

data class Last(val t: Long, val title: String)

/** The account's document `users/{uid}/data/progress`. */
data class ProgressDoc(val p: Map<String, Mark> = emptyMap(), val last: Last? = null) {
    /** [this] is the phone's. */
    fun merged(account: ProgressDoc, now: Long): ProgressDoc {
        val out = account.p.toMutableMap()
        for ((title, m) in p) {
            val o = account.p[title]
            if (o == null) out[title] = if (m.t == 0L) m.copy(t = now) else m
            else if (m.t == 0L) {
                // Read here before signing in: keep the furthest of the two.
                val both = Mark(now, maxOf(m.pos, o.pos), m.done || o.done, (m.weak + o.weak).distinct().sorted())
                out[title] = if (both.same(o)) o else both
            } else if (m.t > o.t) out[title] = m
        }
        val l = last?.takeIf { it.t > (account.last?.t ?: -1) }?.let { if (it.t == 0L) it.copy(t = now) else it }
        return ProgressDoc(out, l ?: account.last)
    }

    fun toJson(): String = JSONObject().put("p", JSONObject().also { all ->
        for ((title, m) in p) all.put(title, JSONObject().put("t", m.t).put("pos", m.pos).put("done", m.done).put("weak", JSONArray(m.weak)))
    }).also { if (last != null) it.put("last", JSONObject().put("t", last.t).put("title", last.title)) }.toString()

    companion object {
        /**
         * What the phone holds now. Entries that differ from [known] (what was last agreed with
         * the account) are dated [now]; with no [known] they are dated 0, "never shared".
         */
        fun local(here: Map<String, Mark>, last: String?, known: ProgressDoc?, now: Long): ProgressDoc {
            val t = if (known == null) 0L else now
            val out = HashMap<String, Mark>()
            for (title in here.keys + known?.p?.keys.orEmpty()) {
                val m = here[title] ?: Mark(0, 0, false, emptyList())
                val k = known?.p?.get(title)
                if (k != null && k.same(m)) out[title] = k
                else if (k != null || !m.same(Mark(0, 0, false, emptyList()))) out[title] = m.copy(t = t)
            }
            return ProgressDoc(out, last?.let { if (known?.last?.title == it) known.last else Last(t, it) })
        }

        fun parse(json: String): ProgressDoc {
            val o = JSONObject(json)
            val p = o.getJSONObject("p")
            return ProgressDoc(p.keys().asSequence().associateWith { k ->
                val m = p.getJSONObject(k)
                val w = m.getJSONArray("weak")
                Mark(m.getLong("t"), m.getInt("pos"), m.getBoolean("done"), List(w.length()) { w.getInt(it) })
            }, o.optJSONObject("last")?.let { Last(it.getLong("t"), it.getString("title")) })
        }
    }
}

/** No [lines]: the reader deleted it. */
data class Own(val t: Long, val cat: String?, val lines: List<String>?)

/** The account's document `users/{uid}/data/texts`. */
data class TextsDoc(val x: Map<String, Own> = emptyMap()) {
    fun merged(account: TextsDoc, now: Long): TextsDoc {
        val out = account.x.toMutableMap()
        for ((title, m) in x) {
            if (m.t != 0L) { if (m.t > (account.x[title]?.t ?: -1)) out[title] = m; continue }
            // Added here before signing in. A different text of the same name is kept beside it.
            var name = title
            var n = 2
            while (out[name]?.lines.let { it != null && it != m.lines }) name = "$title (${arNum(n++)})"
            if (out[name]?.lines == null) out[name] = m.copy(t = now)
        }
        return TextsDoc(out)
    }

    /** The reader's list with this in it: those in [here] keep their order, the rest follow. */
    fun items(here: List<TextItem>): List<TextItem> {
        val kept = here.mapNotNull { i -> x[i.title]?.lines?.let { TextItem(x[i.title]?.cat ?: i.cat, i.title, it) } }
        val had = here.map { it.title }.toSet()
        return kept + x.entries.filter { it.key !in had }.sortedWith(compareBy({ it.value.t }, { it.key }))
            .mapNotNull { (title, o) -> o.lines?.let { TextItem(o.cat ?: MINE, title, it) } }
    }

    fun toJson(): String = JSONObject().put("x", JSONObject().also { all ->
        for ((title, o) in x) all.put(title, JSONObject().put("t", o.t).also { j ->
            if (o.cat != null) j.put("cat", o.cat)
            if (o.lines != null) j.put("lines", JSONArray(o.lines))
        })
    }).toString()

    companion object {
        fun local(here: List<TextItem>, known: TextsDoc?, now: Long): TextsDoc {
            val out = HashMap<String, Own>()
            for (i in here) {
                val k = known?.x?.get(i.title)
                out[i.title] = if (k != null && k.cat == i.cat && k.lines == i.lines) k else Own(if (known == null) 0 else now, i.cat, i.lines)
            }
            for ((title, k) in known?.x.orEmpty()) if (title !in out) out[title] = if (k.lines == null) k else Own(now, null, null)
            return TextsDoc(out)
        }

        fun parse(json: String): TextsDoc {
            val x = JSONObject(json).getJSONObject("x")
            return TextsDoc(x.keys().asSequence().associateWith { k ->
                val o = x.getJSONObject(k)
                Own(o.getLong("t"), if (o.has("cat")) o.getString("cat") else null, o.optJSONArray("lines")?.let { a -> List(a.length()) { a.getString(it) } })
            })
        }
    }
}
