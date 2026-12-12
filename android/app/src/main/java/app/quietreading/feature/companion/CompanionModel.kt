package app.quietreading.feature.companion

import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import app.quietreading.data.Book
import app.quietreading.data.Keys
import app.quietreading.data.ReadingTaste
import app.quietreading.data.SeriesGuide
import app.quietreading.data.ReadingStatus
import app.quietreading.feature.stats.ReadingStats
import app.quietreading.feature.stats.oneDecimal
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** Flow 12 · Reading companion. Settings keys (same names as iOS, Astrid & privacy). */
object CompanionKeys {
    val enabled = Keys.companionEnabled                                    // set by the consent screen
    val includeNotes = booleanPreferencesKey("companionIncludeNotes")
    val nudge = booleanPreferencesKey("companionNudge")                    // one Home card near the end of a book
    val historyDays = intPreferencesKey("companionHistoryDays")            // 30 (default), 7, 0 = don't keep
    val notForMe = stringPreferencesKey("companionNotForMe")               // titles turned down, joined with "\n"
    /** Off by default: Astrid may use the reader's first name and "About me" from their profile. */
    val includeProfile = booleanPreferencesKey("companionIncludeProfile")
    val nudgeDismissed = stringPreferencesKey("companionNudgeDismissed")
}

/** A real book suggested inside an answer (Chat book card). Always from the catalogue. */
data class CompanionPick(
    val id: String,
    val title: String,
    val author: String,
    val pageCount: Int? = null,
    val isbn: String? = null,
    val coverUrl: String? = null,
    val reason: String = "",
    val state: State = State.Open,
    /** Already on the reader's Want to read (card shows "On your Want to read"). */
    val onWantToRead: Boolean = false,
) {
    enum class State { Open, Added, NotForMe }

    fun json(): JSONObject = JSONObject().put("id", id).put("title", title).put("author", author)
        .put("pageCount", pageCount ?: JSONObject.NULL).put("isbn", isbn ?: JSONObject.NULL)
        .put("coverUrl", coverUrl ?: JSONObject.NULL).put("reason", reason).put("state", state.name).put("onWantToRead", onWantToRead)

    companion object {
        fun from(o: JSONObject) = CompanionPick(
            o.optString("id"), o.optString("title"), o.optString("author"),
            o.optInt("pageCount", 0).takeIf { it > 0 }, o.optString("isbn").takeIf { it.isNotEmpty() && it != "null" },
            o.optString("coverUrl").takeIf { it.isNotEmpty() && it != "null" }, o.optString("reason"),
            runCatching { State.valueOf(o.optString("state")) }.getOrDefault(State.Open),
            o.optBoolean("onWantToRead"),
        )
    }
}

/** One turn in the conversation. */
data class CompanionMessage(
    val role: Role,
    val text: String,
    val picks: List<CompanionPick> = emptyList(),
    val followUps: List<String> = emptyList(),
    val showGoal: Boolean = false,
    val status: Status = Status.Done,
    val date: Long = System.currentTimeMillis(),
    /** 1 helpful, -1 not helpful. */
    val feedback: Int = 0,
    val id: String = UUID.randomUUID().toString(),
    /** Astrid offered books ("Would you like a short book?"): a "yes" next means suggest. */
    val offersBooks: Boolean = false,
    /** Astrid asked cosy or adventure: the answer is a book request. */
    val askedPreference: Boolean = false,
    /** Astrid asked "Would you like to add it to your Want to read?" about her one card: a typed yes adds it. */
    val offersAdd: Boolean = false,
) {
    enum class Role { Me, Companion }
    enum class Status { Done, Streaming, Failed }

    fun json(): JSONObject = JSONObject().put("id", id).put("role", role.name).put("text", text)
        .put("picks", JSONArray(picks.map { it.json() })).put("followUps", JSONArray(followUps))
        .put("showGoal", showGoal).put("status", status.name).put("date", date).put("feedback", feedback)
        .put("offersBooks", offersBooks).put("askedPreference", askedPreference).put("offersAdd", offersAdd)

    companion object {
        fun from(o: JSONObject): CompanionMessage? = runCatching {
            val picks = o.optJSONArray("picks")
            val follow = o.optJSONArray("followUps")
            CompanionMessage(
                role = Role.valueOf(o.getString("role")), text = o.optString("text"),
                picks = picks?.let { a -> (0 until a.length()).map { CompanionPick.from(a.getJSONObject(it)) } }.orEmpty(),
                followUps = follow?.let { a -> (0 until a.length()).map { a.getString(it) } }.orEmpty(),
                showGoal = o.optBoolean("showGoal"), status = Status.valueOf(o.optString("status", "Done")),
                date = o.optLong("date"), feedback = o.optInt("feedback"), id = o.optString("id"),
                offersBooks = o.optBoolean("offersBooks"), askedPreference = o.optBoolean("askedPreference"),
                offersAdd = o.optBoolean("offersAdd"),
            )
        }.getOrNull()
    }
}

/**
 * What the companion knows about the reader. Titles, authors, ratings, moods and progress only:
 * never the email, photo or location. Notes, and the first name + "About me", only when the reader turns them on.
 * Profile › Your reading taste when filled in.
 */
class CompanionContext(
    books: List<Book>, val goal: Int, includeNotes: Boolean, val notForMe: List<String>, val liked: List<String> = emptyList(),
    val taste: ReadingTaste.Snapshot = ReadingTaste.Snapshot(),
    /** First name and "About me", only with "Include my profile" on. */
    val firstName: String? = null, val about: String? = null,
    /** For "next in your series" (series lists cached on this phone). */
    androidContext: android.content.Context? = null,
) {
    data class Line(val title: String, val author: String, val stars: Double?, val moods: List<String>, val pages: Int?)
    /** The next unread book in a series the reader is reading or finished. */
    data class NextInSeries(val title: String, val author: String, val seriesName: String, val number: Double, val onShelf: Boolean)

    private fun line(b: Book) = Line(b.title, b.author, b.stars ?: b.entity.rating?.toDouble(), b.moods, b.pageCount)

    val finished: List<Line>
    val reading: List<Line>
    val wantToRead: List<Line>
    val notes: List<String>
    val finishedThisYear: Int
    val year: Int
    val perMonth: Double
    val onPaceFor: Int
    val currentTitle: String?
    val pagesLeftInCurrent: Int?
    /** The page they're on in the Reading now book (null before they start). */
    val currentPage: Int?
    /** "on page 120 of 340" for the book being read now (spoiler line). */
    val currentPageLine: String?
    val libraryKeys: Set<String>
    /** Never suggested: read, reading, put down, or "Not for me". */
    val excludedKeys: Set<String>
    val wantToReadKeys: Set<String>
    /** Same rule as [excludedKeys], by Open Library work (catches other editions and translations). */
    val excludedWorkKeys: Set<String>
    /** Series id → book numbers the reader read, is reading or put down (to keep series order). */
    val readInSeries: Map<String, Set<Double>>
    val seriesNext: List<NextInSeries>
    /** This year's finished books with the highest ratings ("How is my reading year going?"). */
    val topThisYear: List<String>

    init {
        val stats = ReadingStats(books)
        finished = stats.finished.sortedWith(compareByDescending<Book> { it.stars ?: 0.0 }.thenByDescending { it.dateFinished ?: 0 }).take(25).map(::line)
        val readingBooks = books.filter { it.status == ReadingStatus.Reading }.sortedByDescending { it.lastUpdated }
        reading = readingBooks.map(::line)
        wantToRead = books.filter { it.status == ReadingStatus.ToRead }.take(10).map(::line)
        notes = if (includeNotes) books.flatMap { b -> b.sessions.mapNotNull { it.note } }.takeLast(10).map { it.take(160) } else emptyList()
        val g = stats.goal(goal, stats.currentYear)
        finishedThisYear = g.done
        year = stats.currentYear
        perMonth = g.perMonth
        onPaceFor = g.onPaceFor
        val current = readingBooks.firstOrNull()
        currentTitle = current?.title
        pagesLeftInCurrent = current?.let { b -> b.pageCount?.let { maxOf(0, it - b.currentPage) } }
        currentPage = current?.currentPage?.takeIf { it > 0 }
        currentPageLine = current?.let { b -> if (b.currentPage > 0) "on page ${b.currentPage}" + (b.pageCount?.let { " of $it" } ?: "") else "just starting" }
        libraryKeys = books.map { key(it.title) }.toSet()
        val notToRead = books.filter { it.status != ReadingStatus.ToRead && it.status != ReadingStatus.Unsorted }
        excludedKeys = notToRead.map { key(it.title) }.toSet() + notForMe.map(::key)
        wantToReadKeys = books.filter { it.status == ReadingStatus.ToRead }.map { key(it.title) }.toSet()
        excludedWorkKeys = notToRead.mapNotNull { it.workKey }.toSet()
        readInSeries = notToRead.filter { it.entity.seriesId != null && it.seriesNumber != null }
            .groupBy { it.entity.seriesId!! }.mapValues { (_, bs) -> bs.mapNotNull { it.seriesNumber }.toSet() }
        val thisYear = java.util.Calendar.getInstance().get(java.util.Calendar.YEAR)
        topThisYear = stats.finished.filter { b ->
            b.dateFinished?.let { java.util.Calendar.getInstance().apply { timeInMillis = it }.get(java.util.Calendar.YEAR) == thisYear } == true
        }.filter { (it.stars ?: 0.0) >= 4 }
            .sortedWith(compareByDescending<Book> { it.stars ?: 0.0 }.thenByDescending { it.dateFinished ?: 0 }).take(2).map { it.title }
        val nexts = mutableListOf<NextInSeries>()
        if (androidContext != null) for (b in books.filter { it.entity.seriesId != null && (it.status == ReadingStatus.Read || it.status == ReadingStatus.Reading) }
            .sortedByDescending { it.lastUpdated }) {
            if (nexts.size >= 2) break
            val n = SeriesGuide.next(androidContext, b, books) ?: continue
            val l = NextInSeries(n.title, n.author, n.seriesName, n.number, n.onShelf != null)
            if (l !in nexts) nexts += l
        }
        seriesNext = nexts
    }

    companion object {
        fun key(title: String) = title.lowercase().filter { it.isLetterOrDigit() }
    }
}

/**
 * The model returns a small Markdown subset; anything outside it is removed before display
 * (headings, emoji, links, code, tables, exclamation marks, internal fields).
 */
object CompanionText {
    private val words = mapOf(1 to "one", 2 to "two", 3 to "three", 4 to "four", 5 to "five")

    /** Books can be dropped when the catalogue can't confirm them, so "two/three books" must match the cards shown. */
    fun matchCount(text: String, picks: Int): String {
        if (picks <= 0) return text
        val right = words[picks] ?: return text
        var out = text
        for ((n, w) in words) {
            if (n == picks) continue
            out = out.replace("**$w ", "**$right ").replace("**${w.cap()} ", "**${right.cap()} ")
            out = Regex("\\b$w ").replaceFirst(out, "$right ")
            out = Regex("\\b${w.cap()} ").replaceFirst(out, "${right.cap()} ")
        }
        if (picks == 1) {
            for ((a, b) in listOf("books" to "book", "tales" to "tale", "stories" to "story", "standalones" to "standalone", "reads" to "read", "Both" to "It", "both" to "it")) {
                out = out.replace(" $a ", " $b ").replace(" $a**", " $b**")
                if (out.startsWith("$a ")) out = b + out.removePrefix(a)
            }
        }
        return out
    }

    private fun String.cap() = replaceFirstChar { it.uppercase() }

    /** A reply without book cards: drop sentences that announce books ("Here are **two**…"), keep 4 sentences at most. */
    fun talk(text: String): String {
        var sentences = Regex("[^.?]+[.?]+").findAll(text).map { it.value.trim() }.toMutableList()
        if (sentences.isEmpty()) return text
        sentences.removeAll { val l = it.lowercase(); l.startsWith("here are") || l.startsWith("here is") || l.startsWith("here’s") || l.startsWith("both ") }
        if (sentences.size > 4) {
            val question = sentences.drop(3).firstOrNull { it.endsWith("?") }
            sentences = (sentences.take(3) + listOfNotNull(question)).toMutableList()
        }
        return sentences.joinToString(" ")
    }

    /** Bold is for short key facts only: unbold anything longer than 5 words. */
    fun unboldLong(line: String): String = Regex("\\*\\*([^*]+)\\*\\*").replace(line) { m ->
        val inner = m.groupValues[1]
        if (inner.trim().split(Regex("\\s+")).size > 5) inner else m.value
    }

    private fun isEmoji(cp: Int) = (cp in 0x1F000..0x1FAFF) || (cp in 0x2600..0x27BF) || (cp in 0x2B00..0x2BFF) || cp == 0xFE0F || cp == 0x200D

    /** Marks where the visible answer ends in the model's output (reason lines, follow-ups). */
    private val internal = Regex("^(c\\d+\\s*[:|\\-]|picks|followups|follow-ups|follow ups|follow:|showgoal|reasons?:)", RegexOption.IGNORE_CASE)

    fun sanitize(s: String): String {
        // Astrid never swears or says anything explicit: such a reply is replaced (CompanionSafety).
        if (CompanionSafety.isUnsafe(s)) return CompanionSafety.fallbackLine
        val lines = mutableListOf<String>()
        for (raw in s.split("\n")) {
            var l = raw
            if (l.trim().startsWith("#")) l = l.replace("#", "").trim()
            if (l.count { it == '|' } >= 2) continue
            if (l.trim().startsWith("```")) continue
            if (internal.containsMatchIn(l.trim())) break
            l = l.replace(Regex("^\\s*(text|answer)\\s*:\\s*", RegexOption.IGNORE_CASE), "")
            l = l.replace(Regex("\\s*\\[?\\bc\\d+\\b]?"), "")
            l = l.replace(Regex("https?://\\S+"), "")
            l = l.replace("!", ".")
            l = buildString { l.codePoints().forEach { if (!isEmoji(it)) appendCodePoint(it) } }
            l = unboldLong(l).replace("  ", " ")
            lines += l
        }
        return lines.joinToString("\n").replace("\n\n\n", "\n\n").trim()
    }
}

/** Answers that don't need the model (numbers always come from the app), and calm "not available" lines. */
object CompanionFallback {
    fun answer(q: String, c: CompanionContext): CompanionMessage? {
        val lower = q.lowercase().replace('’', '\'')
        val asksNumbers = listOf("goal", "my year", "this year", "how is my reading", "how's my reading", "how many books").any { lower.contains(it) }
        if (!asksNumbers || lower.contains("plan") || lower.contains("next book")) return null
        return CompanionMessage(CompanionMessage.Role.Companion, goalText(c), followUps = listOf("Open my stats", "Find my next book"), showGoal = true)
    }

    fun goalText(c: CompanionContext): String {
        val perMonth = c.perMonth.oneDecimal()
        if (c.goal > 0) {
            if (c.finishedThisYear >= c.goal) return "You’ve finished **${c.finishedThisYear} of your ${c.goal} books** this year. Your goal is reached. What a lovely year of stories."
            return "You’ve finished **${c.finishedThisYear} of your ${c.goal} books** so far this year, about **$perMonth a month**. At this gentle pace you’d finish around ${c.onPaceFor} this year. Take your time."
        }
        if (c.finishedThisYear == 0) return "Some months are for living, not reading. Your books will wait for you, and I’ll be here whenever you’re ready."
        return "You’ve finished **${c.finishedThisYear} books** so far this year, about **$perMonth a month**. What a lovely year of stories."
    }

    fun unavailable(a: Availability): CompanionMessage {
        val text = when (a) {
            Availability.Downloadable, Availability.Downloading ->
                "I’m still getting ready on your phone. Once the download has finished I can talk about books with you. Your goal and reading numbers work already."
            Availability.Unavailable ->
                "On this phone I can tell you how your reading year is going. Talking about books needs a phone with Gemini Nano, I’m sorry to say. Everything else in Quiet Reading works as usual."
            Availability.Checking, Availability.Available -> "I’m still getting ready. Would you ask me again in a moment?"
        }
        return CompanionMessage(CompanionMessage.Role.Companion, text, followUps = listOf("How is my reading goal going?"))
    }
}

/** Whether the on-device model (Gemini Nano via ML Kit GenAI) can answer on this phone. */
enum class Availability { Checking, Available, Downloadable, Downloading, Unavailable }
