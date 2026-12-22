package com.ahmad.tasmee3

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.Shader
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.Config
import com.ahmad.tasmee3.core.Streak
import com.ahmad.tasmee3.core.Sun
import com.ahmad.tasmee3.core.Today
import com.ahmad.tasmee3.core.WidgetData
import java.util.Calendar
import java.util.TimeZone
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/** Writes what the widgets show ([WidgetData]) and has them drawn again. */
object WidgetFeed {
    private fun prefs(c: Context) = c.getSharedPreferences("widget", Context.MODE_PRIVATE)
    fun today(now: Long = System.currentTimeMillis()) = WidgetData.dayNumber(now, TimeZone.getDefault().getOffset(now))
    fun load(c: Context) = WidgetData.parse(prefs(c).getString("json", null))

    /** Called as progress is saved: the day counts toward the days in a row, and the words gained are added. */
    fun recited(c: Context, gain: Int) {
        val d = prefs(c); val today = today()
        d.edit().putInt("streak", Streak.next(d.getInt("streak", 0), d.getInt("streakDay", 0), today)).putInt("streakDay", today)
            .apply { if (gain > 0) putInt("words", d.getInt("words", 0) + gain) }.apply()
    }

    fun refresh(model: AppModel) {
        val c = model.getApplication<android.app.Application>(); val texts = model.texts
        if (texts.isEmpty()) return
        val cfg = model.config; val d = prefs(c)
        val zone = java.time.ZoneId.systemDefault(); val from = java.time.LocalDate.now()
        // (Eight: the evening of the seventh shows the eighth's occasion.)
        val days = (0 until 8).map { k ->
            // Today as it is now (before dawn the night is still the one before); the days after, at noon.
            val cal = Calendar.getInstance().apply { if (k > 0) { add(Calendar.DAY_OF_YEAR, k); set(Calendar.HOUR_OF_DAY, 12) } }
            val h = Amal.day(model.amal, model.hijriOffset, k).day
            val said = if (model.off("hadith")) null
                else Config.hadithOfDay(model.hadiths.all.map { it.title }, cfg?.hadithDay, cal.timeInMillis)?.let { t -> model.hadiths.all.firstOrNull { it.title == t } }
            WidgetData.Day(Today.days[cal.get(Calendar.DAY_OF_WEEK) - 1],
                Today.items("all", texts, cal, cfg?.todayHide.orEmpty(), cfg?.todayExtra.orEmpty(), h.m, h.d).take(3).map { it.first to it.second.title },
                said?.let { it.by to it.text }, h.text,
                if (!model.settings.occasionThemes || model.off("occasions")) null
                else model.occasions.firstOrNull { it.kind != "amal" && it.m == h.m && it.d == h.d }?.let { it.title to (it.kind != "sorrow") },
                Sun.maghrib(from.plusDays(k.toLong()), zone, model.zones) * 1000)
        }
        val p = model.progress
        val last = p.last?.takeIf { t -> p.pos(t) > 0 && !p.done(t) && texts.any { it.title == t } }
            ?.let { WidgetData.Last(it, p.pos(it), maxOf(p.pos(it), model.wordCounts[it] ?: 0)) }
        d.edit().putString("json", WidgetData(today(), days, last, d.getInt("streak", 0), d.getInt("streakDay", 0), d.getInt("words", 0)).json()).apply()
        redraw(c)
    }

    fun redraw(c: Context) {
        val m = AppWidgetManager.getInstance(c)
        for (p in listOf(SmallWidget::class.java, MediumWidget::class.java, LargeWidget::class.java))
            draw(c, m, m.getAppWidgetIds(ComponentName(c, p)), p)
    }

    private fun open(c: Context, link: String): PendingIntent =
        PendingIntent.getActivity(c, 0, Intent(Intent.ACTION_VIEW, Uri.parse(link), c, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    fun textLink(title: String) = "tasmee3://text?t=" + Uri.encode(title)

    fun draw(c: Context, m: AppWidgetManager, ids: IntArray, kind: Class<*>) {
        if (ids.isEmpty()) return
        val data = load(c); val now = System.currentTimeMillis()
        for (id in ids) {
            // Its size held upright, as the home screen gives it.
            val o = m.getAppWidgetOptions(id)
            m.updateAppWidget(id, view(c, data, now, kind, o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH), o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)))
        }
        // Again a little after midnight, for the next day's rows, or at maghrib, when an occasion begins or ends
        // (an alarm that need not be exact asks no permission).
        val midnight = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, 1); set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 5) }.timeInMillis
        val at = data?.day(today(now))?.maghrib?.takeIf { it > now }?.let { minOf(it + 1000, midnight) } ?: midnight
        val again = PendingIntent.getBroadcast(c, 0, Intent(c, SmallWidget::class.java).setAction(AGAIN), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        c.getSystemService(AlarmManager::class.java)?.set(AlarmManager.RTC, at, again)
    }

    /** The widget as it stands at [now]; [width] and [height] in dp, 0 when the home screen has not said. */
    fun view(c: Context, data: WidgetData?, now: Long, kind: Class<*>, width: Int = 0, height: Int = 0): RemoteViews {
        val day = data?.day(today(now))
        val large = kind == LargeWidget::class.java; val wide = kind == MediumWidget::class.java
        val v = RemoteViews(c.packageName, if (wide) R.layout.widget_wide else if (large) R.layout.widget_col else R.layout.widget_small)
        fun show(id: Int, on: Boolean) = v.setViewVisibility(id, if (on) View.VISIBLE else View.GONE)
        show(R.id.w_empty, day == null); show(R.id.w_body, day != null)
        v.setOnClickPendingIntent(R.id.w_root, open(c, "tasmee3://home"))
        if (day != null) {
            val occasion = data.occasion(today(now), now)
            // Black from maghrib of the eve of a day of sorrow until its own maghrib.
            val sorrow = occasion?.second == false
            v.setImageViewBitmap(R.id.w_ground, WidgetGround.draw(if (width > 0) width else if (large || wide) 330 else 150, if (height > 0) height else if (large) 340 else 150, occasion?.second))
            val accent = if (sorrow) 0xFFDBDBDB.toInt() else c.getColor(R.color.w_gold); val soft = if (sorrow) 0xFFA8A8A8.toInt() else c.getColor(R.color.w_sub)
            v.setTextViewText(R.id.w_num, day.hijri.substringBefore(' ')); v.setTextViewText(R.id.w_month, day.hijri.substringAfter(' ', ""))
            v.setTextViewText(R.id.w_day, day.name); v.setTextColor(R.id.w_num, accent); v.setTextColor(R.id.w_day, soft)
            show(R.id.w_occ, occasion != null)
            if (large) show(R.id.w_vline, occasion != null) else if (!wide) show(R.id.w_gap, occasion == null)
            if (occasion != null) { v.setTextViewText(R.id.w_occ, occasion.first); v.setTextColor(R.id.w_occ, accent) }
            // Only what fits whole: the square has the occasion or the du'a, the others a row less beside an occasion or a narration.
            val rows = day.rows.take(if (large) (if (day.hadith == null) 3 else 2) else if (wide) (if (occasion == null) 2 else 1) else (if (occasion == null) 1 else 0))
            val ids3 = listOf(Triple(R.id.w_row1, R.id.w_l1, R.id.w_t1), Triple(R.id.w_row2, R.id.w_l2, R.id.w_t2), Triple(R.id.w_row3, R.id.w_l3, R.id.w_t3))
            ids3.take(if (large) 3 else if (wide) 2 else 1).forEachIndexed { i, (row, l, t) ->
                val r = rows.getOrNull(i)
                show(row, r != null)
                if (r != null) {
                    v.setTextViewText(l, r.first); v.setTextViewText(t, r.second); v.setTextColor(l, soft)
                    v.setOnClickPendingIntent(row, open(c, textLink(r.second)))
                }
            }
            if (large) {
                val h = day.hadith
                show(R.id.w_hadith, h != null)
                if (h != null) {
                    v.setTextViewText(R.id.w_hby, "رواية اليوم · " + h.first); v.setTextViewText(R.id.w_htext, h.second); v.setTextColor(R.id.w_hby, soft)
                    v.setOnClickPendingIntent(R.id.w_hadith, open(c, "tasmee3://hadith"))
                }
            }
        }
        return v
    }

    const val AGAIN = "com.ahmad.tasmee3.WIDGETS_AGAIN"
}

/** The ground under «اليوم»: the app's green with its faint stars; brighter, with fireworks, on a day of joy; black on one of sorrow. As ios/Widgets. */
object WidgetGround {
    /** Pixels for each dp: enough to look sharp, and small enough to be handed to the home screen. */
    private const val PX = 2f

    fun draw(width: Int, height: Int, joy: Boolean?): Bitmap {
        val w = width.coerceIn(80, 700) * PX; val h = height.coerceIn(80, 700) * PX
        val out = Bitmap.createBitmap(w.toInt(), h.toInt(), Bitmap.Config.ARGB_8888); val g = Canvas(out)
        g.clipPath(Path().apply { addRoundRect(0f, 0f, w, h, 22 * PX, 22 * PX, Path.Direction.CW) })
        val (a, b) = when (joy) { null -> 0xFF246B59 to 0xFF14453B; true -> 0xFF1A8066 to 0xFF0A3D3D; false -> 0xFF1C1C1C to 0xFF0A0A0A }
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        p.shader = LinearGradient(0f, 0f, w, h, a.toInt(), b.toInt(), Shader.TileMode.CLAMP); g.drawRect(0f, 0f, w, h, p); p.shader = null
        // Two squares, one turned: the eight-pointed star.
        p.style = Paint.Style.STROKE; p.strokeWidth = PX; p.color = 0x0DFFFFFF
        val s = 46 * PX; val half = s * 0.35f
        for (r in 0..(h / s).toInt() + 1) for (c in 0..(w / s).toInt() + 1) for (turn in listOf(0f, 45f)) {
            g.save(); g.translate(c * s, r * s); g.rotate(turn); g.drawRect(-half, -half, half, half, p); g.restore()
        }
        if (joy == true) fireworks(g, w, h, width, height)
        return out
    }

    /** Where each burst stands (parts of the width and the height) and its size: clear of the words. */
    private fun bursts(w: Int, h: Int): List<Triple<Float, Float, Float>> = when {
        w > h * 1.5f -> if (w < 325) listOf(Triple(0.12f, 0.66f, 0.86f), Triple(0.05f, 0.34f, 0.36f))
            else listOf(Triple(0.15f, 0.62f, 1f), Triple(0.31f, 0.58f, 0.4f), Triple(0.06f, 0.3f, 0.36f), Triple(0.33f, 0.84f, 0.36f))
        w < 230 -> listOf(Triple(0.17f, 0.27f, 0.58f), Triple(0.09f, 0.5f, 0.28f), Triple(0.31f, 0.48f, 0.26f))
        else -> listOf(Triple(0.19f, 0.43f, 0.6f), Triple(0.43f, 0.52f, 0.4f), Triple(0.44f, 0.36f, 0.32f))
    }

    private fun fireworks(g: Canvas, w: Float, h: Float, wdp: Int, hdp: Int) {
        val colors = listOf(0xF5CC6B, 0xFAEDCC, 0x8CE6C2, 0xF7A885)
        val unit = minOf(w, h) * 0.26f
        bursts(wdp, hdp).forEachIndexed { i, (px, py, size) ->
            val x = w * px; val y = h * py; val r = unit * size; val rgb = colors[i % colors.size]
            fun tone(alpha: Int) = (alpha shl 24) or rgb
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.shader = RadialGradient(x, y, r, tone(0x38), tone(0), Shader.TileMode.CLAMP); g.drawCircle(x, y, r, p); p.shader = null
            p.strokeCap = Paint.Cap.ROUND; p.strokeWidth = maxOf(PX, r * 0.035f)
            for (k in 0 until 16) {
                // Long rays and short ones in turn, each ending in a spark.
                val far = r * if (k % 2 == 0) 1f else 0.68f; val dx = cos(k * PI / 8).toFloat(); val dy = sin(k * PI / 8).toFloat()
                p.color = tone(0x8C); g.drawLine(x + dx * r * 0.26f, y + dy * r * 0.26f, x + dx * far * 0.84f, y + dy * far * 0.84f, p)
                p.color = tone(0xF2); g.drawCircle(x + dx * far, y + dy * far, maxOf(1.2f * PX, r * 0.045f), p)
            }
        }
    }
}

/** The date, and the day's occasion or its du'a. */
open class SmallWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) = WidgetFeed.draw(c, m, ids, javaClass)
    /** Made larger or smaller by the reader: its ground is drawn to the new size. */
    override fun onAppWidgetOptionsChanged(c: Context, m: AppWidgetManager, id: Int, options: Bundle) = WidgetFeed.draw(c, m, intArrayOf(id), javaClass)
    override fun onReceive(c: Context, intent: Intent) {
        if (intent.action == WidgetFeed.AGAIN) WidgetFeed.redraw(c) else super.onReceive(c, intent)
    }
}
/** The date beside the occasion and the day's first rows. */
class MediumWidget : SmallWidget()
/** All of it: the date, the occasion, the day's rows, the narration of the day. */
class LargeWidget : SmallWidget()
