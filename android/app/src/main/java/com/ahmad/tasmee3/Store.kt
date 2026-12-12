package com.ahmad.tasmee3

import android.content.Context
import android.content.SharedPreferences
import com.ahmad.tasmee3.core.Session
import com.ahmad.tasmee3.core.TextItem
import com.ahmad.tasmee3.core.WState
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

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

    /** Grows whenever weak words are saved, so screens showing them can look again. */
    var weakVersion by mutableIntStateOf(0)
        private set

    /**
     * Words that were hard this time join the weak set; words read cleanly leave it.
     * [stuck]: also the word at the cursor, when the reader gave up there.
     */
    fun recordWeak(s: Session, stuck: Boolean = false) {
        val weak = s.weakIDs.toSet()
        val read = s.words.take(s.pos).filter { !it.opt && !it.prior }
        val hard = read.filter { it.id in weak }.map { it.gid } +
            listOfNotNull(if (stuck) s.words.getOrNull(s.pos)?.gid else null)
        val clean = read.filter { it.id !in weak && it.state == WState.SHOWN }.map { it.gid }
        if (hard.isEmpty() && clean.isEmpty()) return
        val now = weak(s.title) - clean.toSet() + hard
        d.edit().putStringSet("weak.${s.title}", now.map { it.toString() }.toSet()).apply()
        weakVersion += 1
    }
}

/** The reader's choices, kept between launches and watched by the screens. */
class Settings(context: Context) {
    private val d: SharedPreferences = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    var fontSize by Kept(27, d::getInt) { k, v -> putInt(k, v) }
    var tashkeel by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var haptics by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    /** Show words only when their segment is finished, instead of one by one. */
    var bySentence by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    var highlightWeak by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var useHints by Kept(true, d::getBoolean) { k, v -> putBoolean(k, v) }
    var offline by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    var autoSkip by Kept(false, d::getBoolean) { k, v -> putBoolean(k, v) }
    var quizCount by Kept(10, d::getInt) { k, v -> putInt(k, v) }
    var quizLength by Kept(1, d::getInt) { k, v -> putInt(k, v) }

    private inner class Kept<T>(
        private val default: T,
        private val get: (String, T) -> T,
        private val put: SharedPreferences.Editor.(String, T) -> Unit,
    ) : ReadWriteProperty<Settings, T> {
        private var state = mutableStateOf<T?>(null)
        override fun getValue(thisRef: Settings, property: KProperty<*>): T = state.value ?: get(property.name, default)
        override fun setValue(thisRef: Settings, property: KProperty<*>, value: T) {
            state.value = value
            d.edit().apply { put(property.name, value) }.apply()
        }
    }
}

/** Texts the reader added in the app. */
class UserTexts(context: Context) {
    private val file = File(context.filesDir, "user-texts.json")

    fun load(): List<TextItem> = runCatching { Texts.parse(file.readText()) }.getOrDefault(emptyList())

    fun save(items: List<TextItem>) {
        val a = JSONArray()
        for (t in items) a.put(JSONObject().put("cat", t.cat).put("title", t.title).put("lines", JSONArray(t.lines)))
        // Written beside and then swapped in, so a crash half-way can't lose the texts.
        val next = File(file.path + ".new")
        next.writeText(a.toString())
        next.renameTo(file)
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
