package app.quietreading.feature.book

import android.graphics.BitmapFactory
import androidx.compose.foundation.background
import androidx.compose.ui.graphics.asImageBitmap
import app.quietreading.designsystem.components.CoverFrame
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.activity.compose.BackHandler
import app.quietreading.R
import app.quietreading.data.Book
import app.quietreading.data.BookCandidate
import app.quietreading.data.BookFormat
import app.quietreading.data.BookSearch
import app.quietreading.data.LocalApp
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.BookCover
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.feature.settings.QsDialog
import kotlinx.coroutines.launch

/** Languages a book can be in (same list as iOS `BookLanguage`). */
object BookLanguage {
    val all = listOf("English", "Polish", "German", "French", "Spanish", "Italian", "Portuguese", "Dutch",
        "Swedish", "Norwegian", "Danish", "Finnish", "Czech", "Ukrainian", "Japanese", "Chinese", "Korean", "Other")
}

/** Label 8 dp above the input (Figma rule). */
@Composable
fun QsLabeled(label: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
        Text(label, style = QsType.footnote.medium(), color = QsTheme.colors.ink2)
        content()
    }
}

/** A field that opens a menu of choices (Language, Format, Shelf). Looks like an input. */
@Composable
fun <T> QsMenuField(label: String, options: List<Pair<T, String>>, selection: T, onSelect: (T) -> Unit) {
    val c = QsTheme.colors
    var open by remember { mutableStateOf(false) }
    val shape = RoundedCornerShape(QsTheme.shapes.field)
    val current = options.firstOrNull { it.first == selection }?.second.orEmpty()
    QsLabeled(label) {
        Box {
            Row(
                Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid).background(c.surface, shape).border(QsSize.stroke, c.lineStrong, shape)
                    .pressable(label = label) { open = true }.semantics { contentDescription = label; stateDescription = current }
                    .padding(horizontal = QsSpace.s16),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(current, style = QsType.body, color = c.ink, modifier = Modifier.weight(1f))
                QsIcon(R.drawable.ic_qs_chevron, tint = c.ink2, size = QsSize.iconS, modifier = Modifier.semantics { })
            }
            DropdownMenu(open, { open = false }, containerColor = c.surface) {
                options.forEach { (value, name) ->
                    DropdownMenuItem({ Text(name, color = c.ink, style = QsType.body) }, { open = false; onSelect(value) },
                        trailingIcon = if (value == selection) ({ QsIcon(R.drawable.ic_qs_check, tint = c.accentInk, size = QsSize.iconM) }) else null)
                }
            }
        }
    }
}

/**
 * Book details › More › Edit details: fix a typo, the language, format or page count, or pick a nicer
 * cover from the catalogue (covers of this book's editions from Google Books and Open Library).
 */
@Composable
fun EditBookScreen(book: Book, onClose: () -> Unit) {
    val c = QsTheme.colors
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val scope = rememberCoroutineScope()
    var title by rememberSaveable { mutableStateOf(book.title) }
    var author by rememberSaveable { mutableStateOf(book.author) }
    var pages by rememberSaveable { mutableStateOf(book.pageCount?.toString().orEmpty()) }
    var language by rememberSaveable { mutableStateOf(book.language ?: "English") }
    var format by rememberSaveable { mutableStateOf(book.format) }
    var newCover by remember { mutableStateOf<ByteArray?>(null) }
    var covers by remember { mutableStateOf<List<BookCandidate>>(emptyList()) }
    var loadingCovers by remember { mutableStateOf(true) }
    var confirmDiscard by remember { mutableStateOf(false) }

    val hasChanges = title != book.title || author != book.author || pages != book.pageCount?.toString().orEmpty() ||
        language != (book.language ?: "English") || format != book.format || newCover != null
    val canSave = title.isNotBlank()
    val cancel = { if (hasChanges) confirmDiscard = true else onClose() }
    BackHandler(onBack = cancel)

    LaunchedEffect(book.id) {
        val key = book.title.lowercase().filter { it.isLetter() }.take(10)
        covers = BookSearch.search("${book.title} ${book.author}")
            .filter { it.coverUrl != null && it.title.lowercase().filter { ch -> ch.isLetter() }.startsWith(key) }.take(8)
        loadingCovers = false
    }

    FlowScreen(
        "Edit details", onBack = cancel, backLabel = "Cancel", closeInstead = true,
        actions = {
            QsButton("Save", {
                scope.launch {
                    val file = newCover?.let { env.covers.save(it) }
                    if (file != null) book.coverFile?.let { env.covers.delete(it) }
                    val n = pages.filter { it.isDigit() }.toIntOrNull()?.takeIf { it > 0 }
                    // Paper → audiobook (or back): the reader keeps their place, in pages or minutes.
                    val share = book.progress
                    val kept = if (format != book.format && share != null && n != null) kotlin.math.round(share * n).toInt()
                        else n?.let { minOf(book.currentPage, it) } ?: book.currentPage
                    env.library.save(book.entity.copy(
                        title = title.trim(), author = author.trim(), pageCount = n,
                        currentPage = kept,
                        language = language, format = if (format == BookFormat.Paper) null else format.raw,
                        coverFile = file ?: book.coverFile,
                    ))
                    notifier.show("Details saved", "“${title.trim()}” is up to date.")
                    onClose()
                }
            }, enabled = canSave)
        },
    ) {
        QsLabeled("Cover") {
            Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s16)) {
                val pickedImage = newCover?.let { bytes -> remember(bytes) { BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.asImageBitmap() } }
                if (pickedImage != null) CoverFrame(pickedImage, title, width = QsSize.coverM)
                else BookCover(book.coverFile, title, width = QsSize.coverM)
                Text(
                    if (newCover == null) "Pick a cover below, or use “Change cover” in the book’s details for your own photo." else "New cover chosen. Tap Save to keep it.",
                    style = QsType.footnote, color = c.ink2, modifier = Modifier.weight(1f),
                )
            }
            when {
                loadingCovers -> Row(Modifier.semantics { contentDescription = "Looking for covers" }, horizontalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
                    repeat(4) {
                        Box(Modifier.size(QsSize.coverS + QsSpace.s8, (QsSize.coverS + QsSpace.s8) * 1.5f)
                            .background(c.disabledBg, RoundedCornerShape(QsTheme.shapes.cover)))
                    }
                }
                covers.isEmpty() -> Text("No other covers found for this book.", style = QsType.footnote, color = c.ink2)
                else -> {
                    Text("Covers from the catalogue", style = QsType.footnote.medium(), color = c.ink2)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
                        covers.forEach { cand ->
                            Box(Modifier.pressable(label = "Cover: ${cand.detail ?: cand.title}") {
                                scope.launch { BookSearch.coverBytes(cand.isbn, cand.coverUrl)?.let { newCover = it } }
                            }) { BookCover(null, cand.title, width = QsSize.coverS + QsSpace.s8, url = cand.coverUrl) }
                        }
                    }
                }
            }
        }
        QsLabeled("Title") { QsTextField(title, { title = it }, "Title") }
        QsLabeled("Author") { QsTextField(author, { author = it }, "Author") }
        QsMenuField("Language", BookLanguage.all.map { it to it }, language) { language = it }
        // Pages and minutes don't mix: switching to or from audiobook asks for the new length.
        QsMenuField("Format", BookFormat.entries.map { it to it.label }, format) { new ->
            if ((new == BookFormat.Audio) != (format == BookFormat.Audio)) pages = ""
            format = new
        }
        if (format != book.format && book.currentPage > 0) book.progress?.let {
            Text("You keep your place: ${kotlin.math.round(it * 100).toInt()}% read.", style = app.quietreading.designsystem.QsType.footnote, color = app.quietreading.designsystem.QsTheme.colors.ink2)
        }
        QsLabeled(if (format == BookFormat.Audio) "Length in minutes" else "Pages") {
            QsTextField(pages, { v -> pages = v.filter { it.isDigit() }.take(5) },
                if (format == BookFormat.Audio) "For example 630 (10 h 30 min)" else "For example 320", number = true)
        }
    }
    if (confirmDiscard) QsDialog(
        "Discard your changes?", "The book stays as it was.",
        "Discard", { confirmDiscard = false; onClose() },
        "Keep editing", { confirmDiscard = false }, destructive = true,
    )
}
