package app.quietreading.feature.plus

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import app.quietreading.QuietReadingApplication
import app.quietreading.data.Keys
import app.quietreading.feature.settings.Notifications
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch

/**
 * 🎇 Mockups › 5.2 · The two free-week reminders (same text as iOS):
 * day 5 "2 days of Plus left", day 7 "Your free week has ended". Both open the Plus screen.
 * Never sent once Plus is bought.
 */
object TrialReminders {
    const val CHANNEL = "plus"
    private const val DAY_MS = 86_400_000L
    private val reminders = listOf(
        Triple(201, 5L, "soon"),
        Triple(202, PlusAccess.TRIAL_DAYS.toLong(), "end"),
    )

    private fun intent(context: Context, request: Int, kind: String) = PendingIntent.getBroadcast(
        context, request, Intent(context, TrialReminderReceiver::class.java).putExtra("kind", kind),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    fun schedule(context: Context, start: Long) {
        val am = context.getSystemService(AlarmManager::class.java)
        val now = System.currentTimeMillis()
        reminders.forEach { (request, day, kind) ->
            val at = start + day * DAY_MS
            if (at > now) am.set(AlarmManager.RTC_WAKEUP, at, intent(context, request, kind))
        }
    }

    fun cancel(context: Context) {
        val am = context.getSystemService(AlarmManager::class.java)
        reminders.forEach { (request, _, kind) -> am.cancel(intent(context, request, kind)) }
    }

    fun post(context: Context, kind: String) {
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Plus free week", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "Two reminders: 2 days before your free week ends, and when it ends"
            },
        )
        val (id, title, body) = if (kind == "soon") Triple(
            201, "2 days of Plus left",
            "Keep Astrid, Sea Glass, Stone & Ink and big widgets with one \$9.99 payment, or carry on with the free app.",
        ) else Triple(
            202, "Your free week has ended",
            "Your books, notes and stats are safe. Plus features are paused until you keep Plus.",
        )
        Notifications.post(context, id, CHANNEL, title, body, "quietreading://plus")
    }
}

class TrialReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        val env = (context.applicationContext as QuietReadingApplication).env
        CoroutineScope(Dispatchers.IO).launch {
            try {
                if (!env.prefs.get(Keys.plusPurchased, false)) TrialReminders.post(context, intent.getStringExtra("kind") ?: "end")
                // The widgets drop their Plus styles when the free week ends.
                PlusAccess.get(context).sync()
                runCatching { app.quietreading.widget.Widgets.refresh(context) }
            } finally { pending.finish() }
        }
    }
}
