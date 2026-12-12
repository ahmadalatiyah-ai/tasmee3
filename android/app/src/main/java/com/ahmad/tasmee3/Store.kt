package com.ahmad.tasmee3

import android.content.Context
import android.content.SharedPreferences
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.WState
import org.json.JSONArray

/** Where each text was left and which words were hard, kept between launches. */
class Progress(context: Context) {
    private val d: SharedPreferences = context.getSharedPreferences("progress", Context.MODE_PRIVATE)

    fun pos(title: String) = d.getInt("pos.$title", 0)
    fun done(title: String) = d.getBoolean("done.$title", false)
    val last: String? get() = d.getString("lastTitle", null)

    fun save(title: String, pos: Int, total: Int) {
        d.edit().apply {
            putInt("pos.$title", pos)
            putString("lastTitle", title)
            if (total > 0 && pos >= total) putBoolean("done.$title", true)
        }.apply()
    }

    fun clear(title: String) = d.edit().remove("pos.$title").remove("done.$title").apply()

    /** Words (index in the whole text) the reader struggled with last time. */
    fun weak(title: String): Set<Int> =
        d.getStringSet("weak.$title", null).orEmpty().mapNotNull { it.toIntOrNull() }.toSet()

    /** Words that were hard this time join the weak set; words read cleanly leave it. */
    fun recordWeak(s: Session) {
        val weak = s.weakIDs.toSet()
        val read = s.words.take(s.pos).filter { !it.opt && !it.prior }
        val hard = read.filter { it.id in weak }.map { it.gid }
        val clean = read.filter { it.id !in weak && it.state == WState.SHOWN }.map { it.gid }
        if (hard.isEmpty() && clean.isEmpty()) return
        val now = weak(s.title) - clean.toSet() + hard
        d.edit().putStringSet("weak.${s.title}", now.map { it.toString() }.toSet()).apply()
    }
}

object Texts {
    // Hidden for now at the owner's request, as on iOS; the texts stay in texts.json.
    private val hidden = setOf("دعاء الجوشن الكبير", "دعاء ابي حمزة الثمالي")

    fun bundled(context: Context): List<TextItem> =
        parse(context.assets.open("texts.json").bufferedReader().use { it.readText() }).filter { it.title !in hidden }

    fun parse(json: String): List<TextItem> {
        val a = JSONArray(json)
        return List(a.length()) { i ->
            val o = a.getJSONObject(i)
            val l = o.getJSONArray("lines")
            TextItem(o.getString("cat"), o.getString("title"), List(l.length()) { l.getString(it) })
        }
    }
}
