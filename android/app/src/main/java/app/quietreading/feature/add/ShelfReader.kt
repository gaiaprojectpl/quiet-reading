package app.quietreading.feature.add

import android.graphics.Bitmap
import android.graphics.Rect
import android.util.Log
import app.quietreading.data.BookSearch
import app.quietreading.feature.explore.ExploreBook
import app.quietreading.feature.explore.ExploreCatalog
import app.quietreading.feature.explore.ExploreFilters
import app.quietreading.feature.explore.ExploreLanguage
import app.quietreading.feature.explore.ExploreSort
import app.quietreading.feature.explore.shelfKey
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.Normalizer
import java.util.UUID
import kotlin.coroutines.resume
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Reads spine text on the phone (ML Kit) and turns it into real books (same as iOS `ShelfReader`).
 * The photo is also read in narrower slices so small spine text is bigger, words on the same spine are joined
 * into one line, small reading slips are tolerated, and on phones with Gemini Nano the on-device model names
 * the books the spine words belong to (every name is still checked in the catalogue, so nothing is invented).
 */
object ShelfReader {
    data class Found(
        val title: String, val author: String, val isbn: String? = null, val pages: Int? = null, val coverUrl: String? = null,
        val id: String = UUID.randomUUID().toString(),
    )

    /** One thing to look up: a line of spine text, or a "Title by Author" named by the on-device model. */
    data class Candidate(val text: String, val named: Pair<String, String>? = null)

    private data class Line(val text: String, val box: Rect)

    suspend fun candidates(photo: Bitmap): List<Candidate> = withContext(Dispatchers.Default) {
        val image = scaled(photo)
        val lines = mutableListOf<String>()
        // Whole photo three ways (spines are usually turned sideways), then narrower slices turned sideways.
        for (rotation in listOf(0, 90, 270)) lines += spines(recognise(image, rotation), sideways = rotation != 0)
        for (strip in strips(image)) for (rotation in listOf(90, 270)) lines += spines(recognise(strip, rotation), sideways = true)
        val cleaned = clean(lines)
        val out = mutableListOf<Candidate>()
        // Gemini Nano first, when the phone has it: it's good at turning broken spine words into real books.
        for ((t, a) in guesses(cleaned)) out += Candidate("$t $a", t to a)
        out += cleaned.map { Candidate(it) }
        val seen = mutableSetOf<String>()
        out.filter { seen.add(it.text.lowercase()) }.take(120)
    }

    /** At most 4000 px on the long side. */
    private fun scaled(b: Bitmap): Bitmap {
        val s = min(1f, 4000f / max(b.width, b.height))
        return if (s >= 1f) b else Bitmap.createScaledBitmap(b, (b.width * s).toInt(), (b.height * s).toInt(), true)
    }

    private suspend fun recognise(b: Bitmap, rotation: Int): List<Line> {
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        val lines: List<Line> = suspendCancellableCoroutine { cont ->
            recognizer.process(InputImage.fromBitmap(b, rotation))
                .addOnSuccessListener { text ->
                    val all = text.textBlocks.flatMap { it.lines }
                        .filter { (it.confidence.takeIf { c -> c > 0f } ?: 1f) >= 0.3f }
                        .mapNotNull { l -> l.boundingBox?.let { Line(l.text.trim(), it) } }
                    if (cont.isActive) cont.resume(all)
                }
                .addOnFailureListener { if (cont.isActive) cont.resume(emptyList()) }
        }
        recognizer.close()
        return lines
    }

    /**
     * Words on the same spine, joined in reading order. Sideways, a spine is a row: boxes that share most of their
     * height belong together. Single lines are kept too. (Boxes are in the turned image, y going down.)
     */
    private fun spines(lines: List<Line>, sideways: Boolean): List<String> {
        val out = lines.map { it.text }.toMutableList()
        if (!sideways) return out
        val rows = mutableListOf<MutableList<Line>>()
        for (line in lines.sortedBy { it.box.centerY() }) {
            val row = rows.firstOrNull { r ->
                val a = r[0].box
                val overlap = min(a.bottom, line.box.bottom) - max(a.top, line.box.top)
                overlap > 0.5 * min(a.height(), line.box.height())
            }
            if (row != null) row += line else rows += mutableListOf(line)
        }
        // Join only pieces that sit close together along the spine (a row can hold spines on different shelves).
        for (row in rows.filter { it.size > 1 }) {
            var piece = mutableListOf<Line>()
            for (line in row.sortedBy { it.box.left }) {
                val last = piece.lastOrNull()
                if (last != null && line.box.left - last.box.right > 3 * max(last.box.height(), line.box.height())) {
                    if (piece.size > 1) out += piece.joinToString(" ") { it.text }
                    piece = mutableListOf()
                }
                piece += line
            }
            if (piece.size > 1) out += piece.joinToString(" ") { it.text }
        }
        // Two-line titles on one spine ("CZŁOWIEK NA" over "KSIĘŻYCU"): neighbouring lines, close, sharing length.
        val sorted = lines.sortedBy { it.box.centerY() }
        sorted.forEachIndexed { i, a ->
            for (b in sorted.drop(i + 1)) {
                val gap = b.box.top - a.box.bottom
                val overlap = min(a.box.right, b.box.right) - max(a.box.left, b.box.left)
                if (gap >= -2 && gap < 1.5 * max(a.box.height(), b.box.height()) && overlap > 0) out += a.text + " " + b.text
            }
        }
        return out
    }

    /** Three overlapping vertical slices: fewer spines each, so their letters are bigger. */
    private fun strips(b: Bitmap): List<Bitmap> {
        if (b.width < 900) return emptyList()
        val n = 3
        val stripW = (b.width / n.toDouble() * 1.3).toInt()
        return (0 until n).map { i ->
            val x = max(0, min(b.width - stripW, (b.width / n.toDouble() * i).toInt() - stripW / 10))
            Bitmap.createBitmap(b, x, 0, stripW, b.height)
        }
    }

    private val noise = setOf("penguin", "vintage", "harper", "picador", "faber", "bloomsbury", "random house", "classics", "orion",
        "hodder", "macmillan", "scribner", "anchor", "bantam", "tor", "orbit", "virago", "oxford", "everyman",
        "puffin", "penguin books", "vintage classics", "penguin classics", "a novel", "novel")

    private fun clean(lines: List<String>): List<String> {
        val seen = mutableSetOf<String>()
        return lines.mapNotNull { raw ->
            val line = raw.trim { it.isWhitespace() || (!it.isLetterOrDigit() && it != '&') }
            val letters = line.count { it.isLetter() }
            if (letters < 4 || letters * 2 < line.length || line.lowercase() in noise) return@mapNotNull null
            if (seen.add(line.lowercase().filter { it.isLetter() })) line else null
        }.take(120)
    }

    /** Gemini Nano (on the phone): which real books do these spine words belong to? Empty when unavailable. */
    private suspend fun guesses(lines: List<String>): List<Pair<String, String>> {
        if (lines.isEmpty()) return emptyList()
        return runCatching {
            val model = com.google.mlkit.genai.prompt.Generation.getClient()
            if (model.checkStatus() != com.google.mlkit.genai.common.FeatureStatus.AVAILABLE) return emptyList()
            val prompt = "You read text found on the spines of books on a shelf. The text is broken, partly misread and mixed with publisher " +
                "names. Name the real, published books it most likely shows. Only books the text clearly points to; never add books that " +
                "aren't there. Reply with JSON only, like {\"books\": [{\"title\": \"…\", \"author\": \"…\"}]}, at most 25.\n\n" +
                "Spine text, one piece per line:\n" + lines.take(50).joinToString("\n")
            val text = model.generateContent(prompt).candidates.firstOrNull()?.text.orEmpty()
            val json = JSONObject("{" + text.substringAfter("{").substringBeforeLast("}") + "}")
            val books = json.optJSONArray("books") ?: return emptyList()
            (0 until books.length()).mapNotNull { i ->
                val o = books.optJSONObject(i) ?: return@mapNotNull null
                val t = o.optString("title").trim()
                if (t.isEmpty()) null else t to o.optString("author").trim()
            }.take(25)
        }.getOrElse { Log.i("ShelfScan", "No on-device names: $it"); emptyList() }
    }

    /**
     * Each candidate checked in the catalogues, four at a time; null when it isn't a book.
     * 1. Open Library. 2. Google Books for lines Open Library didn't know (longest first, at most 40).
     * 3. The Polish National Library (data.bn.org.pl, free, no key), and author first.
     */
    fun match(candidates: List<Candidate>): Flow<Found?> = channelFlow {
        val unmatched = java.util.Collections.synchronizedList(mutableListOf<String>())
        val gate = Semaphore(4)
        val jobs = candidates.map { c ->
            launch {
                gate.withPermit {
                    val f = c.named?.let { (t, a) -> named(t, a) } ?: book(c.text)
                    if (f == null && c.named == null) unmatched += c.text
                    send(f)
                }
            }
        }
        jobs.forEach { it.join() }
        var lines = unmatched.toList()
        val all = candidates.filter { it.named == null }.map { it.text }
        val seen = mutableSetOf<String>()
        val tryGoogle = lines.filter { significant(it).isNotEmpty() && it.length >= 6 && seen.add(it.lowercase()) }.sortedByDescending { it.length }.take(40)
        val still = java.util.Collections.synchronizedSet(lines.toMutableSet())
        tryGoogle.map { l -> launch { gate.withPermit { googleBook(l)?.let { still -= l; send(it) } } } }.forEach { it.join() }
        lines = lines.filter { it in still }
        NationalLibrary.match(lines, all) { send(it) }
    }

    /** A book the on-device model named: kept only when the catalogue has it under that title. */
    private suspend fun named(title: String, author: String): Found? {
        val b = ExploreCatalog.find(title, author) ?: return null
        if (BookSearch.isStudyGuide(b.title, b.author)) return null
        return found(b, surname(b.author))
    }

    /** The same book twice ("Little Women" and "Little Women, By Louisa May Alcott"): same author, one title starts the other. */
    fun same(a: Found, b: Found): Boolean {
        val ka = shelfKey(a.title, a.author); val kb = shelfKey(b.title, b.author)
        if (ka == kb) return true
        if (NationalLibrary.fold(mainTitle(a.title)).filter { it.isLetter() } == NationalLibrary.fold(mainTitle(b.title)).filter { it.isLetter() }) return true
        val ta = a.title.lowercase().filter { it.isLetter() }; val tb = b.title.lowercase().filter { it.isLetter() }
        val sameAuthor = ka.substringAfter("|") == kb.substringAfter("|")
        return sameAuthor && min(ta.length, tb.length) >= 5 && (ta.startsWith(tb) || tb.startsWith(ta))
    }

    /** The catalogue book a line of spine text names, when its title words are really there (one-letter slips allowed). */
    private suspend fun book(text: String): Found? {
        bookExact(text)?.let { return it }
        // Reading slips the catalogue's all-words search can't get past: initials read as "J.RR.", and a small
        // word glued to the one before it ("REMAINSOF THE DAY"). Try once more without them.
        val tidy = tidyLine(text)
        if (tidy != text) bookExact(tidy)?.let { return it }
        // Stray letters at the edge of a spine: try without the last, then the first word.
        val parts = text.split(" ").filter { it.isNotEmpty() }
        if (parts.size < 3) return null
        return bookExact(parts.dropLast(1).joinToString(" ")) ?: bookExact(parts.drop(1).joinToString(" "))
    }

    private fun tidyLine(text: String): String = text.split(" ").filter { it.isNotEmpty() }
        .filterNot { w -> w.contains('.') && w.count { it.isLetter() } <= 3 }   // "J.RR.", "J.R.R."
        .joinToString(" ") { w -> Regex("^(\\p{L}{4,}?)(OF|THE|AND|of|the|and)$").find(w)?.let { "${it.groupValues[1]} ${it.groupValues[2]}" } ?: w }

    private val initialsOnly = Regex("^([A-Z]\\.\\s?){1,3}[A-Z][a-z]+$")

    private suspend fun bookExact(text: String): Found? {
        val results = runCatching { ExploreCatalog.search(text, ExploreFilters(language = ExploreLanguage.Any), ExploreSort.BestMatch, limit = 3).books }
            .getOrNull() ?: return null
        val words = significant(text)
        fun has(w: String) = words.any { it == w || (w.length >= 5 && close(it, w)) }
        for (b in results) {
            if (BookSearch.isStudyGuide(b.title, b.author)) continue
            val titleWords = significant(mainTitle(b.title))
            if (titleWords.isEmpty()) continue
            // An author's name on a spine isn't a biography of them.
            if (initialsOnly.matches(b.title)) continue
            // A one-word title must be read exactly.
            if (titleWords.size == 1 && titleWords[0] !in words) continue
            val sur = surname(b.author)
            val inText = titleWords.count(::has)
            val ok = inText == titleWords.size || (inText >= titleWords.size * 0.6 && has(sur))
            if (ok && (titleWords.size >= 2 || text.split(" ").size <= 4 || has(sur))) return found(b, sur)
        }
        return null
    }

    /** Google Books for a line Open Library didn't know; the same rules. */
    private suspend fun googleBook(text: String): Found? {
        val words = significant(text)
        fun has(w: String) = words.any { it == w || (w.length >= 5 && close(it, w)) }
        for (b in BookSearch.google(text).take(5)) {
            if (BookSearch.isStudyGuide(b.title, b.author)) continue
            val titleWords = significant(mainTitle(b.title))
            // A "person" who is really the book's own title is a bad record.
            if (significant(b.author).toSet().let { it.isNotEmpty() && significant(b.title).toSet().containsAll(it) }) continue
            if (titleWords.isEmpty() || b.author.isEmpty()) continue
            if (titleWords.size == 1 && titleWords[0] !in words) continue
            if (initialsOnly.matches(b.title)) continue
            val sur = surname(b.author)
            val inText = titleWords.count(::has)
            val ok = inText == titleWords.size || (inText >= titleWords.size * 0.6 && has(sur))
            if (!ok || !(titleWords.size >= 2 || text.split(" ").size <= 4 || has(sur))) continue
            return Found(mainTitle(b.title), b.author.substringBefore(", "), b.isbn, b.pageCount, b.coverUrl)
        }
        return null
    }

    /** The words that matter on a spine: "Murdle: Volume 1 (Murdle, 1)" → "Murdle". */
    fun mainTitle(t: String): String {
        var s = t.replace(Regex("\\s*\\([^)]*\\)"), "")
        val colon = s.indexOf(':')
        if (colon >= 3) s = s.substring(0, colon)
        return s.trim()
    }

    private fun found(b: ExploreBook, surname: String): Found {
        // Catalogue titles sometimes carry the author ("Little Women, By Louisa May Alcott") or a series note.
        var title = b.title
        Regex(",?\\s+by\\s+.+$", RegexOption.IGNORE_CASE).find(title)?.let { if (it.value.lowercase().contains(surname)) title = title.substring(0, it.range.first) }
        title = title.replace(Regex("\\s*[:;]?\\s*\\([^)]*\\)\\s*$"), "").trim { it.isWhitespace() || it == ':' || it == ';' }
        // The writer, not the translator.
        return Found(title, b.author.substringBefore(", "), b.isbn, b.pages, b.largeCoverUrl ?: b.coverUrl)
    }

    private fun surname(author: String) = author.substringBefore(",").split(" ").lastOrNull()?.lowercase().orEmpty()

    /** At most [limit] letters different (OCR slips). */
    internal fun close(a: String, b: String, limit: Int = 1): Boolean {
        if (abs(a.length - b.length) > limit) return false
        var prev = IntArray(b.length + 1) { it }
        for (i in 1..a.length) {
            val cur = IntArray(b.length + 1); cur[0] = i
            for (j in 1..b.length) cur[j] = minOf(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + if (a[i - 1] == b[j - 1]) 0 else 1)
            prev = cur
        }
        return prev[b.length] <= limit
    }

    private val stop = setOf("the", "a", "an", "and", "of", "in", "on", "to", "for", "at", "by", "with")
    private fun significant(s: String) = s.lowercase().replace("&", " and ").split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length >= 2 && it !in stop }
}

/**
 * The Polish National Library catalogue (data.bn.org.pl): free, no key, strong on Polish and other European
 * editions. Used for spine text Open Library and Google Books don't know (same as iOS `NationalLibrary`).
 */
object NationalLibrary {
    private data class Record(val title: String, val author: String, val isbn: String?)

    suspend fun match(lines: List<String>, allText: List<String>, emit: suspend (ShelfReader.Found) -> Unit) {
        val spineWords = allText.flatMap(::words).toSet()
        val names = authors(allText).take(8)
        val shelfLetters = allText.joinToString(" ") { fold(it).filter { c -> c.isLetter() } }
        // Lines worth a title search: at least two real words, longest first.
        val seen = mutableSetOf<String>()
        val titled = lines.filter { words(it).size >= 2 && seen.add(words(it).joinToString(" ")) }.sortedByDescending { words(it).size }.take(80)
        for (line in titled) byTitle(line, spineWords, names, shelfLetters)?.let { emit(it) }
        // Author first: names on several spines, or "First Last" lines.
        for (surname in names) byAuthor(surname, allText).forEach { emit(it) }
    }

    /** Lower case, no accents ("Księżycu" → "ksiezycu"), so OCR slips on accents still match. */
    fun fold(s: String): String =
        Normalizer.normalize(s.lowercase().replace("ł", "l"), Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "")

    private val stop = setOf("the", "and", "of", "na", "i", "w", "z", "o", "do", "od", "sa", "der", "die", "das", "und", "a", "an")
    fun words(s: String) = fold(s).split(Regex("[^\\p{L}]+")).filter { it.length >= 2 && it !in stop }

    /** "Bogowie muszą być szaleni / Seria o Dorze Wilk ; 2" → "Bogowie muszą być szaleni". */
    private fun mainTitle(t: String) = t.substringBefore(" / ").substringBefore(" : ").trim { it.isWhitespace() || it in ".:;/" }

    /** "Jadowska, Aneta (1981- ) Fabryka Słów…" → "Aneta Jadowska". */
    private fun person(a: String): String {
        val m = Regex("^([^,(]+),\\s*([^(,]+?)\\s*(\\(|$)").find(a) ?: return a
        val last = m.groupValues[1].trim(); val first = m.groupValues[2].trim()
        return if (first.isEmpty()) last else "$first $last"
    }

    private suspend fun search(params: Map<String, String>): List<Record> = withContext(Dispatchers.IO) {
        runCatching {
            val q = params.entries.joinToString("&") { "${it.key}=${URLEncoder.encode(it.value, "UTF-8")}" }
            val c = URL("https://data.bn.org.pl/api/institutions/bibs.json?$q&limit=50").openConnection() as HttpURLConnection
            c.connectTimeout = 15_000; c.readTimeout = 20_000
            c.setRequestProperty("User-Agent", "QuietReading/0.1 (Android)")
            val text = try { if (c.responseCode == 200) c.inputStream.use { it.readBytes() }.toString(Charsets.UTF_8) else null } finally { c.disconnect() }
            val bibs = text?.let { JSONObject(it).optJSONArray("bibs") } ?: return@runCatching emptyList()
            (0 until bibs.length()).mapNotNull { i ->
                val b = bibs.optJSONObject(i) ?: return@mapNotNull null
                // Books only: an ISBN (10 or 13 digits), not a journal article (ISSN).
                val isbn = b.optString("isbnIssn").filter { it.isDigit() || it == 'X' }
                val t = b.optString("title")
                if ((isbn.length != 10 && isbn.length != 13) || t.isEmpty()) null else Record(mainTitle(t), person(b.optString("author")), isbn)
            }
        }.getOrDefault(emptyList())
    }

    private fun found(r: Record) = ShelfReader.Found(r.title, r.author, r.isbn, null,
        r.isbn?.let { "https://covers.openlibrary.org/b/isbn/$it-M.jpg?default=false" })

    private fun near(a: String, b: String) = min(a.length, b.length) >= 5 && ShelfReader.close(a, b, limit = 2)

    /** A line of spine text → the library's book whose title is in it. */
    private suspend fun byTitle(line: String, spineWords: Set<String>, names: List<String>, shelfLetters: String): ShelfReader.Found? {
        val lineWords = words(line).toSet()
        val original = line.split(Regex("[^\\p{L}]+")).filter { w -> w.length >= 3 && names.none { fold(w).contains(it) } }
        if (original.isEmpty()) return null
        val records = search(mapOf("title" to original.sortedByDescending { it.length }.take(3).joinToString(" ")))
        val fits = records.filter { r ->
            val tw = words(r.title)
            if (tw.size < 2) return@filter false
            if (lineWords.containsAll(tw)) return@filter true
            val matched = tw.filter { w -> w in lineWords || lineWords.any { near(it, w) } }
            val author = words(r.author).lastOrNull().orEmpty()
            matched.size * 2 >= tw.size && matched.any { it.length >= 6 } && author.length >= 4 && shelfLetters.contains(author)
        }
        // The edition whose author is printed on the shelf.
        val onShelf = { r: Record -> words(r.author).any { p -> p.length >= 4 && (p in spineWords || spineWords.any { near(it, p) }) } }
        return (fits.firstOrNull(onShelf) ?: fits.firstOrNull())?.let(::found)
    }

    /** Names seen on the spines: letters repeated on several lines, or the last word of a "First Last" line. */
    private fun authors(lines: List<String>): List<String> {
        val count = mutableMapOf<String, Int>()
        for (t in lines.map { fold(it).filter { c -> c.isLetter() } }.toSet()) {
            val here = mutableSetOf<String>()
            for (len in 6..max(6, min(12, t.length))) if (t.length >= len) for (start in 0..(t.length - len)) here += t.substring(start, start + len)
            here.forEach { count[it] = (count[it] ?: 0) + 1 }
        }
        val frequent = count.filter { it.value >= 4 }.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenByDescending { it.key.length }).map { it.key }
        val repeated = mutableListOf<String>()
        for (s in frequent) if (repeated.none { it.contains(s) || s.contains(it) }) repeated += s
        val named = lines.mapNotNull { l ->
            val parts = l.split(" ")
            if (parts.size == 2 && parts.all { it.firstOrNull()?.isUpperCase() == true && it.length >= 3 }) words(parts[1]).firstOrNull() else null
        }
        return (repeated + named).distinct()
    }

    /** An author whose name is on the shelf: their books whose title is on a spine line. */
    private suspend fun byAuthor(surname: String, lines: List<String>): List<ShelfReader.Found> {
        val records = search(mapOf("author" to surname))
        val lineWords = lines.map { words(it).toSet() }
        val lineLetters = lines.map { fold(it).filter { c -> c.isLetter() } }
        val seen = mutableSetOf<String>()
        return records.mapNotNull { r ->
            if (!(fold(r.author).filter { it.isLetter() }.contains(surname) || words(r.author).any { surname.contains(it) && it.length >= 5 })) return@mapNotNull null
            val tw = words(r.title)
            if (tw.isEmpty()) return@mapNotNull null
            val hit = lineWords.zip(lineLetters).any { (ws, letters) ->
                val matched = tw.filter { w -> w in ws || (w.length >= 6 && (letters.contains(w) || ws.any { near(it, w) })) }
                (matched.size * 2 >= tw.size && matched.any { it.length >= 6 }) || matched.any { it.length >= 8 }
            }
            if (hit && seen.add(fold(r.title))) found(r) else null
        }
    }
}
