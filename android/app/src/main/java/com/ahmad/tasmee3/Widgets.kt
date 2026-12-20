package com.ahmad.tasmee3

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import com.ahmad.tasmee3.core.Amal
import com.ahmad.tasmee3.core.Config
import com.ahmad.tasmee3.core.Streak
import com.ahmad.tasmee3.core.Today
import com.ahmad.tasmee3.core.WidgetData
import com.ahmad.tasmee3.core.arNum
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
        val days = (0 until 7).map { k ->
            // Today as it is now (before dawn the night is still the one before); the days after, at noon.
            val cal = Calendar.getInstance().apply { if (k > 0) { add(Calendar.DAY_OF_YEAR, k); set(Calendar.HOUR_OF_DAY, 12) } }
            val h = Amal.day(model.amal, model.hijriOffset, k).day
            val said = if (model.off("hadith")) null
                else Config.hadithOfDay(model.hadiths.all.map { it.title }, cfg?.hadithDay, cal.timeInMillis)?.let { t -> model.hadiths.all.firstOrNull { it.title == t } }
            WidgetData.Day(Today.days[cal.get(Calendar.DAY_OF_WEEK) - 1],
                Today.items("all", texts, cal, cfg?.todayHide.orEmpty(), cfg?.todayExtra.orEmpty(), h.m, h.d).take(3).map { it.first to it.second.title },
                said?.let { it.by to it.text })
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
        val data = load(c); val now = System.currentTimeMillis(); val day = data?.day(today(now))
        val small = kind == SmallWidget::class.java; val large = kind == LargeWidget::class.java
        val v = RemoteViews(c.packageName, if (kind == MediumWidget::class.java) R.layout.widget_wide else R.layout.widget_col)
        fun show(id: Int, on: Boolean) = v.setViewVisibility(id, if (on) View.VISIBLE else View.GONE)
        val last = data?.last
        val empty = day == null || (day.rows.isEmpty() && day.hadith == null && last == null)
        show(R.id.w_empty, empty); show(R.id.w_body, !empty)
        v.setOnClickPendingIntent(R.id.w_root, open(c, "tasmee3://home"))
        if (day != null && !empty) {
            v.setTextViewText(R.id.w_head, "اليوم " + day.name)
            // The square shows one thing: the day's first row, else what was left unfinished.
            val rows = if (small) listOfNotNull(day.rows.firstOrNull() ?: last?.let { "أكمل من حيث توقّفت" to it.title }) else if (large) day.rows else day.rows.take(2)
            listOf(Triple(R.id.w_row1, R.id.w_l1, R.id.w_t1), Triple(R.id.w_row2, R.id.w_l2, R.id.w_t2), Triple(R.id.w_row3, R.id.w_l3, R.id.w_t3)).forEachIndexed { i, (row, l, t) ->
                val r = rows.getOrNull(i)
                show(row, r != null)
                if (r != null) {
                    v.setTextViewText(l, r.first); v.setTextViewText(t, r.second)
                    v.setOnClickPendingIntent(row, open(c, textLink(r.second)))
                }
            }
            if (small) {
                v.setTextViewTextSize(R.id.w_t1, TypedValue.COMPLEX_UNIT_SP, 18f)
                v.setInt(R.id.w_t1, "setMaxLines", 3)
                rows.firstOrNull()?.let { v.setOnClickPendingIntent(R.id.w_root, open(c, textLink(it.second))) }
            }
            show(R.id.w_card, !small && last != null)
            if (!small && last != null) {
                v.setTextViewText(R.id.w_card_title, last.title)
                v.setProgressBar(R.id.w_bar, maxOf(last.total, 1), last.pos, false)
                v.setContentDescription(R.id.w_bar, "${arNum(last.pos)} من ${arNum(last.total)}")
                v.setOnClickPendingIntent(R.id.w_card, open(c, textLink(last.title)))
            }
            val h = day.hadith.takeIf { large }
            show(R.id.w_hadith, h != null)
            if (h != null) {
                v.setTextViewText(R.id.w_hby, "رواية اليوم · " + h.first); v.setTextViewText(R.id.w_htext, h.second)
                v.setOnClickPendingIntent(R.id.w_hadith, open(c, "tasmee3://hadith"))
            }
            val stats = large && data.words > 0
            show(R.id.w_stats, stats)
            if (stats) {
                val s = Streak.live(data.streak, data.streakDay, today(now))
                v.setTextViewText(R.id.w_stats, (if (s > 0) "أيام متتالية: ${arNum(s)} · " else "") + "كلمات سمّعتها: ${arNum(data.words)}")
            }
        }
        m.updateAppWidget(ids, v)
        // The next day's rows a little after midnight (an alarm that need not be exact asks no permission).
        val midnight = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, 1); set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 5) }
        val again = PendingIntent.getBroadcast(c, 0, Intent(c, SmallWidget::class.java).setAction(AGAIN), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        c.getSystemService(AlarmManager::class.java)?.set(AlarmManager.RTC, midnight.timeInMillis, again)
    }

    const val AGAIN = "com.ahmad.tasmee3.WIDGETS_AGAIN"
}

/** Today's du'a. */
open class SmallWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) = WidgetFeed.draw(c, m, ids, javaClass)
    override fun onReceive(c: Context, intent: Intent) {
        if (intent.action == WidgetFeed.AGAIN) WidgetFeed.redraw(c) else super.onReceive(c, intent)
    }
}
/** The day's first two rows, and what was left unfinished. */
class MediumWidget : SmallWidget()
/** All of it: the day's rows, what was left, the narration of the day, the days in a row. */
class LargeWidget : SmallWidget()
