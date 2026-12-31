package com.ahmad.tasmee3

import java.util.concurrent.Callable
import java.util.concurrent.Executors
import com.ahmad.tasmee3.core.Sections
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

    /** Before Firebase's sign-in services; the emulator's address in tests. */
    var authBase = "https://"
    private const val KEY = "AIzaSyDaZB-0xZphXV96QTBnhEGp_yvY_D09DzQ"

    private const val DOCS = "databases/(default)/documents"

    private fun open(path: String, query: String = "") = connect("$base/$DOCS/$path?key=$KEY$query")

    private fun connect(url: String) =
        (URL(url).openConnection() as HttpURLConnection)
            .apply { connectTimeout = 15_000; readTimeout = 20_000; useCaches = false }

    /** As the signed-in reader: the answer's code and body. Null when there is no connection. */
    fun send(method: String, path: String, token: String): Pair<Int, String>? = runCatching {
        val c = open(path)
        c.requestMethod = method
        c.setRequestProperty("Authorization", "Bearer $token")
        exchange(c, null)
    }.getOrNull()

    /**
     * Writes the document's `json`, if it is still as it was at [version] (null: not there yet).
     * Through `:commit`, since HttpURLConnection knows no PATCH.
     */
    fun write(path: String, json: String, version: String?, token: String): Int? = runCatching {
        val c = connect("$base/$DOCS:commit?key=$KEY")
        c.setRequestProperty("Authorization", "Bearer $token")
        val doc = JSONObject().put("name", base.substringAfter("/v1/") + "/$DOCS/$path")
            .put("fields", JSONObject().put("json", JSONObject().put("stringValue", json)))
        val still = if (version != null) JSONObject().put("updateTime", version) else JSONObject().put("exists", false)
        exchange(c, JSONObject().put("writes", JSONArray().put(JSONObject().put("update", doc).put("currentDocument", still))).toString()).first
    }.getOrNull()

    /** Writes the whole document, whatever was there. Text and whole numbers only. */
    fun put(path: String, fields: Map<String, Any>, token: String): Boolean = runCatching {
        val c = connect("$base/$DOCS:commit?key=$KEY")
        c.setRequestProperty("Authorization", "Bearer $token")
        val values = JSONObject()
        for ((k, v) in fields) values.put(k, JSONObject().put(if (v is Long) "integerValue" else "stringValue", v.toString()))
        val doc = JSONObject().put("name", base.substringAfter("/v1/") + "/$DOCS/$path").put("fields", values)
        exchange(c, JSONObject().put("writes", JSONArray().put(JSONObject().put("update", doc))).toString()).first == 200
    }.getOrDefault(false)

    /** Firebase's sign-in services: `identitytoolkit.googleapis.com/…`. */
    fun auth(path: String, body: String): Pair<Int, String>? = runCatching {
        val c = connect("$authBase$path?key=$KEY")
        // The language of the messages Firebase sends.
        c.setRequestProperty("X-Firebase-Locale", "ar")
        exchange(c, body)
    }.getOrNull()

    private fun exchange(c: HttpURLConnection, body: String?): Pair<Int, String> = try {
        if (body != null) {
            c.doOutput = true
            c.setRequestProperty("Content-Type", "application/json")
            c.outputStream.use { it.write(body.toByteArray()) }
        }
        val code = c.responseCode
        code to ((if (code < 400) c.inputStream else c.errorStream)?.bufferedReader()?.use { it.readText() }.orEmpty())
    } finally { c.disconnect() }

    /** One text field of a document; null when there is no such document or no connection. */
    fun text(path: String, field: String): String? = runCatching {
        val c = open(path)
        try {
            if (c.responseCode != 200) return null
            JSONObject(c.inputStream.bufferedReader().use { it.readText() }).getJSONObject("fields").getJSONObject(field).getString("stringValue")
        } finally { c.disconnect() }
    }.getOrNull()

    /**
     * A report to the control panel, written together with the count it takes (firestore.rules: so many
     * an hour, and a few offered texts a day). True once it is there, now or from an earlier try.
     */
    fun report(id: String, fields: JSONObject): Boolean = runCatching {
        val root = base.substringAfter("/v1/") + "/$DOCS"
        var now = System.currentTimeMillis()
        repeat(2) {
            val bucket = bucket(fields.has("body"), now)
            val write = JSONObject().put("update", JSONObject().put("name", "$root/reports/$id").put("fields", fields))
                .put("currentDocument", JSONObject().put("exists", false))
            val count = JSONObject().put("update", JSONObject().put("name", "$root/quota/$bucket")
                .put("fields", JSONObject().put("last", JSONObject().put("stringValue", id))))
                .put("updateMask", JSONObject().put("fieldPaths", JSONArray().put("last")))
                .put("updateTransforms", JSONArray().put(JSONObject().put("fieldPath", "n").put("increment", JSONObject().put("integerValue", "1"))))
            val c = connect("$base/$DOCS:commit?key=$KEY")
            val server = try {
                if (exchange(c, JSONObject().put("writes", JSONArray().put(write).put(count)).toString()).first == 200) return true
                c.date
            } finally { c.disconnect() }
            // Refused because it is there already? (Only a report that is there may not be asked after;
            // the second question guards against rules that refuse every one.)
            if (status("reports/$id") == 403 && status("reports/$id-") == 404) return true
            // The phone's clock is wrong: once more, by the server's.
            if (server == 0L || bucket(fields.has("body"), server) == bucket) return false
            now = server
        }
        false
    }.getOrDefault(false)

    private fun bucket(offer: Boolean, at: Long) = if (offer) "b${at / 86_400_000}" else "h${at / 3_600_000}"

    private fun status(path: String): Int { val c = open(path); return try { c.responseCode } finally { c.disconnect() } }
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

    fun load(): List<Entry> {
        // A published list carries no notes: each text takes the ones the app came with, while its lines still match.
        // A list published before a correction (`was`) gives way to the corrected lines.
        val came = Texts.shipped(context).associateBy { it.title }
        val list = saved()?.items?.map { e ->
            val c = came[e.text.title] ?: e.old.firstNotNullOfOrNull { came[it] }
            when {
                c == null -> e
                c.was?.contains(hash(e.text.lines.joinToString("\n"))) == true -> Entry(e.text.copy(lines = c.lines, notes = c.notes), e.old)
                c.notes != null && c.lines.size == e.text.lines.size -> Entry(e.text.copy(notes = c.notes), e.old)
                else -> e
            }
        } ?: Texts.bundled(context).map { Entry(it, emptyList()) }
        val have = list.map { it.text.title }.toSet()
        val place = Sections.parsePlace(runCatching { context.assets.open("sections.json").bufferedReader().use { it.readText() } }.getOrDefault("{}"))
        return Sections.place(list + (Texts.haqiba(context) + Texts.sahifa(context) + Texts.quran(context)).filter { it.title !in have }.map { Entry(it, emptyList()) },
            { it.text }, { e, t -> Entry(t, e.old) }, place)
    }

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
        // What the phone lacks is asked for together, not one after another.
        val missing = (0 until list.length()).map { list.getJSONObject(it).getString("hash") }.distinct().filter { it !in bodies }
        val pool = Executors.newFixedThreadPool(6)
        try {
            missing.map { h -> h to pool.submit(Callable { Cloud.text("bodies/$h", "text")?.takeIf { hash(it) == h } }) }
                .forEach { (h, t) -> bodies[h] = (t.get() ?: return false).split("\n") }
        } finally { pool.shutdownNow() }
        val out = JSONArray()
        for (n in 0 until list.length()) {
            val i = list.getJSONObject(n)
            val lines = bodies.getValue(i.getString("hash"))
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
