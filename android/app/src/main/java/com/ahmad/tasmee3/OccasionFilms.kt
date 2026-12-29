package com.ahmad.tasmee3

import android.content.Context
import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.Occasion
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDate

/**
 * The films of the pop-ups (films/ in the repository) are not in the app: each comes in the week before its day, and
 * goes after it. A day without a film, or whose film did not come, has the card the app draws. As iOS Films.
 */
object OccasionFilms {
    private const val ADDRESS = "https://tasmee3-films.ahmadalatiyah.workers.dev/"

    // (Not in the phone's backup: it can come again.)
    private fun dir(c: Context) = File(c.noBackupFilesDir, "films").apply { mkdirs() }
    private fun name(o: Occasion) = "occasion-${o.m}-${o.d}.mp4"

    fun of(c: Context, o: Occasion): File? = if (o.art != null) null else File(dir(c), name(o)).takeIf { it.exists() }

    /** Those of [today] and the seven days after it. */
    fun near(all: List<Occasion>, offset: Int, today: LocalDate = LocalDate.now()): List<String> {
        val days = (0L..7).map { Amal.hijri(today.plusDays(it), offset) }
        return all.filter { o -> o.kind != "amal" && o.art == null && days.any { it.m == o.m && it.d == o.d } }.map(::name)
    }

    @Synchronized fun fetch(c: Context, all: List<Occasion>, offset: Int) {
        val near = near(all, offset)
        dir(c).listFiles()?.filter { it.name !in near }?.forEach { it.delete() }
        for (f in near) {
            val file = File(dir(c), f)
            if (file.exists()) continue
            val tmp = File(dir(c), "$f.part")
            runCatching {
                val u = URL(ADDRESS + f).openConnection() as HttpURLConnection
                u.connectTimeout = 15000; u.readTimeout = 30000
                try {
                    // (No film for that day is a 404; a network's sign-in page is not a film.)
                    if (u.responseCode == 200 && u.contentType == "video/mp4") {
                        u.inputStream.use { i -> tmp.outputStream().use { o -> i.copyTo(o) } }
                        tmp.renameTo(file)
                    }
                } finally { u.disconnect(); tmp.delete() }
            }
        }
    }
}
