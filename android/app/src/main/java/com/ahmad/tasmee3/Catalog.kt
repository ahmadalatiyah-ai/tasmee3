package com.ahmad.tasmee3

import android.content.Context
import com.ahmad.tasmee3.core.TextItem
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * The app's Firestore database, over plain HTTPS. Who may do what is in
 * firebase/firestore.rules; the key only names the project.
 */
object Cloud {
    /** Debug builds can be pointed at the emulator (see SayReceiver). */
    var base = "https://firestore.googleapis.com/v1/projects/tasmee3-4541c"

    private fun open(path: String, query: String = "") =
        (URL("$base/databases/(default)/documents/$path?key=AIzaSyDaZB-0xZphXV96QTBnhEGp_yvY_D09DzQ$query").openConnection() as HttpURLConnection)
            .apply { connectTimeout = 15_000; readTimeout = 20_000; useCaches = false }

    /** One text field of a document; null when there is no such document or no connection. */
    fun text(path: String, field: String): String? = runCatching {
        val c = open(path)
        try {
            if (c.responseCode != 200) return null
            JSONObject(c.inputStream.bufferedReader().use { it.readText() }).getJSONObject("fields").getJSONObject(field).getString("stringValue")
        } finally { c.disconnect() }
    }.getOrNull()

    /** True once the document is there, now or from an earlier try. */
    fun create(collection: String, id: String, fields: JSONObject): Boolean = runCatching {
        val c = open(collection, "&documentId=$id")
        try {
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(JSONObject().put("fields", fields).toString().toByteArray()) }
            c.responseCode == 200 || c.responseCode == 409
        } finally { c.disconnect() }
    }.getOrDefault(false)
}

/**
 * The app's texts: those it came with, until a list has been published from the control
 * panel (admin/); then that list, kept on the phone. The same as ios/Tasmee3/Catalog.swift.
 */
class Catalog(private val context: Context) {
    /** [old]: titles it had before, whose saved progress is carried over. */
    class Entry(val text: TextItem, val old: List<String>)
    private class Saved(val v: Int, val items: List<Entry>)

    private val file = File(context.filesDir, "catalog.json")
    private var checked = 0L

    private fun saved(): Saved? = runCatching {
        val o = JSONObject(file.readText())
        val a = o.getJSONArray("items")
        Saved(o.getInt("v"), List(a.length()) { i ->
            val e = a.getJSONObject(i)
            Entry(TextItem(e.getString("cat"), e.getString("title"), e.getJSONArray("lines").strings()), e.optJSONArray("old").strings())
        })
    }.getOrNull()?.takeIf { it.items.isNotEmpty() }

    fun load(): List<Entry> = saved()?.items ?: Texts.bundled(context).map { Entry(it, emptyList()) }

    /**
     * Looks for a newer list and keeps it on the phone, whole or not at all. Only texts the
     * phone doesn't have are fetched. True when there is something new to show.
     */
    @Synchronized
    fun update(): Boolean = runCatching {
        val now = System.currentTimeMillis()
        if (now - checked in 0 until 300_000) return false
        val new = JSONObject(Cloud.text("published/current", "json") ?: return false)
        val list = new.getJSONArray("items")
        val have = saved()
        if (list.length() == 0 || new.getInt("v") == have?.v) { checked = now; return false }
        val bodies = HashMap<String, List<String>>()
        for (t in Texts.shipped(context) + have?.items.orEmpty().map { it.text }) bodies[hash(t.lines.joinToString("\n"))] = t.lines
        val out = JSONArray()
        for (n in 0 until list.length()) {
            val i = list.getJSONObject(n)
            val h = i.getString("hash")
            val lines = bodies.getOrPut(h) {
                (Cloud.text("bodies/$h", "text")?.takeIf { hash(it) == h } ?: return false).split("\n")
            }
            out.put(JSONObject().put("cat", i.getString("cat")).put("title", i.getString("title")).put("lines", JSONArray(lines))
                .put("old", i.optJSONArray("old") ?: JSONArray()))
        }
        val next = File(file.path + ".new")
        next.writeText(JSONObject().put("v", new.getInt("v")).put("items", out).toString())
        next.renameTo(file).also { if (it) checked = now }
    }.getOrDefault(false)

    private fun JSONArray?.strings() = if (this == null) emptyList() else List(length()) { getString(it) }

    companion object {
        /** Must match hashOf in admin/admin.js. */
        fun hash(text: String) = MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }.take(32)
    }
}
