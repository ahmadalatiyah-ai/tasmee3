package com.ahmad.tasmee3

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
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
        m.updateAppWidget(ids, view(c, data, now, kind))
        // Again a little after midnight, for the next day's rows, or at maghrib, when an occasion begins or ends
        // (an alarm that need not be exact asks no permission).
        val midnight = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, 1); set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 5) }.timeInMillis
        val at = data?.day(today(now))?.maghrib?.takeIf { it > now }?.let { minOf(it + 1000, midnight) } ?: midnight
        val again = PendingIntent.getBroadcast(c, 0, Intent(c, SmallWidget::class.java).setAction(AGAIN), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        c.getSystemService(AlarmManager::class.java)?.set(AlarmManager.RTC, at, again)
    }

    fun view(c: Context, data: WidgetData?, now: Long, kind: Class<*>): RemoteViews {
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
            v.setInt(R.id.w_root, "setBackgroundResource", if (sorrow) R.drawable.w_black else R.drawable.w_green)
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

/** The date, and the day's occasion or its du'a. */
open class SmallWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) = WidgetFeed.draw(c, m, ids, javaClass)
    override fun onReceive(c: Context, intent: Intent) {
        if (intent.action == WidgetFeed.AGAIN) WidgetFeed.redraw(c) else super.onReceive(c, intent)
    }
}
/** The date beside the occasion and the day's first rows. */
class MediumWidget : SmallWidget()
/** All of it: the date, the occasion, the day's rows, the narration of the day. */
class LargeWidget : SmallWidget()
