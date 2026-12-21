package com.ahmad.tasmee3

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.ahmad.tasmee3.core.Config
import com.ahmad.tasmee3.core.Notices
import com.ahmad.tasmee3.core.Occasions
import com.ahmad.tasmee3.core.Sun
import java.time.LocalDateTime
import java.time.ZoneId

/** The notices, set as alarms on the phone itself: no server and no internet. */
object Reminders {
    private const val CHANNEL = "notices"
    /** Alarms kept at once; each has its own number so it can be cancelled. */
    private const val SLOTS = 40

    fun shipped(c: Context) = Occasions.parse(runCatching { c.assets.open("occasions.json").bufferedReader().use { it.readText() } }.getOrDefault("{}"))

    /** False when the reader refused them, or turned them off in the phone's settings. */
    fun allowed(c: Context) = c.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    private fun alarm(c: Context, i: Int, title: String? = null, body: String? = null, open: String? = null) = PendingIntent.getBroadcast(c, i,
        Intent(c, NoticeReceiver::class.java).putExtra("id", i).putExtra("title", title).putExtra("body", body).putExtra("open", open),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    /** Clears what was set and sets the coming notices again: after the settings, the dates or the list change. */
    @Synchronized fun schedule(c: Context) {
        val alarms = c.getSystemService(AlarmManager::class.java)
        for (i in 0 until SLOTS) alarms.cancel(alarm(c, i))
        val set = Settings(c)
        if (!set.notifyOn || !allowed(c)) return
        val config = Config.parse(c.getSharedPreferences("config", Context.MODE_PRIVATE).getString("json", null))
        // This is its own Settings, so the panel's defaults (the notices a day) are given to it here.
        config?.defaults?.let { set.panel = it }
        val prefs = Notices.Prefs(set.notifyOccasions, set.notifyAmal, set.notifyDaily, set.notifyDailyTime, set.notifyExtra)
        // Inexact alarms: they need no special permission, and a few minutes' delay does no harm here.
        val zone = ZoneId.systemDefault()
        val zones = runCatching { org.json.JSONObject(c.assets.open("zones.json").bufferedReader().use { it.readText() }) }.getOrNull()
        Notices.plan(LocalDateTime.now(), all = config?.occasions ?: shipped(c), prefs = prefs, offset = set.hijriOffset(config),
                     maghrib = { LocalDateTime.ofInstant(java.time.Instant.ofEpochSecond(Sun.maghrib(it, zone, zones)), zone) },
                     reminders = config?.reminders.orEmpty(), read = set.openedToday()).take(SLOTS).forEachIndexed { i, p ->
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, p.at.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(), alarm(c, i, p.title, p.body, p.open))
        }
    }

    fun post(c: Context, id: Int, title: String, body: String?, link: String? = null) {
        val notes = c.getSystemService(NotificationManager::class.java)
        notes.createNotificationChannel(NotificationChannel(CHANNEL, "التذكيرات", NotificationManager.IMPORTANCE_DEFAULT))
        val tap = c.packageManager.getLaunchIntentForPackage(c.packageName)!!
        if (link != null) tap.setData(android.net.Uri.parse(Notices.link(link)))
        val open = PendingIntent.getActivity(c, id, tap, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        notes.notify(id, Notification.Builder(c, CHANNEL).setSmallIcon(R.drawable.ic_book).setContentTitle(title).setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body)).setContentIntent(open).setAutoCancel(true).build())
    }
}

/** An alarm that came due, or the phone restarted (which drops the alarms). */
class NoticeReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, intent: Intent) {
        // A system broadcast carries no title.
        if (intent.action == null) intent.getStringExtra("title")?.let { Reminders.post(c, intent.getIntExtra("id", 0), it, intent.getStringExtra("body"), intent.getStringExtra("open")) }
        // Again each time, so the forty days ahead keep moving without the app being opened.
        Reminders.schedule(c)
    }
}
