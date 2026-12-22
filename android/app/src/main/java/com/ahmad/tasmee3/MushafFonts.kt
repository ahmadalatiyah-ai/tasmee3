package com.ahmad.tasmee3

import android.content.Context
import android.graphics.Typeface
import android.net.ConnectivityManager
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.text.font.FontFamily
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs

/**
 * The printed Madina mushaf's own letters: the King Fahd Complex's fonts, one per page, in which
 * every word is a glyph drawn as it stands on that page. A page's font (about 135 KB) is fetched
 * when its text is opened as pages, and the rest one by one behind it ([fetchRest]), and kept; until it is there the page is drawn in the app's
 * font. The same as ios/Tasmee3/MushafFonts.swift.
 */
object MushafFonts {
    /** Pages whose font can be drawn with. */
    val ready = mutableStateMapOf<Int, FontFamily>()
    private val asked = HashSet<Int>()
    private val faces = HashMap<Int, Typeface>()
    private val work = Executors.newFixedThreadPool(4)
    private val behind = Executors.newSingleThreadExecutor()
    private val fetchingRest = AtomicBoolean()

    /** The page asked for last: the rest are fetched from it outwards. */
    @Volatile private var near = 1

    /** A line's width in its page's font, at size 1. */
    fun width(page: Int, codes: List<String>): Float {
        val p = android.graphics.Paint().apply { typeface = faces[page] ?: return 0f; textSize = 100f }
        return codes.sumOf { p.measureText(it).toDouble() }.toFloat() / 100
    }

    /** Asks for a page's font: from the device if it was fetched before, else from the network. Main thread. */
    fun want(context: Context, page: Int) {
        if (page !in 1..604 || !asked.add(page)) return
        near = page
        val file = File(dir(context), "p$page.ttf")
        work.execute {
            val font = load(file) ?: if (fetch(file, page, "tmp")) load(file) else null
            Handler(Looper.getMainLooper()).post { font?.let { faces[page] = it; ready[page] = FontFamily(it) } ?: asked.remove(page) }
        }
        fetchRest(context)
    }

    private fun prefs(context: Context) = context.getSharedPreferences("ui", Context.MODE_PRIVATE)

    fun onMobile(context: Context): Boolean = prefs(context).getBoolean("mushafOnMobile", false)

    /** What the reader answered to fetching them all (90 MB) on mobile data. */
    fun onMobile(context: Context, yes: Boolean) {
        prefs(context).edit().putBoolean("mushafOnMobile", yes).apply()
        fetchRest(context)
    }

    /** The Qur'an was entered: its pages begin to come. True when on mobile data and the reader is to be asked first. */
    fun enter(context: Context): Boolean {
        val net = context.getSystemService(ConnectivityManager::class.java)
        if (net.activeNetwork != null && net.isActiveNetworkMetered && !prefs(context).contains("mushafOnMobile") &&
            (1..604).any { !File(dir(context), "p$it.ttf").exists() }) return true
        fetchRest(context)
        return false
    }

    /** Fetches every page not on the device yet, one at a time. A failure ends it; the next call goes on from there. */
    private fun fetchRest(context: Context) {
        val app = context.applicationContext
        if (!fetchingRest.compareAndSet(false, true)) return
        behind.execute {
            val net = app.getSystemService(ConnectivityManager::class.java)
            val dir = dir(app)
            val left = (1..604).filterTo(HashSet()) { !File(dir, "p$it.ttf").exists() }
            while (left.isNotEmpty() && (!net.isActiveNetworkMetered || onMobile(app))) {
                val page = left.minBy { abs(it - near) }
                val file = File(dir, "p$page.ttf")
                if (!file.exists() && !fetch(file, page, "rest")) break
                left -= page
            }
            fetchingRest.set(false)
        }
    }

    private fun dir(context: Context) = File(context.filesDir, "qcf").apply { mkdirs() }

    /** Puts a page's font on the device, whole or not at all. */
    private fun fetch(file: File, page: Int, part: String): Boolean {
        val tmp = File(file.parentFile, "p$page.$part")
        return runCatching {
            val c = URL("https://verses.quran.foundation/fonts/quran/hafs/v1/ttf/p$page.ttf").openConnection() as HttpURLConnection
            c.connectTimeout = 15000; c.readTimeout = 30000
            try {
                if (c.responseCode != 200) return@runCatching false
                c.inputStream.use { i -> tmp.outputStream().use { o -> i.copyTo(o) } }
                // (A page of a network's sign-in in place of the font is not kept.)
                load(tmp) != null && tmp.renameTo(file)
            } finally { c.disconnect(); tmp.delete() }
        }.getOrDefault(false)
    }

    private fun load(file: File): Typeface? =
        if (file.length() > 1000) runCatching { Typeface.Builder(file).build() }.getOrNull() else null
}
