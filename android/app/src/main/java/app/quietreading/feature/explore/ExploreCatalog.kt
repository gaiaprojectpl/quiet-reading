package app.quietreading.feature.explore

import app.quietreading.data.objects
import app.quietreading.data.strings
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.net.UnknownHostException
import java.util.concurrent.ConcurrentHashMap

/**
 * Flow 12 · Explore: finds books the reader doesn't know yet (same as iOS `ExploreCatalog`).
 * The catalogue is Open Library (free, no key): search, genre (subjects), length, published year,
 * author and language, sorted by how many readers want to read each book.
 * Google Books fills in a description when Open Library has none.
 */
data class ExploreBook(
    /** Open Library work key, e.g. "/works/OL66554W". */
    val id: String,
    val title: String,
    val author: String,
    val year: Int? = null,
    val pages: Int? = null,
    val coverId: Int? = null,
    val isbn: String? = null,
    val rating: Double? = null,
    val ratingsCount: Int? = null,
    val subjects: List<String> = emptyList(),
    /** Open Library author keys ("OL23919A"), same order as the names. */
    val authorKeys: List<String> = emptyList(),
) {
    /** The first author, as a page to open. */
    val firstAuthor: ExploreAuthor?
        get() = authorKeys.firstOrNull()?.takeIf { author.isNotEmpty() }?.let { ExploreAuthor(it, author.substringBefore(", ")) }

    val coverUrl: String? get() = coverId?.let { "https://covers.openlibrary.org/b/id/$it-M.jpg" }
    val largeCoverUrl: String? get() = coverId?.let { "https://covers.openlibrary.org/b/id/$it-L.jpg" }

    /** "Jane Austen · 1817 · 272 pages" */
    val detailLine: String
        get() = listOfNotNull(author.ifEmpty { null }, year?.toString(), pages?.let { "$it pages" }).joinToString(" · ")

    /** Up to two of our genres that this book belongs to. */
    val genres: List<ExploreGenre>
        get() {
            val lower = subjects.map { it.lowercase() }
            return ExploreGenre.entries.filter { g -> lower.any { s -> g.matchWords.any { s.contains(it) } } }.take(2)
        }
}

/** An author to open from Explore (Open Library author key + name). */
data class ExploreAuthor(val key: String, val name: String)

/** What Open Library knows about an author: years, a short bio and a photo. */
data class ExploreAuthorInfo(val bio: String?, val born: String?, val died: String?, val photoId: Int?) {
    val photoUrl: String? get() = photoId?.let { "https://covers.openlibrary.org/a/id/$it-M.jpg" }
    /** "1775–1817", "Born 1948" */
    val years: String?
        get() {
            val b = born?.split(" ")?.lastOrNull()
            val d = died?.split(" ")?.lastOrNull()
            return when { b != null && d != null -> "$b–$d"; b != null -> "Born $b"; else -> null }
        }
}

enum class ExploreGenre(val title: String, val query: String, val matchWords: List<String>) {
    Classics("Classics", "subject:classics", listOf("classic")),
    Romance("Romance", "subject:romance", listOf("romance", "love stories")),
    Fantasy("Fantasy", "subject:fantasy", listOf("fantasy")),
    Mystery("Mystery", "subject:mystery", listOf("mystery", "detective")),
    Poetry("Poetry", "subject:poetry", listOf("poetry", "poems")),
    NonFiction("Non-fiction", "subject_key:nonfiction", listOf("nonfiction", "non-fiction", "biography")),
    ShortStories("Short stories", "subject_key:short_stories", listOf("short stories")),
    Historical("Historical", "subject_key:historical_fiction", listOf("historical fiction", "historical")),
}

enum class ExploreLength { Any, Under300, Over300 }
enum class ExplorePublished(val title: String) { Any("Any time"), Before1900("Before 1900"), From1900("1900–1999"), Since2000("2000 and later") }
enum class ExploreLanguage { English, Any }

data class ExploreFilters(
    val genres: Set<ExploreGenre> = emptySet(),
    val length: ExploreLength = ExploreLength.Any,
    val published: ExplorePublished = ExplorePublished.Any,
    val author: String? = null,
    val language: ExploreLanguage = ExploreLanguage.English,
) {
    /** How many filters the reader chose (English is the default, not a filter). */
    val count: Int
        get() = genres.size + (if (length == ExploreLength.Any) 0 else 1) + (if (published == ExplorePublished.Any) 0 else 1) +
            (if (author == null) 0 else 1) + (if (language == ExploreLanguage.English) 0 else 1)
    val isEmpty: Boolean get() = count == 0

    internal val clauses: List<String>
        get() = buildList {
            addAll(genres.sortedBy { it.name }.map { it.query })
            when (length) {
                ExploreLength.Any -> Unit
                ExploreLength.Under300 -> add("number_of_pages_median:[1 TO 299]")
                ExploreLength.Over300 -> add("number_of_pages_median:[300 TO *]")
            }
            when (published) {
                ExplorePublished.Any -> Unit
                ExplorePublished.Before1900 -> add("first_publish_year:[* TO 1899]")
                ExplorePublished.From1900 -> add("first_publish_year:[1900 TO 1999]")
                ExplorePublished.Since2000 -> add("first_publish_year:[2000 TO *]")
            }
            author?.let { add("author:\"${it.replace("\"", "")}\"") }
            if (language == ExploreLanguage.English) add("language:eng")
        }
}

enum class ExploreSort(val title: String, val param: String) {
    BestMatch("Best match", ""), MostRead("Most read", "readinglog"), TopRated("Top rated", "rating"),
    Newest("Newest", "new"), Oldest("Oldest", "old"),
}

class ExploreOffline : Exception()
class ExploreFailed : Exception()

object ExploreCatalog {
    data class Page(val books: List<ExploreBook>, val total: Int)

    private const val FIELDS = "key,title,author_name,author_key,first_publish_year,number_of_pages_median,cover_i,isbn,ratings_average,ratings_count,subject"

    /** One page of results (20). [text] can be a title, author or ISBN. */
    suspend fun search(text: String, filters: ExploreFilters, sort: ExploreSort, page: Int = 1, limit: Int = 20): Page {
        val t = text.trim()
        val clauses = filters.clauses.toMutableList()
        val digits = t.filter { it.isDigit() }
        if (t.isNotEmpty()) {
            if ((digits.length == 10 || digits.length == 13) && digits.length >= t.length - 4) clauses.add(0, "isbn:$digits")
            else clauses.add(0, "(${t.replace(":", " ")})")
        }
        if (clauses.isEmpty()) clauses.add("subject:fiction")
        // Best match = Open Library's relevance (no sort); without typed text it means Most read.
        val sortParam = if (sort == ExploreSort.BestMatch && t.isEmpty()) ExploreSort.MostRead.param else sort.param
        val url = buildString {
            append("https://openlibrary.org/search.json?")
            if (sortParam.isNotEmpty()) append("sort=$sortParam&")
            append("q=${enc(clauses.joinToString(" AND "))}&fields=${enc(FIELDS)}&limit=$limit&page=$page&lang=en")
        }
        val json = runCatching { JSONObject(get(url)) }.getOrElse {
            if (it is ExploreOffline || it is CancellationException) throw it
            android.util.Log.w("Explore", "Search failed", it); throw ExploreFailed()
        }
        val books = json.optJSONArray("docs")?.objects().orEmpty().mapNotNull(::book)
        return Page(books, json.optInt("numFound", books.size))
    }

    /** An author's books, most read first (only books where they are the first author). */
    suspend fun books(author: ExploreAuthor): Page {
        val url = "https://openlibrary.org/search.json?q=${enc("author_key:${author.key}")}&sort=readinglog&fields=${enc(FIELDS)}&limit=40&lang=en"
        val json = runCatching { JSONObject(get(url)) }.getOrElse { if (it is ExploreOffline || it is CancellationException) throw it else throw ExploreFailed() }
        val books = json.optJSONArray("docs")?.objects().orEmpty().mapNotNull(::book).filter { it.authorKeys.firstOrNull() == author.key }
        val seen = mutableSetOf<String>()
        return Page(books.filter { seen.add(shelfKey(it.title, it.author)) }, json.optInt("numFound", books.size))
    }

    /** Years, bio and photo from the author's Open Library page. */
    suspend fun authorInfo(author: ExploreAuthor): ExploreAuthorInfo? {
        val json = runCatching { JSONObject(get("https://openlibrary.org/authors/${author.key}.json")) }.getOrNull() ?: return null
        val raw = json.optJSONObject("bio")?.optString("value") ?: json.optString("bio").takeIf { it.isNotEmpty() }
        val photo = json.optJSONArray("photos")?.let { a -> (0 until a.length()).map { a.optInt(it) }.firstOrNull { it > 0 } }
        return ExploreAuthorInfo(raw?.let(::clean)?.ifEmpty { null }, json.optString("birth_date").ifEmpty { null },
            json.optString("death_date").ifEmpty { null }, photo)
    }

    /** "Book 2 of The Expanse": the series from Wikidata (by the Open Library work), null when it isn't in one. */
    suspend fun seriesLine(book: ExploreBook): String? {
        val olid = book.id.substringAfterLast("/")
        val s = app.quietreading.data.WorkIndex.series(listOf(olid))[olid] ?: return null
        return app.quietreading.data.WorkIndex.label(s.name, s.number)
    }

    /** Just the number of matches (the filter sheet's "Show 24 books"). */
    suspend fun count(text: String, filters: ExploreFilters): Int? =
        runCatching { search(text, filters, ExploreSort.MostRead, limit = 0).total }.getOrNull()

    /** A book's description: Open Library's work, otherwise Google Books. */
    suspend fun description(book: ExploreBook): String? {
        runCatching { JSONObject(get("https://openlibrary.org${book.id}.json")) }.getOrNull()?.let { json ->
            val raw = json.optJSONObject("description")?.optString("value") ?: json.optString("description").takeIf { it.isNotEmpty() }
            raw?.let(::clean)?.takeIf { it.isNotEmpty() }?.let { return it }
        }
        val q = book.isbn?.let { "isbn:$it" } ?: "intitle:${book.title} inauthor:${book.author}"
        val url = "https://www.googleapis.com/books/v1/volumes?q=${enc(q)}&maxResults=1&fields=${enc("items(volumeInfo/description)")}"
        return runCatching { JSONObject(get(url)) }.getOrNull()?.optJSONArray("items")?.objects()?.firstOrNull()
            ?.optJSONObject("volumeInfo")?.optString("description")?.takeIf { it.isNotEmpty() }?.let(::clean)
    }

    // Helpers

    private fun book(doc: JSONObject): ExploreBook? {
        val key = doc.optString("key").ifEmpty { return null }
        val title = doc.optString("title").ifEmpty { return null }
        val isbns = doc.optJSONArray("isbn")?.strings().orEmpty()
        return ExploreBook(
            id = key, title = title,
            author = doc.optJSONArray("author_name")?.strings().orEmpty().take(2).map(::latinName).joinToString(", "),
            year = doc.optInt("first_publish_year", 0).takeIf { it > 0 },
            pages = doc.optInt("number_of_pages_median", 0).takeIf { it > 0 },
            coverId = doc.optInt("cover_i", 0).takeIf { it > 0 },
            isbn = isbns.firstOrNull { it.startsWith("978") } ?: isbns.firstOrNull(),
            rating = doc.optDouble("ratings_average").takeIf { !it.isNaN() },
            ratingsCount = doc.optInt("ratings_count", 0).takeIf { it > 0 },
            subjects = doc.optJSONArray("subject")?.strings().orEmpty().take(40),
            authorKeys = doc.optJSONArray("author_key")?.strings().orEmpty().take(2),
        )
    }

    /** "孙武 (Sun Tzu)" → "Sun Tzu": the app is English, so prefer the Latin form when there is one. */
    private fun latinName(name: String): String {
        if (name.none { it.code > 0x2E7F }) return name
        val open = name.indexOf('('); val close = name.lastIndexOf(')')
        if (open < 0 || close <= open) return name
        val inner = name.substring(open + 1, close).trim()
        return if (inner.isNotEmpty() && inner.all { it.code < 0x2E80 }) inner else name
    }

    /** Strips Open Library's markdown links, source notes and extra blank lines. */
    private fun clean(s: String): String {
        var t = s.replace("\r", "")
        t = t.replace(Regex("""\[([^\]]+)\]\([^)]+\)"""), "$1")
        t = t.replace(Regex("<[^>]+>"), "")
        t.indexOf("\n----").takeIf { it >= 0 }?.let { t = t.substring(0, it) }
        t.indexOf("([source]").takeIf { it >= 0 }?.let { t = t.substring(0, it) }
        t = t.replace(Regex("\n{3,}"), "\n\n")
        return t.trim()
    }

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    private val cache = ConcurrentHashMap<String, String>()

    /** The last good answers stay on this phone, so Explore still shows books when Open Library is slow (it can take 30 s). */
    var diskDir: java.io.File? = null
    private fun diskFile(url: String) = diskDir?.let { java.io.File(it, Integer.toHexString(url.hashCode()) + ".json") }

    /** Open Library can be very slow when busy: wait up to 30 s, try once more, then fall back to the last good answer. */
    private suspend fun get(url: String): String {
        cache[url]?.let { return it }
        return try {
            try { fetch(url) } catch (e: ExploreFailed) { fetch(url) }
        } catch (e: ExploreOffline) {
            saved(url) ?: throw e
        } catch (e: ExploreFailed) {
            saved(url) ?: throw e
        }.also { text -> withContext(Dispatchers.IO) { runCatching { diskFile(url)?.apply { parentFile?.mkdirs() }?.writeText(text) } } }
    }

    private suspend fun saved(url: String): String? = withContext(Dispatchers.IO) { runCatching { diskFile(url)?.takeIf { it.exists() }?.readText() }.getOrNull() }

    private suspend fun fetch(url: String): String {
        return withContext(Dispatchers.IO) {
            try {
                val c = URL(url).openConnection() as HttpURLConnection
                c.connectTimeout = 15_000; c.readTimeout = 30_000
                c.setRequestProperty("User-Agent", "QuietReading/0.1 (Android)")
                try {
                    if (c.responseCode != 200) throw ExploreFailed()
                    c.inputStream.use { it.readBytes() }.toString(Charsets.UTF_8).also { cache[url] = it }
                } finally { c.disconnect() }
            } catch (e: UnknownHostException) {
                throw ExploreOffline()
            } catch (e: java.net.ConnectException) {
                throw ExploreOffline()
            } catch (e: CancellationException) {
                throw e
            } catch (e: ExploreFailed) {
                throw e
            } catch (e: Exception) {
                android.util.Log.w("Explore", "Request failed: $url", e)
                throw ExploreFailed()
            }
        }
    }
}
