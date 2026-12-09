package app.quietreading.widget

import android.app.UiModeManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.updateAll
import app.quietreading.MainActivity
import app.quietreading.QuietReadingApplication
import app.quietreading.data.Book
import app.quietreading.data.Keys
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.ThemeId
import app.quietreading.feature.stats.ReadingStats
import kotlinx.coroutines.flow.first
import java.time.LocalDate
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * What the widgets show. On Android the widget runs in the app's own process, so it reads the
 * books and settings directly (no snapshot file like iOS). The app calls [Widgets.refresh] after every change.
 */
data class WidgetBook(
    val id: Long,
    val title: String,
    val author: String,
    val currentPage: Int,
    val pageCount: Int?,
    val minutesLeft: Int?,
    val cover: Bitmap?,
    /** The cover's own colour, deepened until white text reads at 6:1 (Colourful · Cover tone). */
    val coverTone: Int?,
) {
    val progress: Float? get() = pageCount?.takeIf { it > 0 }?.let { min(1f, currentPage.toFloat() / it) }
}

data class WidgetQuote(val text: String, val book: String, val page: Int?)

data class WidgetSnapshot(
    val current: WidgetBook?,
    val upNext: List<WidgetBook>,
    val quotes: List<WidgetQuote>,
    val goal: Int,
    val finishedThisYear: Int,
    val year: Int,
    /** Already resolved: High contrast > Night (dark mode) > chosen (Plus themes need Plus). */
    val theme: ThemeId,
    val isPlus: Boolean,
    val weekPages: List<Int>,
    val weekDays: List<LocalDate>,
    /** Book nook: every finished book ever, and the newest 24 as spine colours (cover tone, or a calm default). */
    val finishedTotal: Int = 0,
    val spines: List<Int> = emptyList(),
)

/** Spine colours for books without a cover (muted, calm). */
private val SPINE_DEFAULTS = listOf(0xFF8C6A5D, 0xFF5E7A6B, 0xFF7B6E8F, 0xFFA0785A, 0xFF4F6577, 0xFF8E5B5B).map { it.toInt() }

object Widgets {
    /**
     * What the widget picker shows (Android 15+ generated previews): real books, a reader part-way through the year.
     * Same picks as the iOS widget gallery placeholders.
     */
    fun sample(): WidgetSnapshot {
        val monday = LocalDate.now().with(java.time.DayOfWeek.MONDAY)
        return WidgetSnapshot(
            current = WidgetBook(0, "The House in the Cerulean Sea", "TJ Klune", 142, 394, 378, null, 0xFF4F6577.toInt()),
            upNext = listOf(
                WidgetBook(0, "Piranesi", "Susanna Clarke", 0, null, null, null, null),
                WidgetBook(0, "Legends & Lattes", "Travis Baldree", 0, null, null, null, null),
            ),
            quotes = listOf(WidgetQuote("Isn’t it nice to think that tomorrow is a new day with no mistakes in it yet?", "Anne of Green Gables", null)),
            goal = 24,
            finishedThisYear = 9,
            year = LocalDate.now().year,
            theme = ThemeId.Lamplight,
            isPlus = true,
            weekPages = listOf(24, 0, 31, 18, 42, 0, 12),
            weekDays = (0L..6L).map { monday.plusDays(it) },
            finishedTotal = 9,
            spines = List(9) { SPINE_DEFAULTS[it % SPINE_DEFAULTS.size] },
        )
    }

    /** Ask the launcher to draw the picker previews from [sample] (Android 15+). Rate-limited, so once per app version. */
    suspend fun publishPreviews(context: Context) {
        if (Build.VERSION.SDK_INT < 35) return
        val prefs = context.getSharedPreferences("widget_styles", Context.MODE_PRIVATE)
        val version = context.packageManager.getPackageInfo(context.packageName, 0).longVersionCode
        if (prefs.getLong("previews_version", -1) == version) return
        val manager = GlanceAppWidgetManager(context)
        val receivers = listOf(ReadingNowReceiver::class, GoalReceiver::class, StyledReadingReceiver::class,
            ThisWeekReceiver::class, QuoteReceiver::class)
        val ok = receivers.all { runCatching { manager.setWidgetPreviews(it) }.getOrNull() == GlanceAppWidgetManager.SET_WIDGET_PREVIEWS_RESULT_SUCCESS }
        if (ok) prefs.edit().putLong("previews_version", version).apply()
    }

    suspend fun snapshot(context: Context): WidgetSnapshot {
        val env = (context.applicationContext as QuietReadingApplication).env
        val books = env.library.books.first()
        val prefs = env.prefs
        // Bought, or inside the free week (worked out here too, so the widget drops Plus on time without the app).
        val isPlus = prefs.get(Keys.plusPurchased, false) || prefs.get(Keys.plusUnlocked, false) &&
            app.quietreading.feature.plus.PlusAccess.trialOf(prefs.get(Keys.plusTrialStart, 0L).takeIf { it > 0 }, System.currentTimeMillis()) is
            app.quietreading.feature.plus.PlusAccess.Trial.Active
        val chosen = ThemeId.entries.firstOrNull { it.name == prefs.get(Keys.theme, ThemeId.Lamplight.name) } ?: ThemeId.Lamplight
        val night = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val contrast = Build.VERSION.SDK_INT >= 34 && (context.getSystemService(Context.UI_MODE_SERVICE) as UiModeManager).contrast >= 0.5f
        val theme = when {
            prefs.get(Keys.forceHighContrast, false) || contrast -> ThemeId.HighContrast
            night -> ThemeId.Night
            chosen.requiresPlus && !isPlus -> ThemeId.Lamplight
            else -> chosen
        }
        val reading = books.filter { it.status == ReadingStatus.Reading }.sortedByDescending { it.lastUpdated }
        val upNext = books.filter { it.status == ReadingStatus.ToRead }.sortedByDescending { it.lastUpdated }.take(3)
        val stats = ReadingStats(books)
        val allQuotes = books.flatMap { b -> b.quotes.map { it to b } }.sortedByDescending { it.first.date }
        val chosenQuotes = allQuotes.filter { it.first.showOnWidget }.ifEmpty { allQuotes }.take(10)
        val week = stats.thisWeek
        return WidgetSnapshot(
            current = reading.firstOrNull()?.let { item(env.covers.dir.path, it) },
            upNext = upNext.map { item(env.covers.dir.path, it) },
            quotes = chosenQuotes.map { (q, b) -> WidgetQuote(q.text, b.title, q.page) },
            goal = prefs.get(Keys.goal, 0),
            finishedThisYear = stats.finished(stats.currentYear).size,
            year = stats.currentYear,
            theme = theme,
            isPlus = isPlus,
            weekPages = week.map { it.pages },
            weekDays = week.map { it.date },
            finishedTotal = stats.finished.size,
            spines = stats.finished.sortedByDescending { it.dateFinished ?: 0 }.take(24).mapIndexed { i, b ->
                b.coverFile?.let { smallCover("${env.covers.dir.path}/$it") }?.let(::coverTone) ?: SPINE_DEFAULTS[i % SPINE_DEFAULTS.size]
            },
        )
    }

    private fun item(coverDir: String, b: Book): WidgetBook {
        val cover = b.coverFile?.let { smallCover("$coverDir/$it") }
        return WidgetBook(b.id, b.title, b.author, b.currentPage, b.pageCount, b.minutesLeft(), cover, cover?.let(::coverTone))
    }

    /** Widgets have a tight memory budget: covers are scaled to 240 px wide. */
    private fun smallCover(path: String): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0) return null
        val opts = BitmapFactory.Options().apply { inSampleSize = max(1, bounds.outWidth / 240) }
        val raw = BitmapFactory.decodeFile(path, opts) ?: return null
        return if (raw.width > 240) Bitmap.createScaledBitmap(raw, 240, raw.height * 240 / raw.width, true) else raw
    }

    /** Average colour of the cover, deepened until white text reaches 6:1 on it. */
    fun coverTone(bitmap: Bitmap): Int {
        val one = Bitmap.createScaledBitmap(bitmap, 1, 1, true).getPixel(0, 0)
        var r = ((one shr 16) and 0xFF) / 255.0
        var g = ((one shr 8) and 0xFF) / 255.0
        var b = (one and 0xFF) / 255.0
        fun lum(c: Double) = if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
        fun contrast() = 1.05 / (0.2126 * lum(r) + 0.7152 * lum(g) + 0.0722 * lum(b) + 0.05)
        while (contrast() < 6) { r *= 0.94; g *= 0.94; b *= 0.94 }
        return (0xFF shl 24) or ((r * 255).toInt() shl 16) or ((g * 255).toInt() shl 8) or (b * 255).toInt()
    }

    /** Opens the app at a quietreading:// link (book, add, stats, plus, update/<id>). */
    fun open(context: Context, link: String): Intent =
        Intent(context, MainActivity::class.java).setAction(Intent.ACTION_VIEW).setData(Uri.parse(link))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    /** Redraw every widget (books, goal, theme or Plus changed). */
    suspend fun refresh(context: Context) {
        ReadingNowWidget().updateAll(context)
        GoalWidget().updateAll(context)
        StyledReadingWidget().updateAll(context)
        ThisWeekWidget().updateAll(context)
        QuoteWidget().updateAll(context)
    }

    // Per-widget style (Plus): chosen when the widget is added, changeable by editing the widget.
    private fun stylePrefs(context: Context) = context.getSharedPreferences("widget_styles", Context.MODE_PRIVATE)

    fun style(context: Context, appWidgetId: Int): String? = stylePrefs(context).getString("style_$appWidgetId", null)
    fun setStyle(context: Context, appWidgetId: Int, style: String) = stylePrefs(context).edit().putString("style_$appWidgetId", style).apply()

    suspend fun styleFor(context: Context, glanceId: androidx.glance.GlanceId): String? =
        runCatching { style(context, GlanceAppWidgetManager(context).getAppWidgetId(glanceId)) }.getOrNull()
}

object WidgetText {
    fun timeLeft(minutes: Int?): String? {
        if (minutes == null || minutes <= 0) return null
        val h = minutes / 60
        val m = minutes % 60
        return when { h == 0 -> "$m min left"; m == 0 -> "$h h left"; else -> "$h h $m min left" }
    }

    fun percent(v: Float?): String? = v?.let { "${(it * 100).toInt()}%" }

    /** "Reading: Anne of Green Gables by L. M. Montgomery, 46%, page 142 of 310, 3 h left". */
    fun label(b: WidgetBook): String {
        val parts = mutableListOf("Reading: ${b.title}" + if (b.author.isNotEmpty()) " by ${b.author}" else "")
        percent(b.progress)?.let { parts += "$it percent".replace("% percent", " percent") }
        if (b.currentPage > 0) parts += b.pageCount?.let { "page ${b.currentPage} of $it" } ?: "page ${b.currentPage}"
        timeLeft(b.minutesLeft)?.let { parts += it }
        return parts.joinToString(", ")
    }

    fun pageLine(b: WidgetBook): String =
        if (b.currentPage <= 0) b.pageCount?.let { "$it pages" } ?: "Not started"
        else listOfNotNull("p. ${b.currentPage}", percent(b.progress)).joinToString(" · ")

    fun detail(b: WidgetBook, pageFirst: Boolean): String {
        val page = if (b.currentPage > 0) "p. ${b.currentPage}" else null
        val left = timeLeft(b.minutesLeft)
        return (if (pageFirst) listOf(page, left) else listOf(percent(b.progress), left ?: page)).filterNotNull().joinToString(" · ")
    }
}
