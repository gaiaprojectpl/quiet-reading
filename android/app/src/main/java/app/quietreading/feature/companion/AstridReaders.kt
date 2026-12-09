package app.quietreading.feature.companion

import android.content.Context
import app.quietreading.feature.explore.ExploreBook
import app.quietreading.feature.explore.ExploreCatalog
import app.quietreading.feature.explore.ExploreFilters
import app.quietreading.feature.explore.ExploreLanguage
import app.quietreading.feature.explore.ExploreSort
import org.json.JSONObject
import java.text.DecimalFormat

/**
 * Persona v0.4 · "What readers think" (Kaja, 30 Nov; same as iOS `AstridReaders`): Astrid hasn't read books and has
 * no opinions, so "Is it good?" gets what readers say, attributed to readers, then a link to this reader's taste.
 * Data: for books on Astrid's shelf, `assets/astrid-readers.json` (built from Hardcover reader ratings, mood tags and
 * character tags by tools/build_astrid_readers.py; no token in the app). Other books: Open Library ratings and
 * moods read from its subjects. When the data is thin she says so instead of guessing.
 */
object AstridReaders {
    data class View(
        val book: ExploreBook, val rating: Double?, val ratingsCount: Int, val moods: List<String>,
        val liked: List<String> = emptyList(), val disliked: List<String> = emptyList(),
    ) {
        val enoughData: Boolean get() = ratingsCount >= 20 && moods.isNotEmpty()
        val mixed: Boolean get() = (rating ?: 5.0) < 3.7 && ratingsCount >= 20
    }

    /** Catalogue tag → how readers describe a book. */
    private val tagWords = mapOf(
        "cosy" to "cosy", "hopeful" to "hopeful", "funny" to "funny", "moving" to "moving", "dark" to "dark", "tense" to "suspenseful",
        "thoughtful" to "thoughtful", "gentle" to "gentle", "magical" to "magical", "adventure" to "adventurous", "romance" to "romantic",
    )

    /** Open Library subject (lowercased, contains) → mood word, for books outside Astrid's shelf. */
    private val subjectWords = listOf(
        "suspense" to "suspenseful", "gothic" to "gothic", "humor" to "funny", "humour" to "funny", "psychological" to "psychological",
        "atmospher" to "atmospheric", "love stories" to "romantic", "romance" to "romantic", "adventure" to "adventurous",
        "coming of age" to "coming-of-age", "magic" to "magical", "dystopia" to "dystopian", "satire" to "satirical",
        "friendship" to "warm", "family" to "family-centred", "war" to "moving", "grief" to "moving",
    )

    private data class Stored(val rating: Double?, val count: Int, val moods: List<String>, val liked: List<String>, val disliked: List<String>, val enough: Boolean)

    @Volatile private var stored: Map<String, Stored> = emptyMap()

    /** Reads the bundled reader data once (called when the chat store starts). */
    fun load(context: Context) {
        if (stored.isNotEmpty()) return
        stored = runCatching {
            val json = JSONObject(context.assets.open("astrid-readers.json").bufferedReader().use { it.readText() })
            json.keys().asSequence().associateWith { k ->
                val o = json.getJSONObject(k)
                fun list(name: String) = o.optJSONArray(name)?.let { a -> (0 until a.length()).map { a.getString(it) } }.orEmpty()
                Stored(o.optDouble("rating").takeIf { !it.isNaN() }, o.optInt("ratings_count"), list("top_moods"), list("liked"), list("disliked"),
                    o.optBoolean("enough_data"))
            }
        }.getOrDefault(emptyMap())
    }

    suspend fun view(title: String): View? {
        val book = runCatching { ExploreCatalog.search(title, ExploreFilters(language = ExploreLanguage.Any), ExploreSort.BestMatch, limit = 1).books.firstOrNull() }
            .getOrNull() ?: return null
        if (!CompanionContext.key(book.title).startsWith(CompanionContext.key(title).take(8))) return null
        val s = stored[CompanionContext.key(book.title)] ?: stored[CompanionContext.key(title)]
        if (s != null && s.enough) return View(book, s.rating, s.count, s.moods.take(2), s.liked, s.disliked)
        val moods = AstridLibrary.all.firstOrNull { CompanionContext.key(it.title) == CompanionContext.key(book.title) }
            ?.tagList?.mapNotNull { tagWords[it] }.orEmpty().toMutableList()
        if (moods.size < 2) {
            val subjects = book.subjects.map { it.lowercase() }
            for ((sub, w) in subjectWords) if (subjects.any { it.contains(sub) } && w !in moods) moods += w
        }
        return View(book, book.rating, book.ratingsCount ?: 0, moods.take(2))
    }

    /** The answer, following T09 / T28 / T29. At most one question, at the end. */
    suspend fun answer(title: String, c: CompanionContext): CompanionMessage {
        fun say(text: String) = CompanionMessage(CompanionMessage.Role.Companion, text)
        val key = CompanionContext.key(title)
        // They've read it: their view first.
        c.finished.firstOrNull { CompanionContext.key(it.title) == key }?.let { return say("You’ve read *${it.title}* yourself. What did you think of it?") }
        val v = view(title)
        if (v == null || !v.enoughData) {
            return say("I don’t have enough from other readers to say much about *${v?.book?.title ?: title}*, and I’d rather not guess. What drew you to it?")
        }
        val t = v.book.title
        val moods = v.moods.joinToString(" and ")
        var text = if (v.mixed) "Readers are a little divided on *$t*. Many describe it as **$moods**."
            else "Based on readers’ reviews and comments, *$t* is often described as **$moods**."
        // Honest balance, from aggregated reader tags (T28 / T29): what many love, what some find.
        val loved = v.liked.take(2).joinToString(" and ")
        val some = v.disliked.firstOrNull()
        text += when {
            loved.isNotEmpty() && some != null -> " Many readers love $loved, and some find $some."
            loved.isNotEmpty() -> " Many readers love $loved."
            some != null -> " Some readers find $some."
            v.mixed -> " Some find it isn’t quite for them."
            else -> ""
        }
        v.rating?.let { r ->
            val count = if (v.ratingsCount >= 1000) DecimalFormat("0.#").format(v.ratingsCount / 1000.0) + "k" else "${v.ratingsCount}"
            text += " It’s rated **${DecimalFormat("0.0").format(r)}** by around $count readers."
        }
        // Link to this reader: a 4★+ finished book that shares a feeling.
        val wanted = v.moods.toSet()
        val link = c.finished.firstOrNull { l ->
            (l.stars ?: 0.0) >= 4 && (AstridLibrary.all.firstOrNull { CompanionContext.key(it.title) == CompanionContext.key(l.title) }
                ?.let { e -> e.tagList.mapNotNull { tagWords[it] }.any { it in wanted } }
                ?: l.moods.map { it.lowercase() }.any { it in wanted })
        }
        val stars = link?.stars
        if (link != null && stars != null) text += " Since you gave *${link.title}* ${DecimalFormat("0.#").format(stars)} stars, I think the mood might suit you."
        val keyT = CompanionContext.key(t)
        return when {
            key in c.wantToReadKeys || keyT in c.wantToReadKeys -> say("$text It’s already waiting on your Want to read list.")
            keyT !in c.excludedKeys -> CompanionMessage(
                CompanionMessage.Role.Companion, "$text Would you like to add it to your Want to read?", offersAdd = true,
                picks = listOf(CompanionPick(v.book.id, t, v.book.author, v.book.pages, v.book.isbn, v.book.coverUrl, "")),
            )
            else -> say(text)
        }
    }
}
