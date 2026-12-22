package com.ahmad.tasmee3

import android.content.Context
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.text.font.FontFamily
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * The printed Madina mushaf's own letters: the King Fahd Complex's fonts, one per page, in which
 * every word is a glyph drawn as it stands on that page. A page's font (about 135 KB) is fetched
 * when its text is opened as pages, and kept; until it is there the page is drawn in the app's
 * font. The same as ios/Tasmee3/MushafFonts.swift.
 */
object MushafFonts {
    /** Pages whose font can be drawn with. */
    val ready = mutableStateMapOf<Int, FontFamily>()
    private val asked = HashSet<Int>()
    private val faces = HashMap<Int, Typeface>()
    private val work = Executors.newFixedThreadPool(4)

    /** A line's width in its page's font, at size 1. */
    fun width(page: Int, codes: List<String>): Float {
        val p = android.graphics.Paint().apply { typeface = faces[page] ?: return 0f; textSize = 100f }
        return codes.sumOf { p.measureText(it).toDouble() }.toFloat() / 100
    }

    /** Asks for a page's font: from the device if it was fetched before, else from the network. Main thread. */
    fun want(context: Context, page: Int) {
        if (page !in 1..604 || !asked.add(page)) return
        val dir = File(context.filesDir, "qcf").apply { mkdirs() }
        val file = File(dir, "p$page.ttf")
        work.execute {
            var font = load(file)
            if (font == null) runCatching {
                val tmp = File(dir, "p$page.tmp")
                val c = URL("https://verses.quran.foundation/fonts/quran/hafs/v1/ttf/p$page.ttf").openConnection() as HttpURLConnection
                c.connectTimeout = 15000; c.readTimeout = 30000
                try {
                    if (c.responseCode == 200) {
                        c.inputStream.use { i -> tmp.outputStream().use { o -> i.copyTo(o) } }
                        if (tmp.renameTo(file)) font = load(file)
                        // (Not a font after all: not kept, and asked for again another time.)
                        if (font == null) file.delete()
                    }
                } finally { c.disconnect(); tmp.delete() }
            }
            Handler(Looper.getMainLooper()).post { font?.let { faces[page] = it; ready[page] = FontFamily(it) } ?: asked.remove(page) }
        }
    }

    private fun load(file: File): Typeface? =
        if (file.length() > 1000) runCatching { Typeface.Builder(file).build() }.getOrNull() else null
}
