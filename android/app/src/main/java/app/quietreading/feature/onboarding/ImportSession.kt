package app.quietreading.feature.onboarding

import android.content.Context
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.quietreading.data.AppEnvironment
import app.quietreading.data.Book
import app.quietreading.data.BookEntity
import app.quietreading.data.BookSearch
import app.quietreading.data.BookSource
import app.quietreading.data.Keys
import app.quietreading.data.ReadingStatus
import app.quietreading.designsystem.components.Notifier
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/**
 * Runs one import: reads the file, saves the books, then looks up covers in the background.
 * App-wide (an object), so "Continue in the background" keeps it running; when it ends,
 * "Your library is ready" shows on whatever screen is open.
 */
object ImportSession {
    enum class Phase { Idle, Matching, Finished, Failed }

    var phase by mutableStateOf(Phase.Idle); private set
    var total by mutableIntStateOf(0); private set
    var done by mutableIntStateOf(0); private set
    var missingCovers by mutableIntStateOf(0); private set
    /** The last few covers found (file names), shown as thumbnails while matching. */
    var recentCovers by mutableStateOf<List<String>>(emptyList()); private set
    /** "Goodreads" / "StoryGraph", for "214 books from Goodreads". */
    var sourceName by mutableStateOf(""); private set
    private var startedMatching by mutableLongStateOf(0L)

    /** Own shelves found in the file that Quiet Reading doesn't have yet ("Bring your own shelves too?"). */
    data class ShelfOffer(val name: String, val count: Int)
    var shelfOffers by mutableStateOf<List<ShelfOffer>>(emptyList()); private set
    /** True while the shelf question is showing (Import and onboarding show it as a sheet). */
    var asksAboutShelves by mutableStateOf(false); private set
    /** Which books (ids) go on each offered shelf, by the offer's name. */
    private var pendingShelves: Map<String, Set<Long>> = emptyMap()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var job: Job? = null

    val fraction: Float get() = if (total == 0) 0f else done.toFloat() / total

    /** Rough time left, from the pace so far ("about a minute left"). */
    val timeLeftText: String?
        get() {
            if (phase != Phase.Matching || done <= 3) return null
            val perBook = (System.currentTimeMillis() - startedMatching) / 1000.0 / done
            val seconds = perBook * (total - done)
            return when {
                seconds < 45 -> "less than a minute left"
                seconds < 90 -> "about a minute left"
                else -> "about ${(seconds / 60).roundToInt()} minutes left"
            }
        }

    fun start(context: Context, uri: Uri, env: AppEnvironment, notifier: Notifier) {
        startWith(env, notifier) {
            withContext(Dispatchers.IO) {
                runCatching {
                    val bytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return@runCatching null
                    LibraryCsv.parse(bytes)
                }.getOrNull()
            }
        }
    }

    /** Books already read elsewhere (Goodreads profile link). */
    fun start(imported: List<ImportedBook>, env: AppEnvironment, notifier: Notifier) = startWith(env, notifier) { imported }

    private fun startWith(env: AppEnvironment, notifier: Notifier, read: suspend () -> List<ImportedBook>?) {
        job?.cancel()
        total = 0; done = 0; missingCovers = 0; recentCovers = emptyList()
        phase = Phase.Matching
        job = scope.launch {
            val imported = read()
            if (imported.isNullOrEmpty()) { phase = Phase.Failed; return@launch }

            val dao = env.library.dao
            val known = dao.allBooks().map { Book.matchKey(it.title, it.author, it.isbn) }.toMutableSet()
            val freshImported = imported.filter { known.add(Book.matchKey(it.title, it.author, it.isbn)) }
            val fresh = freshImported.map {
                BookEntity(
                    title = it.title, author = it.author, isbn = it.isbn, pageCount = it.pageCount,
                    currentPage = if (it.status == ReadingStatus.Read) (it.pageCount ?: 0) else 0,
                    status = it.status.raw, source = it.source.raw, rating = it.rating, dateFinished = it.dateFinished,
                    format = if (it.format == app.quietreading.data.BookFormat.Paper) null else it.format.raw,
                    previousReads = it.previousReads.joinToString("|"),
                )
            }
            val ids = dao.insertAll(fresh)
            // Kindle highlights → quotes (typed, not from a photo), also for books already on the shelf;
            // fetching again brings in only new highlights (nothing is copied twice).
            if (imported.any { it.highlights.isNotEmpty() }) {
                val existing = dao.allBooks()
                val idOf = (existing.associate { Book.matchKey(it.title, it.author, it.isbn) to it.id } +
                    freshImported.zip(ids).associate { (b, id) -> Book.matchKey(b.title, b.author, b.isbn) to id })
                val quotes = dao.quotes().first()
                for (b in imported) {
                    val id = idOf[Book.matchKey(b.title, b.author, b.isbn)] ?: continue
                    val have = quotes.filter { it.bookId == id }.map { it.text }.toMutableSet()
                    b.highlights.forEach { (text, page) ->
                        if (have.add(text)) dao.insert(app.quietreading.data.QuoteEntity(bookId = id, text = text, page = page))
                    }
                }
            }
            offerShelves(env, imported)
            total = fresh.size
            sourceName = when (imported.first().source) { BookSource.StoryGraph -> "StoryGraph"; BookSource.Kindle -> "Kindle"; else -> "Goodreads" }
            startedMatching = System.currentTimeMillis()
            if (fresh.isNotEmpty()) matchCovers(env, fresh.zip(ids).map { (b, id) -> b.copy(id = id) })
            env.prefs.set(Keys.lastImport, System.currentTimeMillis())
            env.prefs.set(Keys.lastImportSource, sourceName)
            phase = Phase.Finished
            if (total > 0) notifier.show("Your library is ready", if (total == 1) "1 book" else "$total books")
        }
    }

    /** Own shelves from the file: ones the reader already has get the books straight away; new ones are asked about. */
    private suspend fun offerShelves(env: AppEnvironment, imported: List<ImportedBook>) {
        if (imported.none { it.shelves.isNotEmpty() }) return
        val dao = env.library.dao
        val all = dao.allBooks()
        val idOf = all.associate { Book.matchKey(it.title, it.author, it.isbn) to it.id }
        val ownBefore = app.quietreading.data.OwnShelves.all(env.prefs.get(Keys.ownShelves, ""), all.map { Book(it) })
        val shelfBooks = linkedMapOf<String, MutableSet<Long>>()
        for (b in imported) {
            val id = idOf[Book.matchKey(b.title, b.author, b.isbn)] ?: continue
            for (raw in b.shelves) {
                val shown = app.quietreading.data.OwnShelves.displayName(raw)
                val name = ownBefore.firstOrNull { app.quietreading.data.OwnShelves.same(it, shown) } ?: shown
                shelfBooks.getOrPut(name) { mutableSetOf() } += id
            }
        }
        for ((name, ids) in shelfBooks) if (name in ownBefore) ids.forEach { addToShelf(env, it, name) }
        val fresh = shelfBooks.filterKeys { it !in ownBefore }
        pendingShelves = fresh
        shelfOffers = fresh.map { (name, ids) -> ShelfOffer(name, ids.size) }
        asksAboutShelves = shelfOffers.isNotEmpty()
    }

    private suspend fun addToShelf(env: AppEnvironment, id: Long, name: String) {
        val book = env.library.dao.book(id) ?: return
        val now = Book(book).shelves
        if (name !in now) app.quietreading.data.OwnShelves.setShelves(env, book, now + name)
    }

    /** "Make these shelves": creates the chosen shelves and puts their books on them. */
    fun makeShelves(names: Set<String>, env: AppEnvironment) {
        val offers = shelfOffers.filter { it.name in names }
        val pending = pendingShelves
        skipShelves()
        scope.launch {
            for (offer in offers) {
                val name = app.quietreading.data.OwnShelves.add(env.prefs, offer.name) ?: continue
                pending[offer.name].orEmpty().forEach { addToShelf(env, it, name) }
            }
        }
    }

    /** "Not now": the books stay on their status shelves only. */
    fun skipShelves() {
        asksAboutShelves = false
        pendingShelves = emptyMap()
    }

    fun reset() { if (phase != Phase.Matching) phase = Phase.Idle }

    private suspend fun matchCovers(env: AppEnvironment, books: List<BookEntity>) {
        // Four at a time keeps Open Library happy and the import quick.
        for (chunk in books.chunked(4)) {
            val results = coroutineScopeAsync(chunk.map { b -> suspend { BookSearch.coverBytes(b.isbn)?.let { env.covers.save(it) } } })
            chunk.zip(results).forEach { (book, file) ->
                if (file != null) {
                    env.library.dao.book(book.id)?.let { env.library.dao.update(it.copy(coverFile = file)) }
                    recentCovers = (recentCovers + file).takeLast(4)
                } else missingCovers++
                done++
            }
        }
    }

    private suspend fun <T> coroutineScopeAsync(blocks: List<suspend () -> T>): List<T> =
        kotlinx.coroutines.coroutineScope { blocks.map { async(Dispatchers.IO) { it() } }.awaitAll() }
}
