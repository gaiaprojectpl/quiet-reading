package app.quietreading.feature.library

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.quietreading.R
import app.quietreading.data.Book
import app.quietreading.data.BookCandidate
import app.quietreading.data.BookSearch
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.QsMotion
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.BookCover
import app.quietreading.designsystem.components.InfoBanner
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.QsIconButton
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.designsystem.semibold
import app.quietreading.feature.add.AppScope
import app.quietreading.feature.add.BookAdder
import app.quietreading.feature.add.SkeletonRow
import app.quietreading.feature.add.rememberIsOnline
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * 🎇 Mockups › 2.3 Library & book details › Main path · v2 · Add a book inline (same as iOS `InlineAddBook`).
 * A field under the Library title: type a title, author or ISBN, the top matches appear right in the list,
 * and "+ Add" puts the book on Want to read (saved straight away, Undo in the notification).
 */
@Composable
fun InlineAddBook(books: List<Book>, onAddByPhoto: () -> Unit) {
    val c = QsTheme.colors
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val online = rememberIsOnline()
    val haptics = LocalHapticFeedback.current
    val focusManager = LocalFocusManager.current
    var query by rememberSaveable { mutableStateOf("") }
    var results by remember { mutableStateOf<List<BookCandidate>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var searched by remember { mutableStateOf(false) }
    var submitted by remember { mutableIntStateOf(0) }
    var focused by remember { mutableStateOf(false) }
    val trimmed = query.trim()

    // Wait until typing pauses (450 ms), so each key press doesn't start a search. Submit searches straight away.
    LaunchedEffect(trimmed, online, submitted) {
        if (trimmed.length < 3 || !online) { results = emptyList(); loading = false; searched = false; return@LaunchedEffect }
        if (submitted == 0) delay(450)
        // Loading rule: nothing for the first 0.3 s, then skeletons.
        val skeleton = launch { delay(300); loading = true }
        val digits = trimmed.filter { it.isDigit() }
        val isIsbn = (digits.length == 10 || digits.length == 13) && digits.length >= trimmed.length - 3
        val found = if (isIsbn) BookSearch.lookup(digits) else BookSearch.search(trimmed)
        skeleton.cancel()
        results = relevant(found, trimmed, isIsbn).take(3)
        loading = false
        searched = true
        submitted = 0
    }

    Column(
        Modifier.fillMaxWidth().animateContentSize(tween(if (QsTheme.reduceMotion) 0 else QsMotion.base)),
        verticalArrangement = Arrangement.spacedBy(QsSpace.s8),
    ) {
        val shape = RoundedCornerShape(QsTheme.shapes.field)
        BasicTextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            textStyle = QsType.body.copy(color = c.ink),
            cursorBrush = SolidColor(c.accent),
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { submitted++ }),
            modifier = Modifier.fillMaxWidth().onFocusChanged { focused = it.isFocused }
                .semantics { contentDescription = "Add a book: title, author or ISBN" },
            decorationBox = { inner ->
                Row(
                    Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid).background(c.surface, shape)
                        .border(if (focused) QsSize.focusRing else QsSize.stroke, if (focused) c.focus else c.lineStrong, shape)
                        .padding(start = QsSpace.s16, end = if (query.isEmpty()) QsSpace.s16 else QsSpace.s0),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(QsSpace.s8),
                ) {
                    QsIcon(R.drawable.ic_qs_plus, tint = c.accentInk, size = QsSize.iconM)
                    Box(Modifier.weight(1f)) {
                        if (query.isEmpty()) Text("Add a book: title, author or ISBN", style = QsType.body, color = c.ink2,
                            maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.clearAndSetSemantics {})
                        inner()
                    }
                    if (query.isNotEmpty()) QsIconButton(R.drawable.ic_qs_close, "Clear", tint = c.ink2) {
                        query = ""; focusManager.clearFocus()
                    }
                }
            },
        )

        if (trimmed.isNotEmpty()) when {
            // Flow 10 › offline: say what's true and what still works.
            !online -> {
                InfoBanner("Finding books needs a connection. You can still add one by photo.")
                AddByPhotoLink(onAddByPhoto)
            }
            loading && results.isEmpty() -> Column(Modifier.semantics(mergeDescendants = true) { contentDescription = "Searching" }) {
                repeat(3) { SkeletonRow() }
            }
            searched && results.isEmpty() -> {
                Text("No books match “$trimmed”. Check the spelling, or try the author’s name.",
                    style = QsType.subheadline, color = c.ink2, modifier = Modifier.padding(vertical = QsSpace.s4))
                AddByPhotoLink(onAddByPhoto)
            }
            results.isNotEmpty() -> {
                Column {
                    results.forEach { cand ->
                        InlineResultRow(cand, onShelf = isOnShelf(cand, books)) {
                            AppScope.launch {
                                BookAdder.add(env, notifier, cand.title, cand.author, cand.isbn, cand.pageCount, ReadingStatus.ToRead,
                                    null, cand.coverUrl, online)
                            }
                            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                        }
                    }
                }
                AddByPhotoLink(onAddByPhoto)
            }
        }
    }
}

@Composable
private fun AddByPhotoLink(onClick: () -> Unit) {
    Box(Modifier.heightIn(min = QsSize.touchAndroid).pressable(onClick = onClick), contentAlignment = Alignment.CenterStart) {
        Text("Not it? Add by photo", style = QsType.subheadline.medium(), color = QsTheme.colors.accentInk)
    }
}

/** One match: cover, title, author, and "+ Add" (or "On your shelf" once it's there). */
@Composable
private fun InlineResultRow(candidate: BookCandidate, onShelf: Boolean, onAdd: () -> Unit) {
    val c = QsTheme.colors
    val meta = listOfNotNull(candidate.author.takeIf { it.isNotEmpty() }, candidate.pageCount?.let { "$it pages" }).joinToString(" · ")
    Row(
        Modifier.fillMaxWidth().padding(vertical = QsSpace.s8),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        BookCover(null, candidate.title, width = 36.dp, url = candidate.coverUrl)
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(QsSpace.s2)) {
            Text(candidate.title, style = QsType.body.medium(), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(meta, style = QsType.footnote, color = c.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (onShelf) {
            Row(
                Modifier.heightIn(min = QsSize.touchAndroid).padding(horizontal = QsSpace.s12)
                    .semantics(mergeDescendants = true) { contentDescription = "${candidate.title} is on your shelf" },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(QsSpace.s4),
            ) {
                QsIcon(R.drawable.ic_qs_check, tint = c.accentInk, size = QsSize.iconS)
                Text("On your shelf", style = QsType.footnote.medium(), color = c.accentInk)
            }
        } else {
            Box(
                Modifier.heightIn(min = QsSize.touchAndroid).pressable(onClick = onAdd)
                    .semantics { contentDescription = "Add ${candidate.title} to Want to read" },
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    Modifier.heightIn(min = QsSize.buttonSmall - QsSpace.s8).background(c.surface, CircleShape)
                        .border(QsSize.stroke, c.lineStrong, CircleShape).padding(horizontal = QsSpace.s12),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(QsSpace.s4),
                ) {
                    QsIcon(R.drawable.ic_qs_plus, tint = c.accentInk, size = QsSize.iconS)
                    Text("Add", style = QsType.footnote.semibold(), color = c.accentInk)
                }
            }
        }
    }
}

/**
 * Only books whose title or author shares a word with what was typed (no "Fourth Wing" for "sarah j maas"),
 * no study guides, English editions before translations (the app is English only), one row per book.
 */
internal fun relevant(found: List<BookCandidate>, text: String, isIsbn: Boolean): List<BookCandidate> {
    val words = text.lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length > 1 }
    return found
        .filterNot { BookSearch.isStudyGuide(it.title, it.author) }
        .filter { cand ->
            if (isIsbn || words.isEmpty()) return@filter true
            val hay = "${cand.title} ${cand.author}".lowercase()
            words.any { it in hay }
        }
        .withIndex()
        .sortedWith(compareBy<IndexedValue<BookCandidate>> { if (it.value.detail == null || it.value.detail == "English edition") 0 else 1 }.thenBy { it.index })
        .map { it.value }
        .distinctBy { workKey(it.title, it.author) }
}

/** Title without "(…)" edition notes, plus the first author, ignoring case and punctuation. */
internal fun workKey(title: String, author: String): String {
    fun clean(s: String) = s.lowercase().replace(Regex("[^\\p{L}\\p{N} ]"), "").replace(Regex("\\s+"), " ").trim()
    val bare = title.replace(Regex("\\s*\\([^)]*\\)"), "")
    return clean(bare) + "|" + clean(author.split(",", "&", " and ").first())
}

private fun isOnShelf(c: BookCandidate, books: List<Book>): Boolean {
    val key = workKey(c.title, c.author)
    return books.any { b -> (!c.isbn.isNullOrEmpty() && b.isbn == c.isbn) || workKey(b.title, b.author) == key }
}
