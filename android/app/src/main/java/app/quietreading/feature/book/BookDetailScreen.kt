package app.quietreading.feature.book

import app.quietreading.data.rememberSocial
import app.quietreading.feature.friends.TandemCard
import app.quietreading.feature.friends.FriendsRoutes
import app.quietreading.feature.friends.TandemInviteSheet
import app.quietreading.designsystem.components.QsButtonSize
import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import app.quietreading.R
import app.quietreading.feature.quotes.QuoteEditorSheet
import app.quietreading.feature.settings.QsDialog
import app.quietreading.app.AppNav
import app.quietreading.data.Book
import app.quietreading.data.BookSearch
import app.quietreading.data.SeriesCache
import app.quietreading.data.SeriesGuide
import app.quietreading.feature.explore.openSeries
import app.quietreading.data.WorkIndex
import app.quietreading.feature.add.BookAdder
import app.quietreading.data.ReadingTimer
import androidx.compose.foundation.layout.widthIn
import app.quietreading.data.BookFormat
import app.quietreading.data.LocalApp
import app.quietreading.data.QuoteEntity
import app.quietreading.data.ReadingStatus
import app.quietreading.data.ReadingTime
import app.quietreading.data.SessionEntity
import app.quietreading.designsystem.QsMotion
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.BookCover
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.NoticeKind
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsCard
import app.quietreading.designsystem.components.QsChip
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.QsIconButton
import app.quietreading.designsystem.components.QsListCard
import app.quietreading.designsystem.components.QsListRow
import app.quietreading.feature.library.ShelfPickerSheet
import app.quietreading.designsystem.components.QsProgressBar
import app.quietreading.designsystem.components.QsSegmented
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.semibold
import app.quietreading.feature.progress.gentleAppear
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

private enum class DetailTab { Progress, Quotes, Notes }

/** Flow 7 › Step 2 · Book details: header with the shelf chip, progress, notes, Started / Moods / Source. */
@Composable
fun BookDetailScreen(book: Book, nav: AppNav) {
    val c = QsTheme.colors
    val context = LocalContext.current
    val app = LocalApp.current
    val library = app.library
    val notifier = LocalNotifier.current
    val scope = rememberCoroutineScope()
    var tab by rememberSaveable { mutableStateOf(DetailTab.Progress) }
    var showMove by remember { mutableStateOf(false) }
    var showMoods by remember { mutableStateOf(false) }
    var showShelves by remember { mutableStateOf(false) }
    var showMore by remember { mutableStateOf(false) }
    var confirmRemove by remember { mutableStateOf(false) }
    var coverMenu by remember { mutableStateOf(false) }
    var savingCover by remember { mutableStateOf(false) }
    var editingQuote by remember { mutableStateOf<QuoteEntity?>(null) }
    var deletingQuote by remember { mutableStateOf<QuoteEntity?>(null) }
    var deletingNote by remember { mutableStateOf<SessionEntity?>(null) }

    val notes = book.sessions.filter { !it.note.isNullOrBlank() }.sortedByDescending { it.date }
    val quotes = book.quotes.sortedByDescending { it.date }

    // Cover photo: take one of the book in your hands, or pick one from your photos. Saving is silent.
    fun setCover(bytes: ByteArray?, bitmap: Bitmap?) {
        savingCover = true
        scope.launch {
            val name = if (bitmap != null) app.covers.save(bitmap) else bytes?.let { app.covers.save(it) }
            if (name != null) {
                book.coverFile?.let { app.covers.delete(it) }
                library.save(book.entity.copy(coverFile = name))
            }
            savingCover = false
        }
    }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            val bytes = withContext(Dispatchers.IO) { context.contentResolver.openInputStream(uri)?.use { it.readBytes() } }
            setCover(bytes, null)
        }
    }
    val takePhoto = rememberLauncherForActivityResult(ActivityResultContracts.TakePicturePreview()) { bmp -> if (bmp != null) setCover(null, bmp) }
    val cameraPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) takePhoto.launch(null)
        else notifier.show("Camera is off", "Choose a photo instead, or allow the camera in Settings.", NoticeKind.Info)
    }
    fun openCamera() {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) takePhoto.launch(null)
        else cameraPermission.launch(Manifest.permission.CAMERA)
    }

    var invitingTandem by remember { mutableStateOf(false) }
    val social = rememberSocial()
    val tandem = social.tandemFor(book.matchKey)
    val actions: @Composable () -> Unit = {
        when (book.status) {
            // Primary on top, secondary below. Finished and Did not finish live in the Update screen;
            // the second button invites a friend (Kaja, 15 Dec 2026).
            ReadingStatus.Reading -> Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
                QsButton("Update", { nav.controller.navigate(BookRoutes.update(book.id)) })
                if (tandem == null) QsButton("Invite to tandem", { invitingTandem = true }, kind = QsButtonKind.Secondary)
            }
            ReadingStatus.ToRead -> QsButton("Start reading", { moveBook(book, ReadingStatus.Reading, library, notifier) })
            // From a bookshelf scan: the one thing to do is say where it belongs.
            ReadingStatus.Unsorted -> QsButton("Move to shelf", { showMove = true })
            // Rereads (13 Dec 2026): the finish is kept as an earlier read.
            ReadingStatus.Read -> QsButton("Read it again", { readAgain(book, library, notifier) }, kind = QsButtonKind.Secondary)
            else -> {}
        }
        // Tandem (Figma 5.3): invite a friend to read this book at the same time, or open the tandem.
        // While reading, Invite to tandem is the second button under Update (above).
        if (tandem != null) TandemCard(book, tandem) { nav.controller.navigate(FriendsRoutes.tandem(book.id)) }
        else if (book.status == ReadingStatus.ToRead)
            QsButton("Invite to tandem", { invitingTandem = true }, Modifier.fillMaxWidth(), kind = QsButtonKind.Text, size = QsButtonSize.Small)
    }
    if (invitingTandem) TandemInviteSheet(book) { invitingTandem = false }

    Column(
        Modifier.fillMaxSize().background(c.bg).statusBarsPadding().verticalScroll(rememberScrollState())
            .navigationBarsPadding().padding(horizontal = QsSpace.s20).padding(top = QsSpace.s4, bottom = QsSpace.s40),
        verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
    ) {
        // Top bar: back, share, more.
        Row(Modifier.fillMaxWidth().padding(start = 0.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.padding(start = 0.dp)) { QsIconButton(R.drawable.ic_qs_arrow_left, "Back", onClick = nav::back) }
            Box(Modifier.weight(1f))
            QsIconButton(R.drawable.ic_qs_share, "Share") {
                val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                    .putExtra(Intent.EXTRA_TEXT, "I’m reading ${book.title}" + if (book.author.isNotBlank()) " by ${book.author}" else "")
                context.startActivity(Intent.createChooser(send, null))
            }
            Box {
                QsIconButton(R.drawable.ic_qs_more, "More") { showMore = true }
                DropdownMenu(showMore, { showMore = false }, containerColor = c.surface) {
                    DropdownMenuItem({ Text("Edit details", color = c.ink) }, { showMore = false; nav.controller.navigate(BookRoutes.edit(book.id)) })
                    DropdownMenuItem({ Text("Move to shelf", color = c.ink) }, { showMore = false; showMove = true })
                    DropdownMenuItem({ Text("Remove from library", color = c.error) }, { showMore = false; confirmRemove = true })
                }
            }
        }

        // Header: cover (tap to add/change), title, author, pages, shelf chip.
        Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s16)) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
                Box(Modifier.pressable(label = if (book.coverFile == null) "Add a cover photo" else "Change the cover") { coverMenu = true }
                    .semantics { contentDescription = if (book.coverFile == null) "Add a cover photo" else "Change the cover" },
                    contentAlignment = Alignment.Center) {
                    BookCover(book.coverFile, book.title, width = 112.dp)
                    if (savingCover) CircularProgressIndicator(color = c.ink, strokeWidth = 2.dp)
                }
                Box(Modifier.heightIn(min = QsSize.touchAndroid).pressable { coverMenu = true }.semantics { }, contentAlignment = Alignment.Center) {
                    Text(if (book.coverFile == null) "Add cover" else "Change cover", style = QsType.footnote.semibold(), color = c.accentInk)
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                Text(book.title, style = QsTheme.headline(24), color = c.ink, modifier = Modifier.semantics { heading() })
                if (book.author.isNotBlank()) Text(book.author, style = QsType.subheadline, color = c.ink2)
                val facts = listOfNotNull(
                    book.pageCount?.let { if (book.isAudio) ReadingTime.duration(it) else "$it pages" },
                    book.format.takeIf { it != BookFormat.Paper }?.label,
                    book.language?.takeIf { it != "English" },
                ).joinToString(" · ")
                if (facts.isNotEmpty()) Text(facts, style = QsType.footnote, color = c.ink2)
                QsChip(book.status.bookLabel, selected = true, icon = book.status.icon) { showMove = true }
            }
        }

        QsSegmented(
            listOf(DetailTab.Progress to "Progress", DetailTab.Quotes to "Quotes · ${book.quotes.size}", DetailTab.Notes to "Notes"),
            tab,
        ) { tab = it }

        val fade = if (QsTheme.reduceMotion) 0 else QsMotion.base
        AnimatedContent(tab, transitionSpec = {
            val d = fade
            fadeIn(tween(d)) togetherWith fadeOut(tween(d))
        }, label = "tab") { t ->
            Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s16)) {
                when (t) {
                    DetailTab.Progress -> {
                        if (book.status == ReadingStatus.Reading) {
                            QsCard {
                                val p = book.progress
                                val pages = book.pageCount
                                if (p != null && pages != null) {
                                    QsProgressBar(p)
                                    Text(progressLine(book, pages, p), style = QsType.footnote, color = c.ink2)
                                }
                                TimerRow(book)
                                actions()
                            }
                        } else if (book.status == ReadingStatus.ToRead || book.status == ReadingStatus.Unsorted || book.status == ReadingStatus.Read) actions()
                        NotesSummary(quotes, notes) { tab = DetailTab.Quotes }
                        InfoCard(book, rememberAllBooks().orEmpty(), nav, onShelves = { showShelves = true }) { showMoods = true }
                    }
                    DetailTab.Quotes -> {
                        if (quotes.isEmpty()) {
                            EmptyState(R.drawable.ic_qs_quote, "No quotes yet", "When a line stays with you, save it here with a photo of the page.")
                        } else quotes.forEach { q -> QuoteCard(q, onEdit = { editingQuote = q }, onDelete = { deletingQuote = q }) }
                        QsButton("Add a quote", { nav.controller.navigate("quotes/add/${book.id}") })
                    }
                    DetailTab.Notes -> {
                        if (notes.isEmpty()) {
                            EmptyState(R.drawable.ic_qs_quote, "No notes yet", "Jot down a thought about this book. Notes stay with it.")
                        } else notes.forEach { n ->
                            NoteCard(n, onEdit = { nav.controller.navigate(BookRoutes.note(book.id, edit = n.id)) }, onDelete = { deletingNote = n })
                        }
                        QsButton("Add a note", { nav.controller.navigate(BookRoutes.note(book.id)) })
                    }
                }
            }
        }
    }

    editingQuote?.let { q -> QuoteEditorSheet(book, onDone = { editingQuote = null }, editing = q) }
    deletingQuote?.let { q ->
        QsDialog(
            "Delete this quote?", "It will be removed from this book and your quote widget.",
            "Delete", {
                deletingQuote = null
                bookScope.launch { library.dao.delete(q); notifier.show("Quote deleted", "The book and your other quotes are unchanged.") }
            },
            "Cancel", { deletingQuote = null }, destructive = true,
        )
    }
    deletingNote?.let { n ->
        QsDialog(
            "Delete this note?", "Your progress for this book stays as it is.",
            "Delete", {
                deletingNote = null
                bookScope.launch {
                    if (n.fromPage == n.toPage) library.dao.delete(n) else library.dao.update(n.copy(note = null, noteDrawing = null))
                    notifier.show("Note deleted", "Your progress for this book is unchanged.")
                }
            },
            "Cancel", { deletingNote = null }, destructive = true,
        )
    }
    if (showMove) MoveToShelfSheet(book, notifier, onDismiss = { showMove = false }, onRemove = { showMove = false; confirmRemove = true })
    if (showMoods) MoodsSheet(book) { showMoods = false }
    if (showShelves) ShelfPickerSheet(book) { showShelves = false }
    if (coverMenu) {
        QsSheet({ coverMenu = false }) {
            Text(if (book.coverFile == null) "Add a cover" else "Change the cover", style = QsTheme.headline(22), color = c.ink, modifier = Modifier.semantics { heading() })
            Text("Hold the book flat and fill the frame.", style = QsType.subheadline, color = c.ink2)
            QsListCard(rows = listOf(
                { QsListRow(R.drawable.ic_qs_camera, "Take a photo") { coverMenu = false; openCamera() } },
                { QsListRow(R.drawable.ic_qs_file, "Choose from your photos") {
                    coverMenu = false
                    pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
                } },
            ))
        }
    }
    // Flow 7 › Remove a book
    if (confirmRemove) {
        AlertDialog(
            onDismissRequest = { confirmRemove = false },
            containerColor = c.surface,
            title = { Text("Remove “${book.title}”?", style = QsTheme.headline(22), color = c.ink) },
            text = { Text("Your progress, notes and quotes for this book will be deleted. This can’t be undone.", style = QsType.body, color = c.ink2) },
            confirmButton = {
                TextButton({
                    confirmRemove = false
                    nav.back()
                    bookScope.launch { library.delete(book) }
                }) { Text("Remove", color = c.error, style = QsType.body.semibold()) }
            },
            dismissButton = { TextButton({ confirmRemove = false }) { Text("Cancel", color = c.accentInk, style = QsType.body) } },
        )
    }
}

/** "p. 142 of 310 · 46% · about 3 h 20 min left" */
private fun progressLine(book: Book, pages: Int, progress: Float): String {
    var line = if (book.currentPage == 0) "Not started" else "${book.position()} · ${(progress * 100).roundToInt()}%"
    book.minutesLeft()?.takeIf { it > 0 }?.let { line += " · " + ReadingTime.left(it).lowercase() }
    return line
}

/** "p. 98 · Cozy · from a page photo" */
private fun quoteMeta(q: QuoteEntity): String = listOfNotNull(
    q.page?.let { "p. $it" }, q.mood, if (q.fromPhoto) "from a page photo" else null,
).joinToString(" · ")

@Composable
private fun NotesSummary(quotes: List<QuoteEntity>, notes: List<SessionEntity>, onOpenQuotes: () -> Unit) {
    val c = QsTheme.colors
    val quote = quotes.firstOrNull()
    val latest = notes.firstOrNull()
    if (quote == null && latest == null) return
    QsCard(Modifier.then(if (quote != null) Modifier.pressable(label = "Open quotes", onClick = onOpenQuotes) else Modifier)) {
        Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s8), verticalAlignment = Alignment.CenterVertically) {
            QsIcon(R.drawable.ic_qs_quote, tint = c.accentInk, size = QsSize.iconM)
            Text("Notes & quotes · ${if (quote != null) quotes.size + notes.size else notes.size}", style = QsType.subheadline.semibold(), color = c.ink)
        }
        if (quote != null) {
            Text("“${quote.text}”", style = QsTheme.headline(17), color = c.ink, maxLines = 4)
            Text(quoteMeta(quote), style = QsType.footnote, color = c.ink2)
        } else if (latest != null) {
            Text("“${latest.note}”", style = QsTheme.headline(17), color = c.ink)
            Text("p. ${latest.toPage} · ${dayMonth(latest.date)}", style = QsType.footnote, color = c.ink2)
        }
    }
}

/** ••• on a quote or note: Edit, Delete (red). */
@Composable
private fun ItemMenu(what: String, onEdit: () -> Unit, onDelete: () -> Unit) {
    val c = QsTheme.colors
    var open by remember { mutableStateOf(false) }
    Box {
        QsIconButton(R.drawable.ic_qs_more, "More for this $what", tint = c.ink2) { open = true }
        DropdownMenu(open, { open = false }, containerColor = c.surface) {
            DropdownMenuItem({ Text("Edit $what", color = c.ink) }, { open = false; onEdit() },
                leadingIcon = { QsIcon(R.drawable.ic_qs_pencil, tint = c.ink, size = QsSize.iconM) })
            DropdownMenuItem({ Text("Delete $what", color = c.error) }, { open = false; onDelete() },
                leadingIcon = { QsIcon(R.drawable.ic_qs_trash, tint = c.error, size = QsSize.iconM) })
        }
    }
}

@Composable
private fun QuoteCard(q: QuoteEntity, onEdit: () -> Unit, onDelete: () -> Unit) {
    val c = QsTheme.colors
    val isNew = isRecent(q.date)
    val shape = RoundedCornerShape(QsTheme.shapes.card)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(if (isNew) c.soft2 else c.surface).border(QsSize.stroke, c.line, shape)
            .padding(start = QsSpace.s16, top = QsSpace.s16, bottom = QsSpace.s16, end = QsSpace.s4).gentleAppear(),
    ) {
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
            Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                QsIcon(R.drawable.ic_qs_quote, tint = c.accentInk, size = QsSize.iconS, modifier = Modifier.padding(top = QsSpace.s2))
                Text("“${q.text}”", style = QsTheme.headline(15), color = c.ink)
            }
            Text(listOf(quoteMeta(q), if (isNew) "new" else "").filter { it.isNotEmpty() }.joinToString(" · "), style = QsType.footnote, color = c.ink2)
        }
        Box(Modifier.padding(top = 0.dp)) { ItemMenu("quote", onEdit, onDelete) }
    }
}

@Composable
private fun NoteCard(n: SessionEntity, onEdit: () -> Unit, onDelete: () -> Unit) {
    val c = QsTheme.colors
    val shape = RoundedCornerShape(QsTheme.shapes.card)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(c.surface).border(QsSize.stroke, c.line, shape)
            .padding(start = QsSpace.s16, top = QsSpace.s16, bottom = QsSpace.s16, end = QsSpace.s4).gentleAppear(),
    ) {
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
            Text(n.note.orEmpty(), style = QsType.body, color = c.ink)
            Text("p. ${n.toPage} · ${dayMonth(n.date)}", style = QsType.footnote, color = c.ink2)
        }
        ItemMenu("note", onEdit, onDelete)
    }
}

@Composable
private fun InfoCard(book: Book, library: List<Book>, nav: AppNav, onShelves: () -> Unit, onMoods: () -> Unit) {
    val context = LocalContext.current
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    var next by remember { mutableStateOf<SeriesGuide.Next?>(null) }
    androidx.compose.runtime.LaunchedEffect(book.entity.seriesId, library.size) {
        val id = book.entity.seriesId ?: return@LaunchedEffect
        SeriesCache.ensure(context, setOf(id))
        next = SeriesGuide.next(context, book, library)
    }
    val rows = buildList<@Composable () -> Unit> {
        add { QsListRow(R.drawable.ic_qs_calendar, "Started", dayMonth(book.startedDate)) }
        val finished = book.dateFinished
        if (book.status == ReadingStatus.Read && finished != null) {
            val stars = book.stars ?: book.entity.rating?.toDouble()
            add { QsListRow(R.drawable.ic_qs_check, "Finished", dayMonth(finished, year = true) + (stars?.let { " · ★ ${starsText(it)}" } ?: "")) }
        }
        if (book.previousReads.isNotEmpty()) add { QsListRow(R.drawable.ic_qs_refresh, "Read before", readBeforeLine(book.previousReads)) }
        add { QsListRow(R.drawable.ic_qs_tag, "Moods", book.moods.ifEmpty { null }?.joinToString(" · ") ?: "Add how it felt", onClick = onMoods) }
        // The reader's own shelves (Favourites, Book club…), next to the status shelf.
        add { QsListRow(R.drawable.ic_qs_bookmark, "Shelves", book.shelves.ifEmpty { null }?.joinToString(" · ") ?: "Add to a shelf", onClick = onShelves) }
        WorkIndex.label(book.seriesName, book.seriesNumber)?.let { label ->
            // Tap for every book in the series, in order.
            val id = book.entity.seriesId
            val name = book.seriesName
            add {
                QsListRow(R.drawable.ic_qs_library, "Series", label, onClick = if (id != null && name != null) ({
                    nav.openSeries(WorkIndex.Series(id, name, book.seriesNumber), book.author.substringBefore(", "), book.title)
                }) else null)
            }
        }
        val n = next
        if (n != null && book.status != ReadingStatus.ToRead) add {
            QsListRow(R.drawable.ic_qs_bookmark, "Next in the series",
                subtitle = "${n.title} · Book ${java.text.DecimalFormat("0.#").format(n.number)}",
                value = if (n.onShelf != null) "On Want to read" else "Add") {
                val mine = n.onShelf
                if (mine != null) nav.openBook(mine.id)
                else bookScope.launch {
                    // "Next in the series" → Want to read (never started), with its cover and details.
                    val match = BookSearch.search("${n.title} ${n.author}").firstOrNull { WorkIndex.key(it.title).startsWith(WorkIndex.key(n.title).take(10)) }
                    BookAdder.add(env, notifier, n.title, n.author, match?.isbn, match?.pageCount, ReadingStatus.ToRead, null, match?.coverUrl)
                }
            }
        }
        add { QsListRow(R.drawable.ic_qs_link, "Source", book.source.label) }
    }
    QsListCard(rows = rows)
}

/** Calm reading timer: "Start the reading timer" or, while it runs, the time so far and Stop (notification too). */
@Composable
private fun TimerRow(book: Book) {
    val c = QsTheme.colors
    val context = LocalContext.current
    val started = ReadingTimer.started
    val askNotifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ReadingTimer.start(context, book) }
    if (ReadingTimer.isRunning(book) && started != null) {
        var now by remember { mutableStateOf(System.currentTimeMillis()) }
        androidx.compose.runtime.LaunchedEffect(started) { while (true) { now = System.currentTimeMillis(); kotlinx.coroutines.delay(1000) } }
        val secs = ((now - started) / 1000).coerceAtLeast(0)
        val clock = if (secs >= 3600) "%d:%02d:%02d".format(secs / 3600, secs / 60 % 60, secs % 60) else "%d:%02d".format(secs / 60, secs % 60)
        Row(
            Modifier.fillMaxWidth().background(c.soft2, RoundedCornerShape(QsTheme.shapes.field)).padding(QsSpace.s12),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
        ) {
            QsIcon(R.drawable.ic_qs_book, tint = c.accentInk, size = QsSize.iconM)
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}) {
                Text("Reading now", style = QsType.footnote.semibold(), color = c.ink)
                Text(clock, style = QsType.footnote, color = c.ink2)
            }
            QsButton("Stop", { ReadingTimer.stop(context) }, Modifier.widthIn(max = 120.dp), kind = QsButtonKind.Secondary,
                size = QsButtonSize.Small)
        }
    } else {
        Row(
            Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid)
                .pressable(label = "Start the reading timer") {
                    // The quiet clock shows as a notification: ask once (Android 13+). The timer runs either way.
                    if (android.os.Build.VERSION.SDK_INT >= 33 && !app.quietreading.feature.settings.Notifications.allowed(context)) {
                        askNotifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                    } else ReadingTimer.start(context, book)
                },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8, Alignment.CenterHorizontally),
        ) {
            QsIcon(R.drawable.ic_qs_calendar, tint = c.accentInk, size = QsSize.iconM)
            Text("Start the reading timer", style = QsType.subheadline.semibold(), color = c.accentInk)
        }
    }
}
