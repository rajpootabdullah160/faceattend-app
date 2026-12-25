package edu.faceattend.classroom

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import java.util.Calendar
import org.json.JSONArray

/** Weekly class reminders. Android forgets alarms on restart, so they are set again from the saved list. */
class Reminders : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val items = saved(context) ?: return
        val i = intent.getIntExtra("item", -1)
        // Anything but an alarm is a restart, an update of the app or a change of the clock.
        if (i < 0) return (0 until items.length()).forEach { set(context, items, it) }
        if (i >= items.length()) return
        val item = items.getJSONObject(i)
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Class reminders", NotificationManager.IMPORTANCE_DEFAULT))
        val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE)
        manager.notify(i, Notification.Builder(context, CHANNEL).setSmallIcon(R.drawable.reminder)
            .setContentTitle(item.getString("title")).setContentText(item.getString("body"))
            .setStyle(Notification.BigTextStyle().bigText(item.getString("body")))
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(open).setAutoCancel(true).build())
        set(context, items, i)
    }

    companion object {
        private const val CHANNEL = "classes"

        private fun store(context: Context) = context.getSharedPreferences("reminders", Context.MODE_PRIVATE)
        private fun saved(context: Context) = store(context).getString("items", null)?.let(::JSONArray)
        fun on(context: Context) = store(context).contains("items")

        /** Replaces all reminders. Null switches them off. */
        fun replace(context: Context, items: List<Map<String, Any?>>?) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            repeat(saved(context)?.length() ?: 0) { alarms.cancel(alarm(context, it)) }
            if (items == null) return store(context).edit().clear().apply()
            val next = JSONArray(items)
            store(context).edit().putString("items", next.toString()).apply()
            repeat(next.length()) { set(context, next, it) }
        }

        private fun alarm(context: Context, i: Int) = PendingIntent.getBroadcast(context, i,
            Intent(context, Reminders::class.java).putExtra("item", i),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

        private fun set(context: Context, items: JSONArray, i: Int) {
            val item = items.getJSONObject(i)
            val minute = item.getInt("minute")
            val at = Calendar.getInstance().apply {
                set(Calendar.HOUR_OF_DAY, minute / 60)
                set(Calendar.MINUTE, minute % 60)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
                add(Calendar.DAY_OF_YEAR, (item.getInt("day") + 1 - get(Calendar.DAY_OF_WEEK) + 7) % 7)
                if (timeInMillis <= System.currentTimeMillis()) add(Calendar.DAY_OF_YEAR, 7)
            }
            context.getSystemService(AlarmManager::class.java)
                .setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.timeInMillis, alarm(context, i))
        }
    }
}
