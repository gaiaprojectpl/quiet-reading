package app.quietreading.feature.library

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.quietreading.R
import app.quietreading.data.Book
import app.quietreading.data.Keys
import app.quietreading.data.LocalApp
import app.quietreading.data.OwnShelves
import app.quietreading.data.rememberPref
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsButtonSize
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.semibold
import app.quietreading.feature.book.QsSheet
import app.quietreading.feature.book.QsTextField
import app.quietreading.feature.book.bookScope
import app.quietreading.feature.book.rememberAllBooks
import app.quietreading.feature.onboarding.ImportSession
import kotlinx.coroutines.launch

/**
 * Import › "Bring your own shelves too?" (Kaja, 12 Dec 2026), same as iOS.
 * Shown when a Goodreads or StoryGraph file has shelves the reader made there ("favourites", "book club").
 * Every shelf starts ticked; "Not now" keeps the books on their status shelves only.
 */
@Composable
fun OwnShelvesPrompt() {
    val s = ImportSession
    if (!s.asksAboutShelves) return
    val c = QsTheme.colors
    val env = LocalApp.current
    val chosen = remember(s.shelfOffers) { mutableStateListOf<String>().apply { addAll(s.shelfOffers.map { it.name }) } }
    QsSheet(onDismiss = { s.skipShelves() }) {
        Text("Bring your own shelves too?", style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
        Text("Some of these books are also on shelves you made in ${s.sourceName.ifEmpty { "Goodreads" }}. Quiet Reading can make the same shelves for you.",
            style = QsType.subheadline, color = c.ink2)
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
            ShelfGroup {
                s.shelfOffers.forEachIndexed { i, offer ->
                    if (i > 0) HorizontalDivider(Modifier.padding(start = QsSpace.s48), thickness = 1.dp, color = c.line)
                    ShelfCheckRow(offer.name, if (offer.count == 1) "1 book" else "${offer.count} books", offer.name in chosen) {
                        if (offer.name in chosen) chosen.remove(offer.name) else chosen.add(offer.name)
                    }
                }
            }
            Text("Your books are in either way. You can make or change shelves later in the Library.",
                style = QsType.footnote, color = c.ink2, modifier = Modifier.padding(top = QsSpace.s12))
        }
        QsButton(if (chosen.size == 1) "Make 1 shelf" else "Make ${chosen.size} shelves", { s.makeShelves(chosen.toSet(), env) },
            enabled = chosen.isNotEmpty(), modifier = Modifier.padding(top = QsSpace.s4))
        QsButton("Not now", { s.skipShelves() }, kind = QsButtonKind.Text)
    }
}

/**
 * Book › Shelves: tick the reader's own shelves this book is on, or make a new one. Same as iOS.
 * Changes save straight away; the status shelf (Reading, Finished…) is not touched here.
 */
@Composable
fun ShelfPickerSheet(book: Book, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val env = LocalApp.current
    val books = rememberAllBooks().orEmpty()
    val (stored, _) = rememberPref(Keys.ownShelves, "")
    val names = OwnShelves.all(stored, books)
    // The latest copy of this book, so ticks show at once.
    val current = books.firstOrNull { it.id == book.id } ?: book
    var naming by remember { mutableStateOf(false) }
    fun toggle(name: String) = bookScope.launch {
        val now = current.shelves
        OwnShelves.setShelves(env, current.entity, if (name in now) now - name else now + name)
    }
    QsSheet(onDismiss) {
        Text("Shelves", style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
        Text(if (names.isEmpty()) "Make your own shelves, like Favourites or Book club. A book can be on several."
             else "Choose the shelves for “${book.title}”. A book can be on several.", style = QsType.subheadline, color = c.ink2)
        Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState())) {
            ShelfGroup {
                names.forEachIndexed { i, name ->
                    if (i > 0) HorizontalDivider(Modifier.padding(start = QsSpace.s48), thickness = 1.dp, color = c.line)
                    ShelfCheckRow(name, null, name in current.shelves) { toggle(name) }
                }
                // "New shelf" is the list's last row, so the only button is Done.
                if (names.isNotEmpty()) HorizontalDivider(Modifier.padding(start = QsSpace.s48), thickness = 1.dp, color = c.line)
                NewShelfRow { naming = true }
            }
        }
        QsButton("Done", onDismiss, modifier = Modifier.padding(top = QsSpace.s4))
    }
    if (naming) ShelfNameDialog("New shelf", "", "Make shelf", "“${book.title}” goes on it straight away.", onDismiss = { naming = false }) { raw ->
        naming = false
        bookScope.launch {
            val name = OwnShelves.add(env.prefs, raw) ?: return@launch
            val fresh = env.library.dao.book(book.id) ?: return@launch
            val now = Book(fresh).shelves
            if (name !in now) OwnShelves.setShelves(env, fresh, now + name)
        }
    }
}

/** Name a shelf ("New shelf" / "Rename shelf"). */
@Composable
fun ShelfNameDialog(title: String, initial: String, confirm: String, message: String, onDismiss: () -> Unit, onSave: (String) -> Unit) {
    val c = QsTheme.colors
    var name by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = c.surface,
        title = { Text(title, style = QsTheme.headline(22), color = c.ink) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
                Text(message, style = QsType.body, color = c.ink2)
                QsTextField(name, { name = it }, "Shelf name")
            }
        },
        confirmButton = {
            TextButton({ onSave(name) }, enabled = name.isNotBlank()) { Text(confirm, color = c.accentInk, style = QsType.body.semibold()) }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel", color = c.accentInk, style = QsType.body) } },
    )
}

/** "+ New shelf" as the last row of the shelf list. */
@Composable
private fun NewShelfRow(onClick: () -> Unit) {
    val c = QsTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid + QsSpace.s8)
            .clickable(role = Role.Button, onClick = onClick).padding(horizontal = QsSpace.s12),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        Box(Modifier.size(QsSize.iconL), contentAlignment = Alignment.Center) { QsIcon(R.drawable.ic_qs_plus, tint = c.accentInk) }
        Text("New shelf", style = QsType.body.semibold(), color = c.accentInk)
    }
}

@Composable
private fun ShelfGroup(content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().background(QsTheme.colors.bg, RoundedCornerShape(QsTheme.shapes.card))) { content() }
}

/** A tick-box row for a shelf. 56 dp tall, the whole row toggles. */
@Composable
private fun ShelfCheckRow(title: String, detail: String?, on: Boolean, onToggle: () -> Unit) {
    val c = QsTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid + QsSpace.s8)
            .toggleable(value = on, role = Role.Checkbox, onValueChange = { onToggle() })
            .padding(horizontal = QsSpace.s12),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        val shape = RoundedCornerShape(QsSpace.s4)
        Box(
            Modifier.size(QsSize.iconL).background(if (on) c.accent else c.surface.copy(alpha = 0f), shape)
                .border(2.dp, if (on) c.accent else c.lineStrong, shape),
            contentAlignment = Alignment.Center,
        ) {
            if (on) QsIcon(R.drawable.ic_qs_check, tint = c.onAccent, size = QsSize.iconS)
        }
        Text(title, style = QsType.body, color = c.ink, modifier = Modifier.weight(1f))
        if (detail != null) Text(detail, style = QsType.subheadline, color = c.ink2)
    }
}
