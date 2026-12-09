package app.quietreading.feature.explore

import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.navigation.NavGraphBuilder
import androidx.navigation.compose.composable
import app.quietreading.R
import app.quietreading.app.AppNav
import app.quietreading.app.Routes
import app.quietreading.data.Book
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.InfoBanner
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsButtonSize
import app.quietreading.designsystem.components.QsChip
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.QsIconButton
import app.quietreading.designsystem.components.QsProfileButton
import app.quietreading.designsystem.components.ScreenHeader
import app.quietreading.designsystem.components.TabScreen
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.feature.add.QsTextField
import app.quietreading.feature.book.rememberAllBooks
import app.quietreading.feature.progress.gentleAppear
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.coroutineScope
import java.text.NumberFormat

object ExploreRoutes {
    const val BOOK = "explore/book"
    const val AUTHOR = "explore/author"
    const val SERIES = "explore/series"
}

/** The book opened from Explore (kept here instead of in the route: it isn't on the phone yet). */
internal object ExploreSelection {
    var book by mutableStateOf<ExploreBook?>(null)
    var author by mutableStateOf<ExploreAuthor?>(null)
    /** Where back goes from a book: "Explore", or the author's name. */
    var backTitle by mutableStateOf("Explore")
    var series by mutableStateOf<app.quietreading.data.WorkIndex.Series?>(null)
    var seriesAuthor by mutableStateOf("")
    var seriesBack by mutableStateOf("Back")
}

internal fun AppNav.openExploreBook(b: ExploreBook, backTitle: String = "Explore") {
    ExploreSelection.book = b; ExploreSelection.backTitle = backTitle
    controller.navigate(ExploreRoutes.BOOK)
}

/** Every book in a series, in order (from a book's "Book 2 of …" line or its Series row). */
fun AppNav.openSeries(s: app.quietreading.data.WorkIndex.Series, author: String, backTitle: String) {
    ExploreSelection.series = s; ExploreSelection.seriesAuthor = author; ExploreSelection.seriesBack = backTitle
    controller.navigate(ExploreRoutes.SERIES)
}

internal fun AppNav.openExploreAuthor(a: ExploreAuthor) {
    ExploreSelection.author = a
    controller.navigate(ExploreRoutes.AUTHOR)
}

/** Flow 12 · Explore (Figma 268:13166). */
fun NavGraphBuilder.exploreGraph(nav: AppNav) {
    composable(Routes.EXPLORE) { ExploreScreen(nav) }
    composable(ExploreRoutes.BOOK) { ExploreSelection.book?.let { ExploreBookScreen(it, nav, ExploreSelection.backTitle) } }
    composable(ExploreRoutes.AUTHOR) { ExploreSelection.author?.let { ExploreAuthorScreen(it, nav) } }
    composable(ExploreRoutes.SERIES) {
        ExploreSelection.series?.let { SeriesScreen(it, ExploreSelection.seriesAuthor, ExploreSelection.seriesBack, nav) }
    }
}

/** Same book on the reader's shelf: title + first author, letters only. */
internal fun shelfKey(title: String, author: String): String {
    val t = title.lowercase().filter { it.isLetterOrDigit() }
    val a = author.substringBefore(",").lowercase().filter { it.isLetter() }
    return "$t|$a"
}

private enum class LoadState { Idle, Loading, Slow, Loaded, Offline, Failed }

/** "See all" on a shelf: that genre (and only recent books for the "New in …" shelves). */
private data class SeeAll(val genre: ExploreGenre, val recent: Boolean)

/** One horizontal shelf on the Explore home. */
private data class BrowseShelf(
    val id: String, val title: String, val seeAll: SeeAll? = null,
    val books: List<ExploreBook> = emptyList(), val state: LoadState = LoadState.Loading,
)

/** Lets a horizontal row run to the screen edges inside the 20 dp page margins. */
private fun Modifier.fullBleed(side: Dp) = layout { measurable, constraints ->
    val extra = side.roundToPx() * 2
    val p = measurable.measure(constraints.copy(minWidth = constraints.minWidth + extra, maxWidth = constraints.maxWidth + extra))
    layout(p.width - extra, p.height) { p.place(-extra / 2, 0) }
}

/**
 * Browse (genre chips, "Classics you might like", Authors to discover) → search or filter → results → book preview.
 * Everything is real: Open Library search, filters and covers (see [ExploreCatalog]).
 */
@Composable
fun ExploreScreen(nav: AppNav) {
    val c = QsTheme.colors
    val allBooks = rememberAllBooks()
    val shelf = allBooks.orEmpty()
    val ctx = androidx.compose.ui.platform.LocalContext.current
    remember { ExploreCatalog.diskDir = java.io.File(ctx.cacheDir, "explore") }
    var text by rememberSaveable { mutableStateOf("") }
    var filters by remember { mutableStateOf(ExploreFilters()) }
    var sort by rememberSaveable { mutableStateOf(ExploreSort.BestMatch) }
    var showAll by rememberSaveable { mutableStateOf(false) }
    var showFilters by rememberSaveable { mutableStateOf(false) }

    // Browse: Trending this week · Because you read … · Popular lately · New in four genres · Classics.
    val shelves = remember { mutableStateListOf<BrowseShelf>() }
    var browseState by remember { mutableStateOf(LoadState.Loading) }
    var browseTry by remember { mutableIntStateOf(0) }
    var menuBook by remember { mutableStateOf<ExploreBook?>(null) }

    val results = remember { mutableStateListOf<ExploreBook>() }
    var total by remember { mutableIntStateOf(0) }
    var page by remember { mutableIntStateOf(1) }
    var resultsState by remember { mutableStateOf(LoadState.Idle) }
    var resultsTry by remember { mutableIntStateOf(0) }
    var loadingMore by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    val browsing = text.isBlank() && filters.isEmpty && !showAll
    val shelfByKey = remember(shelf) { shelf.associateBy { shelfKey(it.title, it.author) } }

    // Shelves load side by side (staggered for Open Library) and appear as each one arrives.
    // Every shelf shows its skeleton straight away; "Because you read" works out its genre while the others load.
    LaunchedEffect(browseTry, allBooks != null) {
        if (allBooks == null) return@LaunchedEffect
        if (browseTry == 0 && shelves.any { it.state == LoadState.Loaded }) return@LaunchedEffect
        val keys = shelfByKey.keys
        val recent = shelf.filter { it.status != ReadingStatus.ToRead && it.status != ReadingStatus.Unsorted }.maxByOrNull { it.lastUpdated }
        val newIn = listOf(ExploreGenre.Fantasy, ExploreGenre.Romance, ExploreGenre.Mystery, ExploreGenre.ScienceFiction)
        val plan = buildList {
            add(BrowseShelf("trending", "Trending this week"))
            recent?.let { add(BrowseShelf("because", "Because you read ${it.title}")) }
            add(BrowseShelf("popular", "Popular lately"))
            newIn.forEach { g -> add(BrowseShelf("new-${g.name}", "New in ${g.title.lowercase()}", SeeAll(g, recent = true))) }
            add(BrowseShelf("classics", "Classics you might like", SeeAll(ExploreGenre.Classics, recent = false)))
        }
        shelves.clear(); shelves.addAll(plan)
        browseState = LoadState.Loading
        val slow = launch { delay(8_000); if (browseState == LoadState.Loading) browseState = LoadState.Slow }
        coroutineScope {
            plan.forEachIndexed { i, s ->
                launch {
                    delay(250L * i)
                    var genre: ExploreGenre? = null
                    val outcome = try {
                        when (s.id) {
                            "trending" -> ExploreCatalog.trending("weekly", keys)
                            // Popular lately: what readers open most this month, from any year. The month's list starts
                            // much like the week's, so it fetches more and the page keeps the ones not on Trending.
                            "popular" -> ExploreCatalog.trending("monthly", keys, count = 30)
                            "because" -> {
                                val (found, year) = ExploreCatalog.genres(recent!!.title, recent.author)
                                val g = found.firstOrNull { it != ExploreGenre.Classics && it != ExploreGenre.NonFiction }
                                if (g == null) emptyList() else {
                                    genre = g
                                    // A classic (before 1950) leads to more classics of that kind, not this year's bestsellers.
                                    val gs = if ((year ?: 2000) < 1950) setOf(g, ExploreGenre.Classics) else setOf(g)
                                    ExploreCatalog.shelf(ExploreFilters(genres = gs), excluding = keys + shelfKey(recent.title, recent.author))
                                }
                            }
                            "classics" -> ExploreCatalog.shelf(ExploreFilters(genres = setOf(ExploreGenre.Classics)), excluding = keys)
                            else -> ExploreCatalog.shelf(ExploreFilters(genres = setOf(ExploreGenre.valueOf(s.id.removePrefix("new-")))), since = 2015, excluding = keys)
                        }
                    } catch (e: CancellationException) { throw e } catch (e: Exception) { android.util.Log.w("Explore", "Shelf ${s.id} failed", e); e }
                    val idx = shelves.indexOfFirst { it.id == s.id }.takeIf { it >= 0 } ?: return@launch
                    @Suppress("UNCHECKED_CAST")
                    shelves[idx] = when (outcome) {
                        is List<*> -> {
                            val books = outcome as List<ExploreBook>
                            if (books.isNotEmpty()) browseState = LoadState.Loaded
                            shelves[idx].copy(books = books, state = LoadState.Loaded, seeAll = genre?.let { SeeAll(it, false) } ?: shelves[idx].seeAll)
                        }
                        is ExploreOffline -> shelves[idx].copy(state = LoadState.Offline)
                        else -> shelves[idx].copy(state = LoadState.Failed)
                    }
                }
            }
        }
        slow.cancel()
        if (shelves.none { it.state == LoadState.Loaded && it.books.isNotEmpty() }) {
            browseState = if (shelves.any { it.state == LoadState.Offline }) LoadState.Offline else LoadState.Failed
        }
    }

    LaunchedEffect(text, filters, sort, showAll, resultsTry) {
        if (browsing) { resultsState = LoadState.Idle; return@LaunchedEffect }
        if (text.isNotEmpty()) delay(400)   // wait for the reader to stop typing
        resultsState = LoadState.Loading
        val slow = launch { delay(8_000); if (resultsState == LoadState.Loading) resultsState = LoadState.Slow }
        resultsState = try {
            val p = ExploreCatalog.search(text, filters, sort)
            results.clear(); results.addAll(p.books); total = p.total; page = 1
            LoadState.Loaded
        } catch (e: ExploreOffline) { LoadState.Offline } catch (e: CancellationException) { throw e } catch (e: Exception) { LoadState.Failed }
        slow.cancel()
    }

    fun loadMore() {
        if (loadingMore || results.size >= total) return
        loadingMore = true
        scope.launch {
            runCatching { ExploreCatalog.search(text, filters, sort, page = page + 1) }.getOrNull()?.let { p ->
                val known = results.map { it.id }.toSet()
                results.addAll(p.books.filter { it.id !in known }); page += 1
            }
            loadingMore = false
        }
    }

    fun open(b: ExploreBook) = nav.openExploreBook(b)

    TabScreen("Explore", header = { ScreenHeader("Explore") { QsProfileButton() } }) {
        // Search row: field + filters button.
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
            QsTextField(text, { text = it }, "Title, author or ISBN", Modifier.weight(1f), leadingIcon = R.drawable.ic_qs_search,
                imeAction = ImeAction.Search, capitalization = KeyboardCapitalization.None)
            if (text.isNotEmpty()) QsIconButton(R.drawable.ic_qs_close, "Clear search", tint = c.ink2) { text = "" }
            Box(
                Modifier.size(QsSize.touchAndroid).background(if (filters.isEmpty) c.surface else c.soft, CircleShape)
                    .border(QsSize.stroke, if (filters.isEmpty) c.lineStrong else c.tintStrong, CircleShape)
                    .pressable(label = "Filters") { showFilters = true }
                    .semantics { contentDescription = "Filters"; stateDescription = if (filters.isEmpty) "None" else "${filters.count} on" },
                contentAlignment = Alignment.Center,
            ) { QsIcon(R.drawable.ic_qs_filter, tint = c.ink, size = QsSize.iconL) }
        }

        // Browse: pick a genre. Results: the filters that are on, each removable.
        Row(
            Modifier.fullBleed(QsSpace.s20).horizontalScroll(rememberScrollState()).padding(horizontal = QsSpace.s20),
            horizontalArrangement = Arrangement.spacedBy(QsSpace.s8),
        ) {
            if (browsing || filters.isEmpty) {
                QsChip("All", filters.genres.isEmpty()) { filters = filters.copy(genres = emptySet()) }
                ExploreGenre.entries.forEach { g -> QsChip(g.title, g in filters.genres) { filters = filters.copy(genres = setOf(g)) } }
            } else {
                activeFilterChips(filters).forEach { (title, removed) -> RemovableChip(title) { filters = removed } }
            }
        }

        if (browsing) {
            when (browseState) {
                LoadState.Offline -> {
                    EmptyState(R.drawable.ic_qs_cloudoff, "Explore needs a connection", "Your own books are all here. Try again when you’re back online.")
                    Retry { browseTry++ }
                }
                LoadState.Failed -> {
                    EmptyState(R.drawable.ic_qs_alert, "The catalogue isn’t answering", "Open Library is busy right now. Nothing is lost. Try again in a moment.")
                    Retry { browseTry++ }
                }
                else -> {
                    if (browseState == LoadState.Slow) InfoBanner("This is taking longer than usual. Open Library can be slow at busy times.")
                    // Each book once on the page: a book already on an earlier shelf is left out of later ones.
                    val seen = mutableSetOf<String>()
                    val shown = shelves.map { sh -> sh.copy(books = sh.books.filter { seen.add(shelfKey(it.title, it.author)) }.take(12)) }
                    // Authors from the trending and popular shelves, first the ones not already on the reader's shelf.
                    val mine = shelf.map { it.author.lowercase() }.toSet()
                    val authors = shown.filter { it.id == "trending" || it.id == "popular" }.flatMap { it.books }.mapNotNull { it.firstAuthor }
                        .filter { it.name.lowercase() !in mine }.distinctBy { it.name.lowercase() }.distinctBy { it.key }.take(8)
                    shown.forEach { sh ->
                        val visible = (sh.state == LoadState.Loading || (sh.state == LoadState.Loaded && sh.books.isNotEmpty()))
                        if (visible) {
                            SectionHeader(sh.title, sh.seeAll?.let { sa -> {
                                filters = filters.copy(genres = setOf(sa.genre), published = if (sa.recent) ExplorePublished.Since2000 else filters.published)
                            } })
                            if (sh.state == LoadState.Loaded) Row(
                                Modifier.fullBleed(QsSpace.s20).horizontalScroll(rememberScrollState()).padding(horizontal = QsSpace.s20).gentleAppear(),
                                horizontalArrangement = Arrangement.spacedBy(QsSpace.s16),
                            ) { sh.books.forEach { b -> CoverTile(b, TILE, onLongClick = { menuBook = b }) { open(b) } } }
                            else Row(
                                // Same frame as the loaded row, so the page doesn't move sideways while it loads.
                                Modifier.fullBleed(QsSpace.s20).horizontalScroll(rememberScrollState(), enabled = false).padding(horizontal = QsSpace.s20)
                                    .clearAndSetSemantics { contentDescription = "Loading books" },
                                horizontalArrangement = Arrangement.spacedBy(QsSpace.s16),
                            ) { repeat(4) { CoverSkeleton(TILE) } }
                        }
                        // Authors sit after the first shelves, like in Figma.
                        if (sh.id == "popular" && authors.isNotEmpty()) {
                            SectionHeader("Authors to discover", null)
                            Row(
                                Modifier.fullBleed(QsSpace.s20).horizontalScroll(rememberScrollState()).padding(horizontal = QsSpace.s20),
                                horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
                            ) { authors.forEachIndexed { i, a -> AuthorBubble(a.name, i) { nav.openExploreAuthor(a) } } }
                        }
                    }
                }
            }
        } else {
            when (resultsState) {
                LoadState.Offline -> {
                    EmptyState(R.drawable.ic_qs_cloudoff, "Explore needs a connection", "Your own books are all here. Try again when you’re back online.")
                    Retry { resultsTry++ }
                }
                LoadState.Failed -> {
                    EmptyState(R.drawable.ic_qs_alert, "The catalogue isn’t answering", "Nothing is lost. Try again in a moment.")
                    Retry { resultsTry++ }
                }
                LoadState.Loaded -> if (results.isEmpty()) {
                    NoResults(text, filters) { filters = ExploreFilters() }
                } else {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(if (total == 1) "1 book" else "${NumberFormat.getInstance().format(total)} books",
                            style = QsType.subheadline.medium(), color = c.ink, modifier = Modifier.weight(1f))
                        SortMenu(if (sort == ExploreSort.BestMatch && text.isEmpty()) ExploreSort.MostRead else sort,
                            ExploreSort.entries.filter { it != ExploreSort.BestMatch || text.isNotEmpty() }) { sort = it }
                    }
                    Column {
                        results.forEachIndexed { i, b ->
                            ResultRow(b, shelfByKey[shelfKey(b.title, b.author)]?.let(::shelfLabel), onLongClick = { menuBook = b }) { open(b) }
                            if (i == results.lastIndex) LaunchedEffect(results.size) { loadMore() }
                        }
                        if (loadingMore) Box(Modifier.fillMaxWidth().padding(QsSpace.s16), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator(color = c.accent, strokeWidth = 2.dp, modifier = Modifier.size(QsSize.iconL))
                        }
                    }
                }
                else -> Column(
                    Modifier.clearAndSetSemantics { contentDescription = "Searching" },
                    verticalArrangement = Arrangement.spacedBy(QsSpace.s12),
                ) {
                    if (resultsState == LoadState.Slow) InfoBanner("This is taking longer than usual. Open Library can be slow at busy times.")
                    repeat(5) { RowSkeleton() }
                }
            }
        }
    }

    menuBook?.let { b -> ExploreAddMenu(b, onOpen = { open(b) }, onDismiss = { menuBook = null }) }
    if (showFilters) ExploreFiltersSheet(filters, text, onApply = { filters = it; showFilters = false }, onDismiss = { showFilters = false })
}

private val TILE = QsSize.coverM + QsSpace.s24

internal fun shelfLabel(b: Book) = if (b.status == ReadingStatus.Read) "Read" else b.status.bookLabel

private fun activeFilterChips(f: ExploreFilters): List<Pair<String, ExploreFilters>> = buildList {
    f.genres.sortedBy { it.name }.forEach { g -> add(g.title to f.copy(genres = f.genres - g)) }
    when (f.length) {
        ExploreLength.Any -> Unit
        ExploreLength.Under300 -> add("Under 300 pages" to f.copy(length = ExploreLength.Any))
        ExploreLength.Over300 -> add("300+ pages" to f.copy(length = ExploreLength.Any))
    }
    if (f.published != ExplorePublished.Any) add(f.published.title to f.copy(published = ExplorePublished.Any))
    f.author?.let { add(it to f.copy(author = null)) }
    if (f.language != ExploreLanguage.device) add(f.language.title to f.copy(language = ExploreLanguage.device))
}

@Composable
private fun SectionHeader(title: String, onSeeAll: (() -> Unit)?) {
    val c = QsTheme.colors
    Row(Modifier.padding(top = QsSpace.s16), verticalAlignment = Alignment.CenterVertically) {
        Text(title, style = QsTheme.headline(20), color = c.ink, modifier = Modifier.weight(1f).semantics { heading() })
        if (onSeeAll != null) Box(
            Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "See all: $title", onClick = onSeeAll).padding(horizontal = QsSpace.s4),
            contentAlignment = Alignment.Center,
        ) { Text("See all", style = QsType.subheadline.medium(), color = c.accentInk) }
        else Box(Modifier.heightIn(min = QsSize.touchAndroid))
    }
}

@Composable
internal fun Retry(onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        QsButton("Try again", onClick, Modifier.widthIn(max = 200.dp), kind = QsButtonKind.Outline, size = QsButtonSize.Small)
    }
}

@Composable
private fun NoResults(text: String, filters: ExploreFilters, onClear: () -> Unit) {
    val n = filters.count
    Column(Modifier.fillMaxWidth().gentleAppear(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s16)) {
        EmptyState(
            R.drawable.ic_qs_search,
            when {
                n > 2 -> "No books match all $n filters"
                n == 2 -> "No books match both filters"
                text.isEmpty() -> "No books match this filter"
                else -> "No books found for “$text”"
            },
            if (n > 0) "Try fewer filters, or search in all genres." else "Check the spelling, or try the author’s name.",
        )
        if (n > 0) QsButton("Clear filters", onClear, Modifier.widthIn(max = 200.dp), kind = QsButtonKind.Outline, size = QsButtonSize.Small)
    }
}

@Composable
private fun SortMenu(current: ExploreSort, options: List<ExploreSort>, onSelect: (ExploreSort) -> Unit) {
    val c = QsTheme.colors
    var open by remember { mutableStateOf(false) }
    Box {
        Row(
            Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "Sort: ${current.title}") { open = true }.padding(horizontal = QsSpace.s4),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s4),
        ) {
            Text(current.title, style = QsType.subheadline, color = c.ink)
            QsIcon(R.drawable.ic_qs_sort, tint = c.ink, size = QsSize.iconM)
        }
        DropdownMenu(open, { open = false }, containerColor = c.surface) {
            options.forEach { s ->
                DropdownMenuItem(
                    { Text(s.title, style = QsType.body, color = c.ink) },
                    { open = false; onSelect(s) },
                    trailingIcon = if (s == current) ({ QsIcon(R.drawable.ic_qs_check, tint = c.accentInk, size = QsSize.iconM) }) else null,
                )
            }
        }
    }
}

/** Cover from the catalogue, or a generated cover (title and author on soft2, Figma › Book cover). */
@Composable
internal fun ExploreCover(book: ExploreBook, width: Dp, large: Boolean = false) {
    val c = QsTheme.colors
    val image = app.quietreading.designsystem.components.rememberRemoteImage(if (large) book.largeCoverUrl else book.coverUrl)
    if (image != null) {
        app.quietreading.designsystem.components.CoverFrame(image, book.title, width = width)
    } else {
        val shape = RoundedCornerShape(QsTheme.shapes.cover)
        Column(
            Modifier.size(width, width * 1.5f).background(c.soft2, shape).padding(horizontal = width * 0.08f).clearAndSetSemantics {},
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(width * 0.04f, Alignment.CenterVertically),
        ) {
            Box(Modifier.size(width * 0.3f, maxOf(1.dp, width * 0.016f)).background(c.accent))
            Text(book.title, style = QsTheme.headline((width.value * 0.14f).toInt().coerceAtLeast(9)), color = c.ink,
                textAlign = TextAlign.Center, maxLines = 3, overflow = TextOverflow.Ellipsis)
            if (width >= QsSize.coverM) Text(book.author, style = QsType.caption2, color = c.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun CoverTile(book: ExploreBook, width: Dp, onLongClick: (() -> Unit)? = null, onClick: () -> Unit) {
    val c = QsTheme.colors
    Column(
        Modifier.width(width).pressable(label = "${book.title} by ${book.author}", onLongClick = onLongClick, longClickLabel = "Add to shelf", onClick = onClick)
            .clearAndSetSemantics { contentDescription = "${book.title} by ${book.author}" },
        verticalArrangement = Arrangement.spacedBy(QsSpace.s6),
    ) {
        ExploreCover(book, width)
        Text(book.title, style = QsType.footnote.medium(), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(book.author, style = QsType.caption, color = c.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
internal fun ResultRow(book: ExploreBook, shelfLabel: String?, onLongClick: (() -> Unit)? = null, onClick: () -> Unit) {
    val c = QsTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid)
            .pressable(label = book.title, onLongClick = onLongClick, longClickLabel = "Add to shelf", onClick = onClick)
            .semantics(mergeDescendants = true) {}.padding(vertical = QsSpace.s12),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s16),
    ) {
        ExploreCover(book, QsSize.coverS - QsSpace.s8)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(QsSpace.s2)) {
            Text(book.title, style = QsTheme.headline(17), color = c.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(book.detailLine, style = QsType.footnote, color = c.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (shelfLabel != null) Text(shelfLabel, style = QsType.caption.medium(), color = c.accentInk)
        }
        QsIcon(R.drawable.ic_qs_chevron, tint = c.ink2, size = QsSize.iconS + QsSpace.s2)
    }
}

@Composable
private fun AuthorBubble(name: String, index: Int, onClick: () -> Unit) {
    val c = QsTheme.colors
    val fills = listOf(c.soft, c.soft2, c.infoSoft, c.warningSoft, c.successSoft)
    val words = name.split(" ").filter { it.firstOrNull()?.isLetter() == true }
    val initials = when {
        words.isEmpty() -> ""
        words.size == 1 -> words[0].take(1)
        else -> words.first().take(1) + words.last().take(1)
    }
    Column(
        Modifier.width(QsSpace.s64 + QsSpace.s12).pressable(label = name, onClick = onClick).clearAndSetSemantics { contentDescription = "$name. Shows their books" },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(QsSpace.s6),
    ) {
        Box(Modifier.size(QsSpace.s64).background(fills[index % fills.size], CircleShape), contentAlignment = Alignment.Center) {
            Text(initials, style = QsTheme.headline(20), color = c.ink)
        }
        Text(name, style = QsType.caption, color = c.ink, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
}

/** An active filter: tap it to remove it. */
@Composable
private fun RemovableChip(title: String, onRemove: () -> Unit) {
    val c = QsTheme.colors
    Box(
        Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "Remove $title", onClick = onRemove)
            .semantics { contentDescription = "$title. Removes this filter" },
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier.heightIn(min = QsSize.buttonSmall - QsSpace.s8).background(c.soft2, CircleShape).border(1.5.dp, c.accent, CircleShape)
                .padding(horizontal = QsSpace.s12, vertical = QsSpace.s6),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s6),
        ) {
            QsIcon(R.drawable.ic_qs_check, tint = c.accentInk, size = QsSize.iconS)
            Text(title, style = QsType.subheadline.medium(), color = c.ink)
            QsIcon(R.drawable.ic_qs_close, tint = c.ink, size = QsSize.iconS - QsSpace.s4)
        }
    }
}

@Composable
private fun CoverSkeleton(width: Dp) {
    val c = QsTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s6)) {
        Box(Modifier.size(width, width * 1.5f).background(c.disabledBg, RoundedCornerShape(QsTheme.shapes.cover)))
        Box(Modifier.size(width * 0.8f, QsSpace.s12).background(c.disabledBg, CircleShape))
        Box(Modifier.size(width * 0.6f, QsSpace.s8).background(c.disabledBg, CircleShape))
    }
}

@Composable
internal fun RowSkeleton() {
    val c = QsTheme.colors
    val w = QsSize.coverS - QsSpace.s8
    Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s16), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(w, w * 1.5f).background(c.disabledBg, RoundedCornerShape(QsTheme.shapes.cover)))
        Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
            Box(Modifier.size(160.dp, QsSpace.s12).background(c.disabledBg, CircleShape))
            Box(Modifier.size(220.dp, QsSpace.s8).background(c.disabledBg, CircleShape))
        }
    }
}

