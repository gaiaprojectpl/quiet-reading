package app.quietreading.feature.onboarding

import android.util.Xml
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import app.quietreading.data.BookSource
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.InfoBanner
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.feature.add.QsTextField
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.xmlpull.v1.XmlPullParser
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Locale

/**
 * Import from a Goodreads profile link (same as iOS `GoodreadsLink`): reads the public shelf feeds
 * (read, currently-reading, to-read; Goodreads shows the latest 100 per shelf). One-way, no password.
 */
object GoodreadsLink {
    /** Hidden for now (Kaja, 13 Dec 2026): Goodreads may have switched off the public shelf feeds in Nov 2026
     *  and it isn't tested since. CSV import is the way in. Turn back on once a real profile imports again. */
    const val isOffered = false

    enum class Failure { NotALink, PrivateProfile, Offline, Empty }
    class LinkException(val failure: Failure) : Exception(failure.name)

    /** "https://www.goodreads.com/user/show/12345-ola" or ".../review/list/12345?…" → "12345". */
    fun userId(link: String): String? {
        val l = link.trim()
        if (!l.lowercase().contains("goodreads.com")) return l.takeIf { it.isNotEmpty() && it.all(Char::isDigit) }
        for (marker in listOf("/user/show/", "/review/list/", "/review/list_rss/", "/user/")) {
            val i = l.indexOf(marker)
            if (i >= 0) l.substring(i + marker.length).takeWhile(Char::isDigit).takeIf { it.isNotEmpty() }?.let { return it }
        }
        return null
    }

    suspend fun fetch(link: String): List<ImportedBook> = withContext(Dispatchers.IO) {
        val id = userId(link) ?: throw LinkException(Failure.NotALink)
        val books = mutableListOf<ImportedBook>()
        var anyFeed = false
        for ((shelf, status) in listOf("currently-reading" to ReadingStatus.Reading, "read" to ReadingStatus.Read, "to-read" to ReadingStatus.ToRead)) {
            val c = runCatching { URL("https://www.goodreads.com/review/list_rss/$id?shelf=$shelf").openConnection() as HttpURLConnection }.getOrNull() ?: continue
            c.connectTimeout = 20_000; c.readTimeout = 20_000
            c.setRequestProperty("User-Agent", "QuietReading/0.1 (Android)")
            val code = try { c.responseCode } catch (e: Exception) { throw LinkException(Failure.Offline) }
            if (code == 401 || code == 403) throw LinkException(Failure.PrivateProfile)
            if (code != 200) { c.disconnect(); continue }
            val text = c.inputStream.use { it.readBytes() }.toString(Charsets.UTF_8)
            c.disconnect()
            if (!text.take(400).contains("<rss")) continue
            anyFeed = true
            books += parse(text, status)
        }
        if (!anyFeed) throw LinkException(Failure.PrivateProfile)
        if (books.isEmpty()) throw LinkException(Failure.Empty)
        books
    }

    /** RSS items: title, author_name, isbn, user_rating, user_read_at, num_pages. */
    private fun parse(xml: String, status: ReadingStatus): List<ImportedBook> {
        val out = mutableListOf<ImportedBook>()
        val p = Xml.newPullParser()
        p.setInput(xml.reader())
        var fields = mutableMapOf<String, String>()
        var inItem = false
        var event = p.eventType
        while (event != XmlPullParser.END_DOCUMENT) {
            when (event) {
                XmlPullParser.START_TAG -> if (p.name == "item") { inItem = true; fields = mutableMapOf() }
                    else if (inItem) fields[p.name] = runCatching { p.nextText() }.getOrDefault("").trim()
                XmlPullParser.END_TAG -> if (p.name == "item" && inItem) {
                    inItem = false
                    val title = fields["title"].orEmpty()
                    if (title.isNotEmpty()) {
                        val isbn = (fields["isbn13"]?.ifEmpty { null } ?: fields["isbn"].orEmpty()).filter { it.isDigit() || it == 'X' }
                        val readAt = fields["user_read_at"]?.let { s ->
                            runCatching { SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss Z", Locale.US).parse(s.trim())?.time }.getOrNull()
                        }
                        out += ImportedBook(
                            title = title, author = fields["author_name"].orEmpty(),
                            isbn = isbn.takeIf { it.length >= 10 },
                            pageCount = fields["num_pages"]?.toIntOrNull()?.takeIf { it > 0 },
                            status = status,
                            dateFinished = if (status == ReadingStatus.Read) readAt ?: System.currentTimeMillis() else null,
                            rating = fields["user_rating"]?.toIntOrNull()?.takeIf { it > 0 },
                            source = BookSource.Goodreads,
                        )
                    }
                }
            }
            event = p.next()
        }
        return out
    }
}

/** Import › "Use my Goodreads profile link" (same wording as iOS `GoodreadsLinkSheet`). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun GoodreadsLinkSheet(onStarted: () -> Unit, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val uri = LocalUriHandler.current
    val scope = rememberCoroutineScope()
    var link by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }
    var failure by remember { mutableStateOf<GoodreadsLink.Failure?>(null) }
    ModalBottomSheet(
        onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = c.surface,
        shape = RoundedCornerShape(topStart = QsTheme.shapes.sheet, topEnd = QsTheme.shapes.sheet),
    ) {
        Column(
            Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = QsSpace.s20).padding(bottom = QsSpace.s24),
            verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
        ) {
            Text("Goodreads profile link", style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
            Text("Paste the link to your Goodreads profile. Your shelves come in one way: Reading, Read and Want to read (the latest 100 of each).",
                style = QsType.subheadline, color = c.ink2)
            QsTextField(link, { link = it; failure = null }, "goodreads.com/user/show/…", label = "Profile link",
                imeAction = ImeAction.Go, capitalization = KeyboardCapitalization.None)
            failure?.let { f ->
                InfoBanner(when (f) {
                    GoodreadsLink.Failure.NotALink -> "That doesn’t look like a Goodreads profile link. It usually starts with goodreads.com/user/show/."
                    GoodreadsLink.Failure.PrivateProfile -> "This profile is private, so its shelves can’t be read. Make it public on Goodreads for a moment, or use a CSV export."
                    GoodreadsLink.Failure.Offline -> "Importing needs a connection. Your books are safe on this phone; try again when you’re online."
                    GoodreadsLink.Failure.Empty -> "These shelves are empty. Nothing was added."
                }, error = true)
            }
            InfoBanner("We never ask for your Goodreads password. On Goodreads: your profile › Share › Copy link.")
            QsButton(if (loading) "Reading your shelves…" else "Import my shelves", {
                loading = true
                scope.launch {
                    try {
                        val books = GoodreadsLink.fetch(link)
                        ImportSession.start(books, env, notifier)
                        onStarted()
                        onDismiss()
                    } catch (e: GoodreadsLink.LinkException) {
                        failure = e.failure
                    } finally { loading = false }
                }
            }, enabled = link.isNotBlank() && !loading)
            QsButton("Use a CSV export instead", { uri.openUri("https://www.goodreads.com/review/import") }, kind = QsButtonKind.Text)
        }
    }
}
