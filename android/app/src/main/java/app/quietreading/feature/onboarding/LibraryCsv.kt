package app.quietreading.feature.onboarding

import app.quietreading.data.BookFormat
import app.quietreading.data.BookSource
import app.quietreading.data.ReadingStatus
import java.text.SimpleDateFormat
import java.util.Locale
import kotlin.math.roundToInt

/** A book read from an export file, before it is saved. */
data class ImportedBook(
    val title: String,
    val author: String,
    val isbn: String?,
    val pageCount: Int?,
    val status: ReadingStatus,
    val dateFinished: Long?,
    val rating: Int?,
    val source: BookSource,
    val format: BookFormat = BookFormat.Paper,
    /** Kindle highlights: they become quotes (text + page when Kindle knows it). */
    val highlights: List<Pair<String, Int?>> = emptyList(),
    /** The reader's own shelves in the source app (Goodreads "Bookshelves", StoryGraph "Tags"), as written there.
     *  Only made in Quiet Reading if the reader says yes (ImportSession › shelf offer). */
    val shelves: List<String> = emptyList(),
    /** Earlier finishes from the export ("Read Count" 3 → 2 earlier reads), epoch ms, 0 = date unknown. */
    val previousReads: List<Long> = emptyList(),
)

class LibraryCsvException(val reason: Reason) : Exception(reason.name) {
    enum class Reason { Unreadable, NotRecognised, Empty }
}

/**
 * Reads Goodreads ("My Books › Import and export") and StoryGraph ("Manage account › Export") CSV files.
 * The format is detected from the header, so either file works whichever row the reader tapped.
 */
object LibraryCsv {
    fun parse(bytes: ByteArray): List<ImportedBook> {
        var text = runCatching { bytes.toString(Charsets.UTF_8) }.getOrNull()
            ?: throw LibraryCsvException(LibraryCsvException.Reason.Unreadable)
        if (text.startsWith("\uFEFF")) text = text.substring(1)
        // Kindle "My Clippings.txt": entries separated by "==========".
        if ("==========" in text) return KindleClippings.parse(text)
        val rows = Csv.rows(text)
        val header = rows.firstOrNull() ?: throw LibraryCsvException(LibraryCsvException.Reason.Empty)
        val columns = mutableMapOf<String, Int>()
        header.forEachIndexed { i, name -> columns.putIfAbsent(name.trim(), i) }

        val books = when {
            "Exclusive Shelf" in columns && "Title" in columns -> rows.drop(1).mapNotNull { goodreads(it, columns) }
            "Read Status" in columns && "Title" in columns -> rows.drop(1).mapNotNull { storyGraph(it, columns) }
            else -> throw LibraryCsvException(LibraryCsvException.Reason.NotRecognised)
        }
        if (books.isEmpty()) throw LibraryCsvException(LibraryCsvException.Reason.Empty)
        return books
    }

    private fun goodreads(row: List<String>, c: Map<String, Int>): ImportedBook? {
        fun v(key: String) = value(row, c[key])
        val title = v("Title").ifEmpty { return null }
        return ImportedBook(
            title = title,
            author = v("Author"),
            isbn = cleanIsbn(v("ISBN13")) ?: cleanIsbn(v("ISBN")),
            pageCount = v("Number of Pages").toIntOrNull()?.takeIf { it > 0 },
            status = status(v("Exclusive Shelf")),
            dateFinished = date(v("Date Read")),
            rating = v("My Rating").toIntOrNull()?.takeIf { it > 0 },
            source = BookSource.Goodreads,
            shelves = ownShelves(v("Bookshelves"), besides = v("Exclusive Shelf")),
            previousReads = earlierReads(v("Read Count").toIntOrNull() ?: 0, emptyList(), date(v("Date Read"))),
        )
    }

    private fun storyGraph(row: List<String>, c: Map<String, Int>): ImportedBook? {
        fun v(key: String) = value(row, c[key])
        val title = v("Title").ifEmpty { return null }
        return ImportedBook(
            title = title,
            author = v("Authors"),
            isbn = cleanIsbn(v("ISBN/UID")),
            pageCount = null,
            status = status(v("Read Status")),
            dateFinished = date(v("Last Date Read")),
            rating = v("Star Rating").toDoubleOrNull()?.roundToInt()?.takeIf { it > 0 },
            source = BookSource.StoryGraph,
            shelves = ownShelves(v("Tags"), besides = v("Read Status")),
            previousReads = earlierReads(v("Read Count").toIntOrNull() ?: 0,
                v("Dates Read").split(",").mapNotNull { date(it.split("-").last().trim()) }, date(v("Last Date Read"))),
        )
    }

    private fun value(row: List<String>, index: Int?) = if (index != null && index < row.size) row[index].trim() else ""

    private fun status(raw: String) = when (raw.lowercase()) {
        "currently-reading" -> ReadingStatus.Reading
        "read" -> ReadingStatus.Read
        // Goodreads readers often make their own "gave up" shelf; StoryGraph has "paused".
        "did-not-finish", "dnf", "abandoned", "gave-up", "stopped", "stopped-reading" -> ReadingStatus.Stopped
        "paused", "on-hold" -> ReadingStatus.Reading
        else -> ReadingStatus.ToRead
    }

    /** A read count of 3 means 2 earlier finishes. Known dates (StoryGraph) are used, oldest first; the rest are unknown. */
    fun earlierReads(count: Int, dates: List<Long>, last: Long?): List<Long> {
        if (count <= 1) return emptyList()
        val known = dates.sorted().filter { it != last }.takeLast(count - 1)
        return List(maxOf(0, count - 1 - known.size)) { 0L } + known
    }

    /** "to-read, favourites, book-club" → ["favourites", "book-club"]: the status shelves are left out
     *  (they decide Reading / Want to read / Finished / Stopped instead). */
    fun ownShelves(raw: String, besides: String): List<String> {
        val statusNames = setOf("read", "to-read", "currently-reading", "did-not-finish", "dnf", "abandoned",
            "gave-up", "stopped", "stopped-reading", "paused", "on-hold", besides.lowercase())
        return raw.split(",").map { it.trim() }.filter { it.isNotEmpty() && it.lowercase() !in statusNames }
            .distinctBy { it.lowercase() }
    }

    /** Goodreads writes ISBNs as ="9780…". Keep digits (and a final X) only. */
    private fun cleanIsbn(raw: String): String? {
        val digits = raw.uppercase().filter { it.isDigit() || it == 'X' }
        return digits.takeIf { it.length == 10 || it.length == 13 }
    }

    private fun date(raw: String): Long? {
        if (raw.isEmpty()) return null
        for (format in listOf("yyyy/MM/dd", "yyyy-MM-dd", "yyyy/MM", "yyyy")) {
            val f = SimpleDateFormat(format, Locale.US).apply { isLenient = false }
            runCatching { f.parse(raw) }.getOrNull()?.let { return it.time }
        }
        return null
    }
}

/** Minimal RFC 4180 CSV reader (quoted fields, escaped quotes, CRLF or LF). */
object Csv {
    fun rows(text: String): List<List<String>> {
        val rows = mutableListOf<List<String>>()
        var row = mutableListOf<String>()
        val field = StringBuilder()
        var inQuotes = false
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (inQuotes) {
                if (ch == '"') {
                    if (i + 1 < text.length && text[i + 1] == '"') { field.append('"'); i++ } else inQuotes = false
                } else field.append(ch)
            } else when (ch) {
                '"' -> inQuotes = true
                ',' -> { row.add(field.toString()); field.clear() }
                '\r' -> {}
                '\n' -> {
                    row.add(field.toString()); field.clear()
                    if (!(row.size == 1 && row[0].isEmpty())) rows.add(row)
                    row = mutableListOf()
                }
                else -> field.append(ch)
            }
            i++
        }
        if (field.isNotEmpty() || row.isNotEmpty()) { row.add(field.toString()); rows.add(row) }
        return rows
    }
}

/** Kindle "My Clippings.txt" → one book per title (e-book, Reading), highlights become quotes. Same as iOS. */
object KindleClippings {
    fun parse(text: String): List<ImportedBook> {
        val books = linkedMapOf<String, ImportedBook>()
        for (entry in text.split("==========")) {
            val lines = entry.lines().map { it.trim() }.filter { it.isNotEmpty() }
            if (lines.size < 2) continue
            var head = lines[0].replace("\uFEFF", "")
            var author = ""
            val open = head.lastIndexOf(" (")
            if (head.endsWith(")") && open > 0) { author = head.substring(open + 2, head.length - 1); head = head.substring(0, open) }
            // "Lastname, Firstname" → "Firstname Lastname"
            val parts = author.split(", ")
            if (parts.size == 2 && (!parts[1].contains(" ") || parts[1].length < 20)) author = parts[1] + " " + parts[0]
            val meta = lines[1].lowercase()
            val isHighlight = "highlight" in meta || "zakreślenie" in meta || "markierung" in meta
            val page = Regex("""page (\d+)""").find(meta)?.groupValues?.get(1)?.toIntOrNull()
            val key = head.lowercase()
            val book = books.getOrPut(key) {
                ImportedBook(head, author, null, null, ReadingStatus.Reading, null, null, BookSource.Kindle, BookFormat.Ebook)
            }
            if (isHighlight && lines.size >= 3) {
                val body = lines.drop(2).joinToString(" ")
                if (body.isNotEmpty() && book.highlights.none { it.first == body }) books[key] = book.copy(highlights = book.highlights + (body to page))
            }
        }
        val out = books.values.filter { it.title.isNotEmpty() }
        if (out.isEmpty()) throw LibraryCsvException(LibraryCsvException.Reason.Empty)
        return out
    }
}
