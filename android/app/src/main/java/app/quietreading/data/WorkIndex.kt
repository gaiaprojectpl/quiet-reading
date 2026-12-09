package app.quietreading.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.DecimalFormat

/**
 * The same book across editions and translations (Open Library work key), and its series (Wikidata),
 * same as iOS `WorkIndex`.
 */
object WorkIndex {
    data class Series(val id: String, val name: String, val number: Double?)
    data class Member(val workKey: String?, val title: String, val number: Double)

    /** The Open Library work for a book: by ISBN (exact edition → its work), else best title + author match. */
    suspend fun workKey(isbn: String?, title: String, author: String): String? {
        if (!isbn.isNullOrEmpty()) firstWork("q=isbn:$isbn", null)?.let { return it }
        return firstWork("q=${enc("$title ${author.substringBefore(",")}")}", title)
    }

    private suspend fun firstWork(query: String, title: String?): String? {
        val json = get("https://openlibrary.org/search.json?$query&fields=key,title&limit=5") ?: return null
        val docs = runCatching { JSONObject(json).optJSONArray("docs") }.getOrNull() ?: return null
        val want = title?.let(::key)
        val doc = docs.objects().firstOrNull { d -> want == null || key(d.optString("title")).startsWith(want.take(12)) }
        return doc?.optString("key")?.removePrefix("/works/")?.ifEmpty { null }
    }

    /** Series for many works in one query: work key → series (only works that are in a series). */
    suspend fun series(workKeys: List<String>): Map<String, Series> {
        val keys = workKeys.toSet().filter { it.startsWith("OL") }.take(60)
        if (keys.isEmpty()) return emptyMap()
        val query = """
            SELECT ?olid ?series ?seriesLabel ?ord WHERE {
              VALUES ?olid { ${keys.joinToString(" ") { "\"$it\"" }} }
              ?book wdt:P648 ?olid; p:P179 ?st. ?st ps:P179 ?series.
              OPTIONAL { ?st pq:P1545 ?ord. }
              SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
            }
        """.trimIndent()
        val out = mutableMapOf<String, Series>()
        for (row in sparql(query)) {
            val olid = row["olid"] ?: continue
            val item = row["series"] ?: continue
            val name = row["seriesLabel"] ?: continue
            val number = row["ord"]?.toDoubleOrNull()
            // Keep the series with a number when a work is in several (e.g. a universe and a trilogy).
            if (out[olid]?.number == null || number != null) out[olid] = Series(item.substringAfterLast("/"), name, number)
        }
        return out
    }

    /** A book's series by its English title + author's surname, when Wikidata has no Open Library link for it. */
    suspend fun series(title: String, author: String): Series? {
        val clean = title.replace("\"", "").replace("\\", "")
        val surname = author.substringBefore(",").split(" ").lastOrNull()?.lowercase()?.replace("\"", "")
        if (clean.isEmpty() || surname.isNullOrEmpty()) return null
        val query = """
            SELECT ?series ?seriesLabel ?ord WHERE {
              ?book rdfs:label "$clean"@en; wdt:P50 ?a. ?a rdfs:label ?an.
              FILTER(LANG(?an) = "en" && CONTAINS(LCASE(?an), "$surname"))
              ?book p:P179 ?st. ?st ps:P179 ?series.
              OPTIONAL { ?st pq:P1545 ?ord. }
              SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
            } LIMIT 6
        """.trimIndent()
        var best: Series? = null
        for (row in sparql(query)) {
            val item = row["series"] ?: continue
            val name = row["seriesLabel"] ?: continue
            val s = Series(item.substringAfterLast("/"), name, row["ord"]?.toDoubleOrNull())
            if (best?.number == null || s.number != null) best = s
        }
        return best
    }

    /** Every numbered book in a series, in order (English titles). */
    suspend fun members(seriesId: String): List<Member> {
        val query = """
            SELECT ?bookLabel ?ord ?olid WHERE {
              ?book p:P179 ?st. ?st ps:P179 wd:$seriesId. ?st pq:P1545 ?ord.
              OPTIONAL { ?book wdt:P648 ?olid. }
              SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
            }
        """.trimIndent()
        val seen = mutableSetOf<Double>()
        return sparql(query).mapNotNull { row ->
            val title = row["bookLabel"] ?: return@mapNotNull null
            val n = row["ord"]?.toDoubleOrNull() ?: return@mapNotNull null
            if (title.startsWith("Q")) null else Member(row["olid"], title, n)
        }.sortedBy { it.number }.filter { seen.add(it.number) }
    }

    /** "Book 2 of The Murderbot Diaries" / "Part of Discworld". */
    fun label(name: String?, number: Double?): String? {
        name ?: return null
        return if (number == null) "Part of $name" else "Book ${DecimalFormat("0.#").format(number)} of $name"
    }

    fun key(s: String) = s.lowercase().filter { it.isLetterOrDigit() }
    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")

    private suspend fun sparql(query: String): List<Map<String, String>> {
        val json = get("https://query.wikidata.org/sparql?format=json&query=${enc(query)}", accept = "application/sparql-results+json") ?: return emptyList()
        val rows = runCatching { JSONObject(json).getJSONObject("results").getJSONArray("bindings") }.getOrNull() ?: return emptyList()
        return rows.objects().map { row -> row.keys().asSequence().associateWith { k -> row.optJSONObject(k)?.optString("value").orEmpty() } }
    }

    private suspend fun get(url: String, accept: String? = null): String? = withContext(Dispatchers.IO) {
        runCatching {
            val c = URL(url).openConnection() as HttpURLConnection
            c.connectTimeout = 15_000; c.readTimeout = 20_000
            c.setRequestProperty("User-Agent", "QuietReading/0.1 (Android reading app)")
            accept?.let { c.setRequestProperty("Accept", it) }
            try { if (c.responseCode == 200) c.inputStream.use { it.readBytes() }.toString(Charsets.UTF_8) else null } finally { c.disconnect() }
        }.getOrNull()
    }
}

/** Series members, cached on this phone (series rarely change; refreshed after 30 days). */
object SeriesCache {
    private data class Entry(val members: List<WorkIndex.Member>, val date: Long)
    private var memory: MutableMap<String, Entry>? = null
    private fun file(context: Context) = File(context.filesDir, "series-cache.json")

    fun members(context: Context, seriesId: String): List<WorkIndex.Member>? = load(context)[seriesId]?.members

    suspend fun ensure(context: Context, ids: Set<String>) {
        val map = load(context)
        val stale = System.currentTimeMillis() - 30L * 86_400_000
        for (id in ids) if ((map[id]?.date ?: 0) < stale) {
            val m = WorkIndex.members(id)
            if (m.isNotEmpty()) map[id] = Entry(m, System.currentTimeMillis())
        }
        save(context, map)
    }

    private fun load(context: Context): MutableMap<String, Entry> {
        memory?.let { return it }
        val map = mutableMapOf<String, Entry>()
        runCatching {
            val json = JSONObject(file(context).readText())
            for (id in json.keys()) {
                val e = json.getJSONObject(id)
                val members = e.getJSONArray("members").objects().map {
                    WorkIndex.Member(it.optString("workKey").ifEmpty { null }, it.getString("title"), it.getDouble("number"))
                }
                map[id] = Entry(members, e.getLong("date"))
            }
        }
        memory = map
        return map
    }

    private suspend fun save(context: Context, map: Map<String, Entry>) = withContext(Dispatchers.IO) {
        val json = JSONObject()
        map.forEach { (id, e) ->
            json.put(id, JSONObject().put("date", e.date).put("members", JSONArray(e.members.map {
                JSONObject().put("workKey", it.workKey ?: "").put("title", it.title).put("number", it.number)
            })))
        }
        runCatching { file(context).writeText(json.toString()) }
    }
}

/** The next book to read in a series, for the reader's library (same rules as iOS `SeriesGuide`). */
object SeriesGuide {
    /** True when a book is a later volume and an earlier whole-numbered one is still unread (never volume 3 before 2). */
    fun skipsAhead(context: Context, series: WorkIndex.Series, read: Set<Double>): Boolean {
        val n = series.number ?: return false
        if (n <= 1) return false
        val members = SeriesCache.members(context, series.id) ?: return false
        return members.any { it.number < n && it.number == Math.rint(it.number) && it.number !in read }
    }

    data class Next(val title: String, val author: String, val seriesName: String, val number: Double, val onShelf: Book?)

    fun next(context: Context, book: Book, library: List<Book>): Next? {
        val sid = book.entity.seriesId ?: return null
        val members = SeriesCache.members(context, sid) ?: return null
        val inSeries = library.filter { it.entity.seriesId == sid }
        val furthest = inSeries.filter { it.status != ReadingStatus.ToRead }.mapNotNull { it.seriesNumber }.maxOrNull() ?: return null
        val mine = inSeries.associateBy { WorkIndex.key(it.title) }
        val mineWorks = inSeries.filter { it.workKey != null }.associateBy { it.workKey!! }
        for (m in members) {
            if (m.number <= furthest || m.number != Math.rint(m.number)) continue
            val own = m.workKey?.let { mineWorks[it] } ?: mine[WorkIndex.key(m.title)]
            if (own != null && own.status != ReadingStatus.ToRead) continue   // read / reading / didn't finish: not "next"
            return Next(m.title, book.author, book.seriesName.orEmpty(), m.number, own)
        }
        return null
    }
}

/** Fills in work keys and series for books on the shelf (by ISBN or title + author), 25 at a time. */
object WorkBackfill {
    suspend fun run(context: Context, library: Library) {
        val books = library.dao.allBooks().filter { it.identityChecked == null }.take(25)
        if (books.isEmpty()) return
        val keyed = books.map { it to WorkIndex.workKey(it.isbn, it.title, it.author) }
        val series = WorkIndex.series(keyed.mapNotNull { it.second })
        val now = System.currentTimeMillis()
        for ((b, key) in keyed) {
            val s = key?.let { series[it] }
            // Fresh copy: the reader may have updated the book meanwhile.
            val current = library.dao.book(b.id) ?: continue
            library.dao.update(current.copy(workKey = key, seriesId = s?.id, seriesName = s?.name, seriesNumber = s?.number, identityChecked = now))
        }
        SeriesCache.ensure(context, keyed.mapNotNull { (_, k) -> k?.let { series[it]?.id } }.toSet())
    }
}
