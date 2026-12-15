package app.quietreading.feature.book

import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import app.quietreading.designsystem.semibold
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.quietreading.R
import app.quietreading.data.Book
import app.quietreading.data.BookEntity
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.ChipFlow
import app.quietreading.designsystem.components.Notifier
import app.quietreading.designsystem.components.NoticeKind
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsChip
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.medium
import kotlinx.coroutines.launch

/** Moves a book to a shelf and shows "Moved to …" with Undo (Flow 7 › Step 4). */
/** "Read it again" (rereads, 13 Dec 2026): the finish so far becomes an earlier read; the new read starts at the beginning. */
internal fun readAgain(book: Book, library: app.quietreading.data.Library, notifier: Notifier) {
    val previous: BookEntity = book.entity
    bookScope.launch {
        val reads = (book.previousReads + (previous.dateFinished ?: 0L)).joinToString("|")
        library.save(previous.copy(status = ReadingStatus.Reading.raw, dateFinished = null, currentPage = 0,
            previousReads = reads, rereadStarted = System.currentTimeMillis()))
        notifier.show("Reading again", "Your earlier read of “${book.title}” is kept.", NoticeKind.Info, actionTitle = "Undo") {
            bookScope.launch { library.dao.update(previous) }
        }
    }
}

/** "1 time · March 2025" / "2 times · 2023, March 2025" (unknown dates are left out). */
internal fun readBeforeLine(reads: List<Long>): String {
    val fmt = java.text.SimpleDateFormat("MMMM yyyy", java.util.Locale.getDefault())
    val known = reads.filter { it > 0 }.map { fmt.format(java.util.Date(it)) }
    val count = if (reads.size == 1) "1 time" else "${reads.size} times"
    return if (known.isEmpty()) count else count + " · " + known.joinToString(", ")
}

internal fun moveBook(book: Book, status: ReadingStatus, library: app.quietreading.data.Library, notifier: Notifier,
                       message: String = "You can move it back any time.") {
    if (status == book.status) return
    val previous: BookEntity = book.entity
    bookScope.launch {
        library.save(previous.copy(
            status = status.raw,
            // A scanned book read long ago gets no made-up "Finished today".
            dateFinished = if (status == ReadingStatus.Read && book.status != ReadingStatus.Unsorted) (previous.dateFinished ?: System.currentTimeMillis()) else previous.dateFinished,
            currentPage = if (status == ReadingStatus.Read) (previous.pageCount ?: previous.currentPage) else previous.currentPage,
        ))
        notifier.show("Moved to ${status.shelfName}", message, NoticeKind.Info, actionTitle = "Undo") {
            bookScope.launch { library.dao.update(previous) }
        }
    }
}

/** Flow 7 › Step 3 · Move to shelf (+ Remove from library). */
@Composable
fun MoveToShelfSheet(book: Book, notifier: Notifier, onDismiss: () -> Unit, onRemove: () -> Unit) {
    val c = QsTheme.colors
    val library = LocalApp.current.library
    QsSheet(onDismiss) {
        Text("Move to shelf", style = QsTheme.headline(22), color = c.ink, modifier = Modifier.semantics { heading() })
        SheetGroup {
            ReadingStatus.shelves.forEachIndexed { i, status ->
                if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.line)
                SheetRow(status.icon, status.bookLabel, c.ink, c.soft2, c.accentInk, selected = book.status == status) {
                    onDismiss()
                    moveBook(book, status, library, notifier)
                }
            }
        }
        SheetGroup {
            SheetRow(R.drawable.ic_qs_trash, "Remove from library", c.error, c.errorSoft, c.error, selected = false) { onRemove() }
        }
    }
}

@Composable
internal fun SheetGroup(content: @Composable () -> Unit) {
    val c = QsTheme.colors
    val shape = RoundedCornerShape(QsTheme.shapes.card - 4.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(c.surface).border(0.75.dp, c.line, shape)) { content() }
}

@Composable
internal fun SheetRow(icon: Int, title: String, tint: Color, tile: Color, iconTint: Color, selected: Boolean, onClick: () -> Unit) {
    val c = QsTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).selectable(selected, role = Role.RadioButton, onClick = onClick)
            .padding(horizontal = QsSpace.s16, vertical = QsSpace.s12),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        Box(Modifier.size(QsSpace.s32).background(tile, RoundedCornerShape(QsTheme.shapes.inner + 2.dp)), contentAlignment = Alignment.Center) {
            QsIcon(icon, tint = iconTint, size = QsSize.iconM)
        }
        Text(title, style = QsType.body.medium(), color = tint, modifier = Modifier.weight(1f))
        if (selected) QsIcon(R.drawable.ic_qs_check, tint = c.accentInk, size = QsSize.iconM + 2.dp)
    }
}

/** "How did it feel?" chips, editable from book details. */
@Composable
fun MoodsSheet(book: Book, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val library = LocalApp.current.library
    val scope = rememberCoroutineScope()
    val moods = remember { mutableStateListOf<String>().apply { addAll(book.moods) } }
    QsSheet(onDismiss) {
        app.quietreading.feature.progress.FeelingsChips(moods, extra = book.moods)
        QsButton("Save", {
            scope.launch {
                library.save(book.entity.copy(moods = moods.joinToString("|")))
                onDismiss()
            }
        }, Modifier.padding(top = QsSpace.s12))
    }
}

/**
 * Press and hold a book you own (Library, Home › Up next), same as iOS: move it to a shelf, open it, or remove it.
 * Remove always asks first (same words as the book page).
 */
@Composable
fun BookLongPressMenu(
    book: Book, onOpen: () -> Unit, onDismiss: () -> Unit,
    /** Books in progress on Home: "Update page" comes first (Kaja, 15 Dec 2026). */
    onUpdate: (() -> Unit)? = null,
    /** When set, Finished opens the Finished moment (rating, feelings) instead of moving silently. */
    onFinish: (() -> Unit)? = null,
) {
    val c = QsTheme.colors
    val library = LocalApp.current.library
    val notifier = app.quietreading.designsystem.components.LocalNotifier.current
    var confirm by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(false) }
    var shelves by androidx.compose.runtime.saveable.rememberSaveable { androidx.compose.runtime.mutableStateOf(false) }
    if (shelves) {
        app.quietreading.feature.library.ShelfPickerSheet(book, onDismiss)
    } else if (!confirm) {
        QsSheet(onDismiss) {
            Text(book.title, style = QsTheme.headline(22), color = c.ink, maxLines = 2, modifier = Modifier.semantics { heading() })
            SheetGroup {
                if (onUpdate != null) {
                    SheetRow(R.drawable.ic_qs_pencil, "Update page", c.ink, c.soft2, c.accentInk, selected = false) { onDismiss(); onUpdate() }
                    HorizontalDivider(thickness = 0.75.dp, color = c.line)
                }
                SheetRow(R.drawable.ic_qs_book, "Open book", c.ink, c.soft2, c.accentInk, selected = false) { onDismiss(); onOpen() }
                HorizontalDivider(thickness = 0.75.dp, color = c.line)
                // The reader's own shelves (Favourites, Book club…).
                SheetRow(R.drawable.ic_qs_bookmark, "Add to my shelves", c.ink, c.soft2, c.accentInk, selected = false) { shelves = true }
            }
            Text("Move to shelf", style = QsType.footnote.medium(), color = c.ink2)
            SheetGroup {
                ReadingStatus.shelves.filter { it != book.status }.forEachIndexed { i, status ->
                    if (i > 0) HorizontalDivider(thickness = 0.75.dp, color = c.line)
                    SheetRow(status.icon, status.bookLabel, c.ink, c.soft2, c.accentInk, selected = false) {
                        onDismiss()
                        if (status == ReadingStatus.Read && onFinish != null) onFinish() else moveBook(book, status, library, notifier)
                    }
                }
            }
            SheetGroup {
                SheetRow(R.drawable.ic_qs_trash, "Remove from library", c.error, c.errorSoft, c.error, selected = false) { confirm = true }
            }
        }
    } else {
        androidx.compose.material3.AlertDialog(
            onDismissRequest = onDismiss,
            containerColor = c.surface,
            title = { Text("Remove “${book.title}”?", style = QsTheme.headline(22), color = c.ink) },
            text = { Text("Your progress, notes and quotes for this book will be deleted. This can’t be undone.", style = QsType.body, color = c.ink2) },
            confirmButton = {
                androidx.compose.material3.TextButton({
                    onDismiss()
                    bookScope.launch { library.delete(book) }
                }) { Text("Remove", color = c.error, style = QsType.body.semibold()) }
            },
            dismissButton = { androidx.compose.material3.TextButton(onDismiss) { Text("Cancel", color = c.accentInk, style = QsType.body) } },
        )
    }
}
