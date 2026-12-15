package app.quietreading.feature.library

import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.onClick
import app.quietreading.designsystem.components.QsProfileButton
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.navigation.NavGraphBuilder
import androidx.navigation.compose.composable
import app.quietreading.R
import app.quietreading.app.AppNav
import app.quietreading.app.Routes
import app.quietreading.data.Book
import app.quietreading.data.LocalApp
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.QsMotion
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.BookCover
import app.quietreading.designsystem.components.ChipFlow
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsChip
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.QsIconButton
import app.quietreading.designsystem.components.QsProgressBar
import app.quietreading.designsystem.components.ScreenHeader
import app.quietreading.designsystem.components.TabScreen
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.designsystem.semibold
import app.quietreading.feature.add.QsTextField
import kotlinx.coroutines.launch
import java.util.Calendar

fun NavGraphBuilder.libraryGraph(nav: AppNav) {
    composable(Routes.LIBRARY) { LibraryScreen(nav) }
}

/** Flow 7 › Step 1 · Library: shelves with counts, a 3-column grid, search, sort & filter. */
@Composable
fun LibraryScreen(nav: AppNav) {
    val books = LocalApp.current.library.books.collectAsState(initial = null).value ?: return
    if (books.isEmpty()) { EmptyLibrary(nav); return }

    var shelfRaw by rememberSaveable { mutableStateOf(ReadingStatus.Reading.raw) }
    // After Scan a bookshelf: open on All, where the new "Not sorted yet" books are.
    androidx.compose.runtime.LaunchedEffect(app.quietreading.feature.add.LibraryRequest.openAll) {
        if (app.quietreading.feature.add.LibraryRequest.openAll) { shelfRaw = ReadingStatus.Unsorted.raw; app.quietreading.feature.add.LibraryRequest.openAll = false }
    }
    val shelf = ReadingStatus.of(shelfRaw)
    // One of the reader's own shelves, when its chip is chosen (then `shelf` is ignored).
    var ownShelf by rememberSaveable { mutableStateOf<String?>(null) }
    val (storedShelves, _) = app.quietreading.data.rememberPref(app.quietreading.data.Keys.ownShelves, "")
    val ownShelves = app.quietreading.data.OwnShelves.all(storedShelves, books)
    var naming by remember { mutableStateOf<String?>(null) }   // "" = new shelf, a name = rename it
    var shelfMenu by remember { mutableStateOf<String?>(null) }
    var deleting by remember { mutableStateOf<String?>(null) }
    val env = LocalApp.current
    var picked by rememberSaveable { mutableStateOf(false) }
    var searching by rememberSaveable { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var filter by remember { mutableStateOf(LibraryFilter()) }
    var showFilter by remember { mutableStateOf(false) }
    // Press and hold a book: Open, Move to shelf, Remove.
    var menuBook by rememberSaveable { mutableStateOf<Long?>(null) }
    books.firstOrNull { it.id == menuBook }?.let { b ->
        app.quietreading.feature.book.BookLongPressMenu(b, onOpen = { nav.openBook(b.id) }, onDismiss = { menuBook = null },
            onFinish = { nav.controller.navigate(app.quietreading.feature.book.BookRoutes.finish(b.id)) })
    }
    // `Unsorted` stands for the All chip: every book you own, including ones not sorted onto a shelf yet (Kaja, 30 Nov).
    fun count(s: ReadingStatus) = if (s == ReadingStatus.Unsorted) books.size else books.count { it.status == s }

    // Opens a specific shelf (Home › Up next › See all → Want to read); otherwise the first shelf with books.
    LaunchedEffect(nav.requestedShelf, books.isNotEmpty()) {
        val wanted = nav.requestedShelf
        if (wanted != null) {
            shelfRaw = wanted.raw; ownShelf = null; picked = true; nav.requestedShelf = null
        } else if (!picked) {
            picked = true
            if (count(shelf) == 0) ReadingStatus.shelves.firstOrNull { count(it) > 0 }?.let { shelfRaw = it.raw }
        }
    }

    val q = query.trim().lowercase()
    val shelfBooks = ownShelf?.let { o -> books.filter { o in it.shelves } }
        ?: if (shelf == ReadingStatus.Unsorted) books else books.filter { it.status == shelf }
    val visible = filter.apply(shelfBooks)
        .filter { q.isEmpty() || it.title.lowercase().contains(q) || it.author.lowercase().contains(q) }

    TabScreen("Library", header = {
        ScreenHeader("Library") {
            QsIconButton(R.drawable.ic_qs_search, if (searching) "Close search" else "Search") {
                searching = !searching
                if (!searching) query = ""
            }
            QsIconButton(R.drawable.ic_qs_sort, "Sort and filter") { showFilter = true }
            QsProfileButton()
        }
    }) {
        if (searching) {
            QsTextField(query, { query = it }, "Title or author", label = "Search", leadingIcon = R.drawable.ic_qs_search,
                imeAction = ImeAction.Search, capitalization = KeyboardCapitalization.None)
        } else {
            InlineAddBook(books, onAddByPhoto = nav.showAddSheet)
        }
        ShelfChips(shelf, ::count, ownShelf, ownShelves.map { n -> n to books.count { n in it.shelves } },
            onOwn = { ownShelf = it }, onOwnMenu = { shelfMenu = it }, onNew = { naming = "" }) { ownShelf = null; shelfRaw = it.raw }
        val inMs = if (QsTheme.reduceMotion) 0 else QsMotion.base
        val outMs = if (QsTheme.reduceMotion) 0 else QsMotion.fast
        AnimatedContent(
            targetState = Triple(ownShelf ?: shelf, filter, visible.map { it.id }),
            transitionSpec = { fadeIn(tween(inMs)) togetherWith fadeOut(tween(outMs)) },
            label = "shelf",
        ) { _ ->
            when {
                visible.isEmpty() && q.isNotEmpty() -> NoResults(query) { nav.showAddSheet() }
                visible.isEmpty() -> EmptyShelf(shelf, own = ownShelf != null)
                else -> Grid(visible, showsShelf = ownShelf == null && shelf == ReadingStatus.Unsorted, onMenu = { menuBook = it.id }) { nav.openBook(it.id) }
            }
        }
    }
    // Own shelf: press and hold its chip to rename or delete it.
    shelfMenu?.let { name ->
        app.quietreading.feature.book.QsSheet({ shelfMenu = null }) {
            Text(name, style = QsTheme.headline(22), color = QsTheme.colors.ink, modifier = Modifier.semantics { heading() })
            QsButton("Rename", { shelfMenu = null; naming = name }, kind = QsButtonKind.Outline)
            QsButton("Delete shelf", { shelfMenu = null; deleting = name }, kind = QsButtonKind.Destructive)
        }
    }
    naming?.let { old ->
        ShelfNameDialog(if (old.isEmpty()) "New shelf" else "Rename shelf", old, if (old.isEmpty()) "Make shelf" else "Save",
            if (old.isEmpty()) "For example Favourites or Book club." else "The books on it stay where they are.",
            onDismiss = { naming = null }) { raw ->
            naming = null
            app.quietreading.feature.book.bookScope.launch {
                if (old.isEmpty()) app.quietreading.data.OwnShelves.add(env.prefs, raw)?.let { ownShelf = it }
                else {
                    app.quietreading.data.OwnShelves.rename(env, old, raw, books)
                    if (ownShelf == old) ownShelf = raw.trim()
                }
            }
        }
    }
    deleting?.let { name ->
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { deleting = null },
            containerColor = QsTheme.colors.surface,
            title = { Text("Delete the shelf “$name”?", style = QsTheme.headline(22), color = QsTheme.colors.ink) },
            text = { Text("Its books stay in your Library.", style = QsType.body, color = QsTheme.colors.ink2) },
            confirmButton = {
                androidx.compose.material3.TextButton({
                    deleting = null
                    if (ownShelf == name) { ownShelf = null; shelfRaw = ReadingStatus.Unsorted.raw }
                    app.quietreading.feature.book.bookScope.launch { app.quietreading.data.OwnShelves.delete(env, name, books) }
                }) { Text("Delete shelf", color = QsTheme.colors.error, style = QsType.body.semibold()) }
            },
            dismissButton = { androidx.compose.material3.TextButton({ deleting = null }) { Text("Cancel", color = QsTheme.colors.accentInk, style = QsType.body) } },
        )
    }
    if (showFilter) SortFilterSheet(filter, shelfBooks, onApply = { filter = it; showFilter = false }, onDismiss = { showFilter = false })
}

/** All first, then the four shelves. */
private val chipOrder = listOf(ReadingStatus.Unsorted) + ReadingStatus.shelves

/** Shelf chips, edge to edge, keeping the selected shelf in view. */
@Composable
private fun ShelfChips(
    shelf: ReadingStatus, count: (ReadingStatus) -> Int,
    ownShelf: String?, own: List<Pair<String, Int>>,
    onOwn: (String) -> Unit, onOwnMenu: (String) -> Unit, onNew: () -> Unit,
    onSelect: (ReadingStatus) -> Unit,
) {
    val state = rememberLazyListState()
    val reduce = QsTheme.reduceMotion
    LaunchedEffect(shelf, ownShelf) {
        // Own shelves come after the five chips and the divider.
        val i = ownShelf?.let { o -> chipOrder.size + 1 + own.indexOfFirst { it.first == o } } ?: chipOrder.indexOf(shelf)
        // Keep the chip before the selected one in view, so All is never cut off at the edge.
        val (item, offset) = if (i <= 1) 0 to 0 else i to -80
        if (reduce) state.scrollToItem(item, offset) else state.animateScrollToItem(item, offset)
    }
    // Break out of the 20 dp page margins so chips scroll to the screen edges.
    LazyRow(
        state = state,
        modifier = Modifier.layout { m, c ->
            val extra = QsSpace.s20.roundToPx() * 2
            val p = m.measure(c.copy(maxWidth = c.maxWidth + extra, minWidth = c.minWidth + extra))
            layout(c.maxWidth, p.height) { p.place(-extra / 2, 0) }
        },
        contentPadding = PaddingValues(horizontal = QsSpace.s20),
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s8),
    ) {
        itemsIndexed(chipOrder) { _, s ->
            QsChip("${if (s == ReadingStatus.Unsorted) "All" else s.shelfName} ${count(s)}", selected = ownShelf == null && shelf == s) { onSelect(s) }
        }
        // The reader's own shelves, after a thin divider (Kaja, 12 Dec 2026). Press and hold to rename or delete.
        item {
            Box(Modifier.padding(vertical = QsSpace.s12).size(width = 1.dp, height = QsSpace.s20).background(QsTheme.colors.line))
        }
        itemsIndexed(own) { _, (name, n) ->
            QsChip("$name $n", selected = ownShelf == name, onLongClick = { onOwnMenu(name) }, longClickLabel = "Rename or delete") { onOwn(name) }
        }
        item { QsChip("New shelf", icon = R.drawable.ic_qs_plus) { onNew() } }
    }
}

@Composable
private fun Grid(books: List<Book>, showsShelf: Boolean = false, onMenu: (Book) -> Unit = {}, onOpen: (Book) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s16)) {
        books.chunked(3).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
                row.forEach { b -> LibraryTile(b, Modifier.weight(1f), showsShelf, onMenu = { onMenu(b) }) { onOpen(b) } }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** Figma: Books › Book grid cell. Cover, title, then progress (reading) or ★ rating. */
@Composable
private fun LibraryTile(book: Book, modifier: Modifier, showsShelf: Boolean, onMenu: () -> Unit, onClick: () -> Unit) {
    // In All: books not sorted onto a shelf yet get a small "Not sorted yet" tag.
    val unsorted = showsShelf && book.status == ReadingStatus.Unsorted
    val c = QsTheme.colors
    Column(
        modifier.pressable(label = "Open", onLongClick = onMenu, longClickLabel = "More options") { onClick() }
            .clearAndSetSemantics {
                contentDescription = if (unsorted) "${book.title}, ${book.author}, not sorted yet" else "${book.title}, ${book.author}"; role = Role.Button
                onClick("Open") { onClick(); true }
                onLongClick("More options") { onMenu(); true }
            },
        verticalArrangement = Arrangement.spacedBy(QsSpace.s8),
    ) {
        BookCover(book.coverFile, book.title, width = null)
        Text(book.title, style = QsType.footnote.medium(), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        val progress = book.progress
        val stars = book.stars ?: book.entity.rating?.toDouble()
        if (unsorted) {
            Text("Not sorted yet", style = QsType.caption2.medium(), color = c.accentInk,
                modifier = Modifier.background(c.soft, androidx.compose.foundation.shape.CircleShape).padding(horizontal = QsSpace.s8, vertical = QsSpace.s2))
        } else if (book.status == ReadingStatus.Reading && progress != null && book.currentPage > 0) {
            QsProgressBar(progress, small = true)
        } else if (stars != null) {
            Text("★ ${formatStars(stars)}", style = QsType.caption, color = c.ink2)
        }
    }
}

private fun formatStars(v: Double) = if (v % 1.0 == 0.0) v.toInt().toString() else v.toString()

/** Flow 7 › No search results. */
@Composable
private fun NoResults(query: String, onAdd: () -> Unit) {
    val c = QsTheme.colors
    Column(Modifier.fillMaxWidth().padding(top = QsSpace.s40), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
        QsIcon(R.drawable.ic_qs_search, tint = c.ink, size = QsSpace.s40)
        Text("No books match “$query”", style = QsTheme.headline(22), color = c.ink, textAlign = TextAlign.Center)
        Text("Check the spelling, or add the book by photographing its cover.", style = QsType.subheadline, color = c.ink2, textAlign = TextAlign.Center)
        Spacer(Modifier.size(QsSpace.s4))
        QsButton("Add by photo", onAdd)
    }
}

/** Flow 7 › Empty shelf: three soft spines and a calm line. */
@Composable
private fun EmptyShelf(shelf: ReadingStatus, own: Boolean = false) {
    val c = QsTheme.colors
    val message = if (own) "Add books to this shelf from a book’s page, or press and hold a book." else when (shelf) {
        ReadingStatus.Reading -> "Books you’re reading show up here. Pick one from Want to read when you’re ready."
        ReadingStatus.ToRead -> "Books you’d like to read one day land here."
        ReadingStatus.Read -> "Finished books gather here, one by one."
        ReadingStatus.Stopped -> "Books you stop reading land here. No judgement."
        ReadingStatus.Unsorted -> "Every book you own shows up here."
    }
    Column(
        Modifier.fillMaxWidth().padding(top = QsSpace.s40).semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        Row(Modifier.padding(vertical = QsSpace.s8).clearAndSetSemantics {}, verticalAlignment = Alignment.Bottom) {
            val shape = RoundedCornerShape(QsTheme.shapes.cover)
            Box(Modifier.size(64.dp, 96.dp).rotate(-7f).background(c.soft, shape))
            Box(Modifier.size(64.dp, 96.dp).background(c.soft2, shape))
            Box(Modifier.size(64.dp, 96.dp).rotate(7f).background(c.soft, shape))
        }
        Text("Nothing here, and that’s fine", style = QsTheme.headline(22), color = c.ink, textAlign = TextAlign.Center)
        Text(message, style = QsType.subheadline, color = c.ink2, textAlign = TextAlign.Center)
    }
}

/** Flow 10 › Library · empty: no books at all. Inline buttons (tab screen rule). */
@Composable
private fun EmptyLibrary(nav: AppNav) {
    TabScreen("Library", header = { ScreenHeader("Library") { QsProfileButton() } }) {
        EmptyState(R.drawable.ic_qs_library, "Your library starts here", "Add books by photo, title or barcode, or bring them over from Goodreads.")
        QsButton("Add a book", { nav.showAddSheet() })
        QsButton("Import a library", { nav.openImport() }, kind = QsButtonKind.Outline)
    }
}

// MARK: Sort & filter

enum class LibrarySort(val label: String) { Recent("Recently updated"), Title("Title"), Author("Author"), Rating("My rating") }

enum class FinishedIn {
    ThisYear, LastYear, Earlier;

    val label: String get() {
        val year = Calendar.getInstance().get(Calendar.YEAR)
        return when (this) { ThisYear -> "$year"; LastYear -> "${year - 1}"; Earlier -> "Earlier" }
    }

    fun contains(date: Long?): Boolean {
        date ?: return false
        val year = Calendar.getInstance().get(Calendar.YEAR)
        val y = Calendar.getInstance().apply { timeInMillis = date }.get(Calendar.YEAR)
        return when (this) { ThisYear -> y == year; LastYear -> y == year - 1; Earlier -> y < year - 1 }
    }
}

data class LibraryFilter(
    val sort: LibrarySort = LibrarySort.Recent,
    val moods: Set<String> = emptySet(),
    val finishedIn: Set<FinishedIn> = emptySet(),
) {
    fun apply(books: List<Book>): List<Book> = books
        .filter { moods.isEmpty() || it.moods.any { m -> m in moods } }
        .filter { b -> finishedIn.isEmpty() || finishedIn.any { it.contains(b.dateFinished) } }
        .let { list ->
            when (sort) {
                LibrarySort.Recent -> list.sortedByDescending { it.lastUpdated }
                LibrarySort.Title -> list.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.title })
                LibrarySort.Author -> list.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.author })
                LibrarySort.Rating -> list.sortedByDescending { it.stars ?: (it.entity.rating ?: 0).toDouble() }
            }
        }
}

/** Flow 7 › Sort & filter sheet. Changes apply with "Show N books". */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SortFilterSheet(filter: LibraryFilter, books: List<Book>, onApply: (LibraryFilter) -> Unit, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    var draft by remember { mutableStateOf(filter) }
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()
    val base = listOf("Cozy", "Slow", "Hopeful", "Dark", "Funny")
    val moodOptions = base + (books.flatMap { it.moods }.toSet() - base.toSet()).sorted()
    // `books` = the books on the chosen chip, for "Show N books".
    val resultCount = draft.apply(books).size

    ModalBottomSheet(
        onDismissRequest = onDismiss, sheetState = state, containerColor = c.surface,
        shape = RoundedCornerShape(topStart = QsTheme.shapes.sheet, topEnd = QsTheme.shapes.sheet),
    ) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding()) {
            Column(
                Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = QsSpace.s20).padding(top = QsSpace.s8),
                verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
            ) {
                Text("Sort & filter", style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
                Section("Sort by") {
                    LibrarySort.entries.forEach { s -> QsChip(s.label, draft.sort == s) { draft = draft.copy(sort = s) } }
                }
                Section("Mood") {
                    moodOptions.forEach { m ->
                        QsChip(m, m in draft.moods) { draft = draft.copy(moods = if (m in draft.moods) draft.moods - m else draft.moods + m) }
                    }
                }
                Section("Finished in") {
                    FinishedIn.entries.forEach { f ->
                        QsChip(f.label, f in draft.finishedIn) { draft = draft.copy(finishedIn = if (f in draft.finishedIn) draft.finishedIn - f else draft.finishedIn + f) }
                    }
                }
            }
            Box(Modifier.fillMaxWidth().padding(horizontal = QsSpace.s20).padding(top = QsSpace.s12, bottom = QsSpace.s24)) {
                QsButton(if (resultCount == 1) "Show 1 book" else "Show $resultCount books", {
                    scope.launch { state.hide() }.invokeOnCompletion { onApply(draft) }
                })
            }
        }
    }
}

@Composable
private fun Section(title: String, chips: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
        Text(title.uppercase(), style = QsType.caption.semibold().copy(letterSpacing = 0.72.sp), color = QsTheme.colors.ink2,
            modifier = Modifier.semantics { heading() })
        ChipFlow { chips() }
    }
}
