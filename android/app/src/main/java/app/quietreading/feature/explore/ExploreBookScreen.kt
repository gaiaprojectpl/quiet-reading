package app.quietreading.feature.explore

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.animation.animateContentSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.quietreading.R
import app.quietreading.feature.progress.gentleAppear
import app.quietreading.app.AppNav
import app.quietreading.data.AppEnvironment
import app.quietreading.data.Book
import app.quietreading.data.BookEntity
import app.quietreading.data.BookSearch
import app.quietreading.data.BookSource
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.Notifier
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.feature.book.bookScope
import app.quietreading.feature.book.rememberAllBooks
import kotlinx.coroutines.launch
import java.text.DecimalFormat
import java.text.NumberFormat

/**
 * Flow 12 › 4 · Book preview and › 5 · Added to Want to read.
 * Adding never starts a book: it goes to Want to read unless the reader says they're reading it.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun ExploreBookScreen(book: ExploreBook, nav: AppNav, backTitle: String = "Explore") {
    val c = QsTheme.colors
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val shelf = rememberAllBooks().orEmpty()
    val mine = shelf.firstOrNull { shelfKey(it.title, it.author) == shelfKey(book.title, book.author) || (it.isbn != null && it.isbn == book.isbn) }
    var about by remember { mutableStateOf<String?>(null) }
    var aboutLoaded by remember { mutableStateOf(false) }
    var expanded by remember { mutableStateOf(false) }
    var series by remember { mutableStateOf<app.quietreading.data.WorkIndex.Series?>(null) }
    LaunchedEffect(book.id) { about = ExploreCatalog.description(book); aboutLoaded = true }
    LaunchedEffect(book.id) { series = ExploreCatalog.series(book) }

    FlowScreen(
        title = null, onBack = nav::back, backLabel = "Back to $backTitle",
        actions = {
            if (mine != null) {
                QsButton(if (mine.status == ReadingStatus.ToRead) "In Want to read" else "On your shelf · ${mine.status.bookLabel}",
                    { nav.openBook(mine.id) }, kind = QsButtonKind.Outline)
                if (mine.status == ReadingStatus.ToRead) QsButton("I’m reading it", { ExploreAdder.startReading(mine, env, notifier) }, kind = QsButtonKind.Outline)
            } else {
                QsButton("Add to Want to read", { ExploreAdder.add(book, ReadingStatus.ToRead, env, notifier) })
                QsButton("I’m reading it", { ExploreAdder.add(book, ReadingStatus.Reading, env, notifier) }, kind = QsButtonKind.Outline)
            }
        },
    ) {
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
            Box(Modifier.padding(bottom = QsSpace.s8)) { ExploreCover(book, QsSize.coverL - QsSpace.s16, large = true) }
            Text(book.title, style = QsTheme.headline(28), color = c.ink, textAlign = TextAlign.Center, modifier = Modifier.semantics { heading() })
            // Series under the title: "Book 2 of The Expanse". Tap for every book in it.
            series?.let { s ->
                Row(
                    Modifier.gentleAppear().heightIn(min = QsSize.touchAndroid)
                        .pressable(label = "Shows every book in the series") { nav.openSeries(s, book.author.substringBefore(", "), book.title) },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s4),
                ) {
                    Text(app.quietreading.data.WorkIndex.label(s.name, s.number).orEmpty(), style = QsType.subheadline, color = c.accentInk, textAlign = TextAlign.Center)
                    QsIcon(R.drawable.ic_qs_chevron, tint = c.accentInk, size = QsSize.iconS)
                }
            }
            val author = book.firstAuthor
            if (author != null) {
                // Tap the author to see their other books.
                Row(
                    Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "${book.author}. Shows their other books") { nav.openExploreAuthor(author) },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s4),
                ) {
                    Text(book.author, style = QsType.body.medium(), color = c.accentInk, textAlign = TextAlign.Center)
                    QsIcon(R.drawable.ic_qs_chevron, tint = c.accentInk, size = QsSize.iconS)
                }
            } else if (book.author.isNotEmpty()) Text(book.author, style = QsType.body, color = c.ink2, textAlign = TextAlign.Center)
            val rating = book.rating
            val n = book.ratingsCount
            if (rating != null && n != null && n > 0) RatingRow(rating, n)
            val tags = book.genres.map { it.title } + listOfNotNull(book.pages?.let { "$it pages" }, book.year?.toString())
            if (tags.isNotEmpty()) FlowRow(
                Modifier.padding(top = QsSpace.s4),
                horizontalArrangement = Arrangement.spacedBy(QsSpace.s8, Alignment.CenterHorizontally),
                verticalArrangement = Arrangement.spacedBy(QsSpace.s8),
            ) {
                tags.forEach { t ->
                    Text(t, style = QsType.subheadline.medium(), color = c.ink, maxLines = 1,
                        modifier = Modifier.border(QsSize.stroke, c.line, CircleShape).padding(horizontal = QsSpace.s12, vertical = QsSpace.s6))
                }
            }
            Column(Modifier.fillMaxWidth().padding(top = QsSpace.s12).animateContentSize(), verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                val text = about
                when {
                    text != null -> {
                        Text(text, style = QsType.subheadline, color = c.ink, maxLines = if (expanded) Int.MAX_VALUE else 4)
                        if (!expanded && text.length > 220) Box(
                            Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "More") { expanded = true },
                            contentAlignment = Alignment.CenterStart,
                        ) { Text("More", style = QsType.subheadline.medium(), color = c.accentInk) }
                    }
                    aboutLoaded -> Text("No description yet. Open Library is a shared catalogue, so details fill in over time.",
                        style = QsType.subheadline, color = c.ink2)
                    else -> Column(Modifier.clearAndSetSemantics { contentDescription = "Loading the description" }, verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                        repeat(3) { i ->
                            Box((if (i == 2) Modifier.widthIn(max = 180.dp) else Modifier).fillMaxWidth().height(QsSpace.s12).background(c.disabledBg, CircleShape))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun RatingRow(rating: Double, count: Int) {
    val c = QsTheme.colors
    val r = DecimalFormat("0.0").format(rating)
    val compact = if (count >= 1000) "${DecimalFormat("0.#").format(count / 1000.0)}K" else count.toString()
    Row(
        Modifier.clearAndSetSemantics { contentDescription = "Rated $r out of 5 by ${NumberFormat.getInstance().format(count)} readers on Open Library" },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s2)) {
            for (i in 1..5) {
                val icon = when {
                    rating >= i - 0.25 -> R.drawable.ic_qs_star_fill
                    rating >= i - 0.75 -> R.drawable.ic_qs_star_half
                    else -> R.drawable.ic_qs_star_empty
                }
                QsIcon(icon, tint = c.accent, size = QsSize.iconM - QsSpace.s2)
            }
        }
        Text("$r · $compact ${if (count == 1) "rating" else "ratings"} on Open Library", style = QsType.footnote, color = c.ink2)
    }
}

/** Puts an Explore book on the shelf (saved straight away; the cover downloads in the background). */
internal object ExploreAdder {
    fun add(b: ExploreBook, status: ReadingStatus, env: AppEnvironment, notifier: Notifier) {
        bookScope.launch {
            val entity = BookEntity(title = b.title, author = b.author, isbn = b.isbn, pageCount = b.pages, status = status.raw, source = BookSource.Manual.raw)
            val id = env.library.add(entity)
            val (title, where) = when (status) {
                ReadingStatus.Reading -> "Added to Reading now" to "It’s on Home now."
                ReadingStatus.Read -> "Added to Finished" to "Find it in Library › Finished."
                else -> "Added to Want to read" to "Find it in Library › Want to read."
            }
            notifier.show(
                title, where,
                actionTitle = "Undo",
            ) { bookScope.launch { env.library.dao.book(id)?.let { env.library.dao.delete(it) } } }
            val bytes = BookSearch.coverBytes(b.isbn, b.largeCoverUrl) ?: return@launch
            val file = env.covers.save(bytes) ?: return@launch
            env.library.dao.book(id)?.let { env.library.dao.update(it.copy(coverFile = file)) }
        }
    }

    fun startReading(book: Book, env: AppEnvironment, notifier: Notifier) {
        bookScope.launch {
            env.library.setStatus(book, ReadingStatus.Reading)
            notifier.show("Moved to Reading now", "It’s on Home now.", actionTitle = "Undo") {
                bookScope.launch { env.library.dao.book(book.id)?.let { env.library.dao.update(it.copy(status = ReadingStatus.ToRead.raw)) } }
            }
        }
    }
}

/**
 * Press and hold a book in Explore (Kaja, 30 Nov; iOS `ExploreAddMenu`): put it on a shelf without opening it.
 * Books already on the reader's shelf say so instead.
 */
@Composable
internal fun ExploreAddMenu(book: ExploreBook, onOpen: () -> Unit, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val shelf = rememberAllBooks().orEmpty()
    val mine = shelf.firstOrNull { shelfKey(it.title, it.author) == shelfKey(book.title, book.author) }
    app.quietreading.feature.book.QsSheet(onDismiss) {
        Text(book.title, style = QsTheme.headline(22), color = c.ink, maxLines = 2, modifier = Modifier.semantics { heading() })
        if (book.author.isNotEmpty()) Text(book.author, style = QsType.subheadline, color = c.ink2, maxLines = 1)
        app.quietreading.feature.book.SheetGroup {
            app.quietreading.feature.book.SheetRow(R.drawable.ic_qs_book, "Open book", c.ink, c.soft2, c.accentInk, selected = false) { onDismiss(); onOpen() }
        }
        if (mine != null) {
            Text("On your shelf: ${mine.status.shelfName}", style = QsType.footnote.medium(), color = c.ink2)
        } else {
            Text("Add to shelf", style = QsType.footnote.medium(), color = c.ink2)
            app.quietreading.feature.book.SheetGroup {
                listOf(
                    ReadingStatus.ToRead to "Want to read", ReadingStatus.Reading to "I’m reading it", ReadingStatus.Read to "I’ve read it",
                ).forEachIndexed { i, (status, title) ->
                    if (i > 0) androidx.compose.material3.HorizontalDivider(thickness = 0.75.dp, color = c.line)
                    app.quietreading.feature.book.SheetRow(status.icon, title, c.ink, c.soft2, c.accentInk, selected = false) {
                        onDismiss()
                        ExploreAdder.add(book, status, env, notifier)
                    }
                }
            }
        }
    }
}
