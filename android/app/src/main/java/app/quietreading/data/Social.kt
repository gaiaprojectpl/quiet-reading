package app.quietreading.data

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import app.quietreading.feature.companion.CompanionSafety
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject
import java.text.Normalizer
import kotlin.random.Random

/**
 * Friends, public profile and tandem reading (Figma › Mockups › 5.3, 14 Dec 2026). Same rules as iOS `Social.swift`:
 * private by default, mutual friends, exact @name search only for public profiles, invite link, tandem notes hidden
 * until you reach their page. Real friends need accounts and a backend (not built yet); until then it all lives on
 * this phone and can be tried with sample friends.
 */
object Handle {
    const val MIN = 3
    const val MAX = 20
    private const val CHANGE_EVERY_MS = 30L * 24 * 3600 * 1000

    /** First name + 4 digits ("ola4821"), never from the email; "reader1234" without a name. */
    fun make(name: String): String {
        val first = name.trim().split(" ").firstOrNull().orEmpty()
        val folded = Normalizer.normalize(first, Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
            .lowercase().filter { it in 'a'..'z' || it in '0'..'9' }
        val base = if (folded.length >= 2) folded.take(14) else "reader"
        return base + "%04d".format(Random.nextInt(0, 10000))
    }

    fun clean(h: String) = h.trim().lowercase().replace("@", "")

    /** null = fine, otherwise what to fix. */
    fun problem(h: String): String? = when {
        h.length < MIN -> "Use at least 3 characters."
        h.length > MAX -> "Use 20 characters or fewer."
        !h.all { it in 'a'..'z' || it in '0'..'9' || it == '.' || it == '_' } -> "Use letters, numbers, dots and underscores only."
        CompanionSafety.crossesLine(h) -> "Please choose a different @name."
        else -> null
    }

    fun daysUntilChange(lastChanged: Long): Int {
        if (lastChanged <= 0) return 0
        val left = lastChanged + CHANGE_EVERY_MS - System.currentTimeMillis()
        return if (left <= 0) 0 else ((left + 86_399_999) / 86_400_000).toInt()
    }
}

data class Friend(
    val id: String, val name: String, val handle: String,
    val readingTitle: String? = null, val readingAuthor: String? = null, val readingPercent: Int? = null,
    val inCommon: Int = 0, val sharedShelves: Map<String, Int> = emptyMap(), val isPublic: Boolean = false,
    val since: Long = System.currentTimeMillis(),
    // Public profile (Kaja, 15 Dec 2026), same as iOS.
    val about: String? = null,
    val booksThisYear: Int? = null,
    /** Their last finished books, newest first. */
    val recentlyFinished: List<SharedBook> = emptyList(),
    val favouriteGenres: List<String> = emptyList(),
)

/** Search by name or @name, ignoring case and accents ("zosia", "@zos", "Zośka" all find Zosia). */
fun Friend.matches(query: String): Boolean {
    fun fold(t: String) = Normalizer.normalize(t, Normalizer.Form.NFD).replace(Regex("\\p{M}"), "").lowercase()
    val q = fold(query.trim().removePrefix("@"))
    return q.isEmpty() || q in fold(name) || q in fold(handle)
}

/** A book on someone else's profile (title, author, their rating). */
data class SharedBook(val title: String, val author: String, val stars: Double? = null)

data class TandemNote(val mine: Boolean, val quote: Boolean, val page: Int, val text: String)

data class Tandem(
    val id: String, val friendId: String, val bookTitle: String, val bookAuthor: String, val bookKey: String,
    val pageCount: Int?, val finishBy: Long?, val status: String, // invited, active, incoming
    val started: Long = System.currentTimeMillis(), val friendPage: Int = 0, val friendNotes: List<TandemNote> = emptyList(),
)

class SocialStore private constructor(private val context: Context) {
    var friends by mutableStateOf(listOf<Friend>()); private set
    var requests by mutableStateOf(listOf<Friend>()); private set
    var sent by mutableStateOf(listOf<String>()); private set
    var blocked by mutableStateOf(listOf<String>()); private set
    var tandems by mutableStateOf(listOf<Tandem>()); private set
    var isSample by mutableStateOf(false); private set
    private val scope = CoroutineScope(Dispatchers.Main)

    init { load() }

    fun friend(id: String) = friends.firstOrNull { it.id == id }
    fun tandemFor(key: String) = tandems.firstOrNull { it.bookKey == key && it.status != "incoming" }
    val incoming get() = tandems.filter { it.status == "incoming" }
    fun isFriend(id: String) = friends.any { it.id == id }
    fun isRequested(id: String) = id in sent

    /** Exact @name only, and only public profiles (or friends). */
    fun search(q: String): Friend? {
        val h = Handle.clean(q)
        if (h.length < Handle.MIN) return null
        val everyone = friends + if (isSample) SAMPLE else emptyList()
        return everyone.firstOrNull { it.handle == h && (it.isPublic || isFriend(it.id)) && it.id !in blocked }
    }

    fun sendRequest(f: Friend) {
        if (f.id in sent || isFriend(f.id)) return
        sent = sent + f.id; save()
        if (isSample) scope.launch { delay(2000); if (f.id in sent) { sent = sent - f.id; friends = friends + f; save() } }
    }
    fun accept(f: Friend) { requests = requests.filter { it.id != f.id }; friends = friends + f; save() }
    fun ignore(f: Friend) { requests = requests.filter { it.id != f.id }; save() }
    fun remove(f: Friend) { friends = friends.filter { it.id != f.id }; tandems = tandems.filter { it.friendId != f.id }; save() }
    fun block(f: Friend) { remove(f); requests = requests.filter { it.id != f.id }; blocked = blocked + f.id; save() }

    fun invite(f: Friend, book: Book, finishBy: Long?) {
        val t = Tandem(java.util.UUID.randomUUID().toString(), f.id, book.title, book.author, book.matchKey, book.pageCount, finishBy, "invited")
        tandems = tandems.filter { it.bookKey != t.bookKey } + t; save()
        if (isSample) scope.launch {
            delay(3000)
            tandems = tandems.map { if (it.id == t.id) it.copy(status = "active", friendPage = minOf(t.pageCount ?: 40, 12)) else it }; save()
        }
    }
    fun start(t: Tandem, bookKey: String) { tandems = tandems.map { if (it.id == t.id) it.copy(status = "active", bookKey = bookKey, started = System.currentTimeMillis()) else it }; save() }
    fun decline(t: Tandem) { tandems = tandems.filter { it.id != t.id }; save() }
    fun leave(t: Tandem) = decline(t)

    fun useSample(current: Book?) {
        isSample = true
        friends = SAMPLE.take(3); requests = listOf(SAMPLE[3]); sent = emptyList(); blocked = emptyList()
        val list = mutableListOf<Tandem>()
        if (current != null) {
            val total = current.pageCount ?: 300
            val ahead = minOf(total, maxOf(current.currentPage + total / 16, total / 5))
            list += Tandem("sample-zosia", "s-zosia", current.title, current.author, current.matchKey, current.pageCount, null, "active",
                started = System.currentTimeMillis() - 12L * 86_400_000, friendPage = ahead,
                friendNotes = listOf(
                    TandemNote(false, false, maxOf(1, current.currentPage - total / 20), "I did not see that coming. Talk tomorrow?"),
                    TandemNote(false, false, ahead, "Okay, this chapter. Tell me when you get here."),
                ))
        }
        list += Tandem("sample-ania", "s-ania", "Threshing Day", "Rebecca Yarros", "t:threshing day|rebecca yarros", 254, null, "incoming", friendPage = 9)
        tandems = list
        save()
    }
    fun clearSample() { isSample = false; friends = emptyList(); requests = emptyList(); sent = emptyList(); blocked = emptyList(); tandems = emptyList(); save() }

    // Storage: one JSON string in SharedPreferences (social.v1, same name as iOS).
    private val sp get() = context.getSharedPreferences("social", Context.MODE_PRIVATE)
    private fun Friend.json() = JSONObject().put("id", id).put("name", name).put("handle", handle).put("readingTitle", readingTitle)
        .put("readingAuthor", readingAuthor).put("readingPercent", readingPercent).put("inCommon", inCommon)
        .put("shelves", JSONObject(sharedShelves as Map<*, *>)).put("isPublic", isPublic).put("since", since)
        .put("about", about).put("booksThisYear", booksThisYear).put("genres", JSONArray(favouriteGenres))
        .put("finished", JSONArray(recentlyFinished.map { JSONObject().put("title", it.title).put("author", it.author).put("stars", it.stars) }))
    private fun JSONObject.friend() = Friend(getString("id"), getString("name"), getString("handle"), optString("readingTitle").ifEmpty { null },
        optString("readingAuthor").ifEmpty { null }, if (has("readingPercent")) optInt("readingPercent") else null, optInt("inCommon"),
        optJSONObject("shelves")?.let { o -> o.keys().asSequence().associateWith { o.getInt(it) } } ?: emptyMap(), optBoolean("isPublic"), optLong("since"),
        optString("about").ifEmpty { null }, if (has("booksThisYear")) optInt("booksThisYear") else null,
        optJSONArray("finished")?.let { a -> (0 until a.length()).map { a.getJSONObject(it).let { b -> SharedBook(b.getString("title"), b.optString("author"), if (b.has("stars")) b.optDouble("stars") else null) } } } ?: emptyList(),
        optJSONArray("genres")?.let { a -> (0 until a.length()).map { a.getString(it) } } ?: emptyList())
    private fun Tandem.json() = JSONObject().put("id", id).put("friendId", friendId).put("bookTitle", bookTitle).put("bookAuthor", bookAuthor)
        .put("bookKey", bookKey).put("pageCount", pageCount).put("finishBy", finishBy).put("status", status).put("started", started).put("friendPage", friendPage)
        .put("notes", JSONArray(friendNotes.map { JSONObject().put("mine", it.mine).put("quote", it.quote).put("page", it.page).put("text", it.text) }))
    private fun JSONObject.tandem() = Tandem(getString("id"), getString("friendId"), getString("bookTitle"), getString("bookAuthor"), getString("bookKey"),
        if (has("pageCount")) optInt("pageCount") else null, if (has("finishBy")) optLong("finishBy") else null, getString("status"), optLong("started"), optInt("friendPage"),
        optJSONArray("notes")?.let { a -> (0 until a.length()).map { a.getJSONObject(it).let { n -> TandemNote(n.optBoolean("mine"), n.optBoolean("quote"), n.optInt("page"), n.optString("text")) } } } ?: emptyList())

    private fun save() {
        val o = JSONObject()
            .put("friends", JSONArray(friends.map { it.json() })).put("requests", JSONArray(requests.map { it.json() }))
            .put("sent", JSONArray(sent)).put("blocked", JSONArray(blocked)).put("tandems", JSONArray(tandems.map { it.json() })).put("isSample", isSample)
        sp.edit().putString("social.v1", o.toString()).apply()
    }
    private fun load() {
        val o = sp.getString("social.v1", null)?.let { runCatching { JSONObject(it) }.getOrNull() } ?: return
        fun arr(k: String) = o.optJSONArray(k) ?: JSONArray()
        friends = (0 until arr("friends").length()).map { arr("friends").getJSONObject(it).friend() }
        requests = (0 until arr("requests").length()).map { arr("requests").getJSONObject(it).friend() }
        sent = (0 until arr("sent").length()).map { arr("sent").getString(it) }
        blocked = (0 until arr("blocked").length()).map { arr("blocked").getString(it) }
        tandems = (0 until arr("tandems").length()).map { arr("tandems").getJSONObject(it).tandem() }
        isSample = o.optBoolean("isSample")
    }
    fun eraseAll() { clearSample(); sp.edit().clear().apply() }

    companion object {
        @Volatile private var instance: SocialStore? = null
        fun get(context: Context) = instance ?: synchronized(this) { instance ?: SocialStore(context.applicationContext).also { instance = it } }
        fun inviteLink(handle: String) = "https://quietreading.app/add/$handle"

        val SAMPLE = listOf(
            Friend("s-zosia", "Zosia", "zosia.reads", "Burn of the Everflame", "Penn Cole", 52, 1, mapOf("Favourites" to 14, "Book club" to 6), true,
                about = "Fantasy and slow-burn romance. Book club on Thursdays.", booksThisYear = 31,
                recentlyFinished = listOf(SharedBook("Fourth Wing", "Rebecca Yarros", 5.0), SharedBook("The Last Wish", "Andrzej Sapkowski", 4.5),
                    SharedBook("Heat of the Everflame", "Penn Cole", 4.0)),
                favouriteGenres = listOf("Romantasy", "Fantasy")),
            Friend("s-ania", "Ania", "ania2207", "Threshing Day", "Rebecca Yarros", 4, 2, mapOf("Romantasy" to 22), false,
                about = "Mostly romantasy, sometimes a thriller.", booksThisYear = 18,
                recentlyFinished = listOf(SharedBook("Onyx Storm", "Rebecca Yarros", 4.5), SharedBook("A Court of Thorns and Roses", "Sarah J. Maas", 4.0)),
                favouriteGenres = listOf("Romantasy", "Thriller")),
            Friend("s-kasia", "Kasia", "kasia.k", "Whistler", "Ann Patchett", 61, 0, emptyMap(), false, booksThisYear = 12,
                recentlyFinished = listOf(SharedBook("Tom Lake", "Ann Patchett", 5.0), SharedBook("Lessons in Chemistry", "Bonnie Garmus", 4.0)),
                favouriteGenres = listOf("Literary fiction")),
            Friend("s-maja", "Maja", "maja.reads", "Godsgrave", "Jay Kristoff", 38, 1, mapOf("Favourites" to 9), true,
                about = "Dark fantasy, long series, big maps.", booksThisYear = 24,
                recentlyFinished = listOf(SharedBook("Nevernight", "Jay Kristoff", 5.0), SharedBook("The Name of the Wind", "Patrick Rothfuss", 4.5)),
                favouriteGenres = listOf("Dark fantasy", "Fantasy")),
            Friend("s-ewa", "Ewa", "ewa.reads", "The Nightingale", "Kristin Hannah", 20, 1, mapOf("Book club" to 6), true,
                about = "Historical fiction, with tissues nearby.", booksThisYear = 20,
                recentlyFinished = listOf(SharedBook("The Four Winds", "Kristin Hannah", 4.5), SharedBook("All the Light We Cannot See", "Anthony Doerr", 5.0)),
                favouriteGenres = listOf("Historical fiction")),
        )
    }
}

@Composable
fun rememberSocial(): SocialStore { val ctx = LocalContext.current; return remember { SocialStore.get(ctx) } }
