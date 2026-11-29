package app.quietreading.data

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.edit
import app.quietreading.R
import app.quietreading.feature.settings.Notifications
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * The calm reading timer (same as iOS `ReadingTimer`): start it in a book's details. It keeps counting when the
 * phone locks (it stores the start time, not ticks) and shows as a quiet ongoing notification with a running
 * clock (Android's Live Activity). On Stop, the page update opens with the minutes filled in, so "time left"
 * comes from the reader's own pace. No sounds, no pressure.
 */
object ReadingTimer {
    private const val PREFS = "reading_timer"
    private const val START = "start"
    private const val BOOK = "book"
    private const val CHANNEL = "reading_timer"
    private const val NOTIFICATION_ID = 4201
    const val STOP_LINK = "quietreading://timer-stop"

    /** Start time (epoch ms) and the book id it runs for; null when stopped. */
    var started by mutableStateOf<Long?>(null)
        private set
    var bookId by mutableStateOf<Long?>(null)
        private set
    /** Set on Stop: the book whose update screen should open, with the minutes read. */
    var finished by mutableStateOf<Pair<Long, Int>?>(null)

    private var loaded = false

    fun load(context: Context) {
        if (loaded) return
        loaded = true
        val p = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (p.contains(START)) { started = p.getLong(START, 0); bookId = p.getLong(BOOK, 0) }
    }

    fun isRunning(book: Book) = started != null && bookId == book.id

    fun start(context: Context, book: Book) {
        if (started != null) stop(context, open = false)
        val now = System.currentTimeMillis()
        started = now; bookId = book.id
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit { putLong(START, now); putLong(BOOK, book.id) }
        showNotification(context, book, now)
    }

    /** Stops the timer; [open] asks the app to show the page update with the minutes read. */
    fun stop(context: Context, open: Boolean = true) {
        val s = started ?: return
        val id = bookId
        val minutes = max(1, ((System.currentTimeMillis() - s) / 60_000.0).roundToInt())
        if (open && id != null) finished = id to minutes
        started = null; bookId = null
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit { clear() }
        NotificationManagerCompat.from(context).cancel(NOTIFICATION_ID)
    }

    private fun showNotification(context: Context, book: Book, start: Long) {
        if (!Notifications.allowed(context)) return
        val nm = context.getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel(CHANNEL, "Reading timer", NotificationManager.IMPORTANCE_LOW).apply {
            description = "A quiet clock while you read. No sound."
            setSound(null, null)
        })
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_qs_book)
            .setContentTitle(book.title)
            .setContentText(listOfNotNull(book.author.ifBlank { null }, book.position()).joinToString(" · "))
            .setWhen(start).setUsesChronometer(true).setShowWhen(true)
            .setOngoing(true).setOnlyAlertOnce(true).setSilent(true)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
            .setContentIntent(Notifications.openApp(context, "quietreading://book/${book.id}", NOTIFICATION_ID))
            .addAction(0, "Stop", Notifications.openApp(context, STOP_LINK, NOTIFICATION_ID + 1))
            .build()
        runCatching { NotificationManagerCompat.from(context).notify(NOTIFICATION_ID, n) }
    }
}
