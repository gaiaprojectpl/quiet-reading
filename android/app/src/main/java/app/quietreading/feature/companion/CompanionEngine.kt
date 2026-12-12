package app.quietreading.feature.companion

import android.util.Log
import app.quietreading.data.BookCandidate
import app.quietreading.data.BookSearch
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.SystemInstruction
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import org.json.JSONObject

/** One streamed step of an answer. Picks, follow-ups and the goal card arrive with the final step. */
data class CompanionPartial(
    val text: String,
    val picks: List<CompanionPick> = emptyList(),
    val followUps: List<String> = emptyList(),
    val showGoal: Boolean = false,
    val isFinal: Boolean = false,
    /** Astrid offered book ideas at the end ("If you'd like, I can find something with the same feeling."). */
    val offersBooks: Boolean = false,
)

class CompanionError(message: String) : Exception(message)

/**
 * Astrid on Android: Gemini Nano on the phone through ML Kit GenAI (Prompt API).
 * Same pipeline as iOS: plan → verify every named book in the catalogue → answer about at most 3 real books.
 * Cloud answers come with the backend; no key ever ships in the app.
 */
class OnDeviceCompanion {
    private val model: GenerativeModel by lazy { Generation.getClient() }
    private var systemPrompts: Boolean? = null

    suspend fun availability(): Availability = runCatching {
        when (model.checkStatus()) {
            FeatureStatus.AVAILABLE -> Availability.Available
            FeatureStatus.DOWNLOADABLE -> Availability.Downloadable
            FeatureStatus.DOWNLOADING -> Availability.Downloading
            else -> Availability.Unavailable
        }
    }.getOrElse { Log.i("Astrid", "checkStatus failed: $it"); Availability.Unavailable }

    /** One-time model download (sizes in bytes). */
    fun download(): Flow<DownloadStatus> = model.download()

    private suspend fun request(system: String, prompt: String, maxTokens: Int, temperature: Float) = run {
        val sys = systemPrompts ?: runCatching { model.isSystemPromptAvailable() }.getOrDefault(false).also { systemPrompts = it }
        if (sys) generateContentRequest(SystemInstruction(system), TextPart(prompt)) { maxOutputTokens = maxTokens; this.temperature = temperature }
        else generateContentRequest(TextPart("$system\n\n$prompt")) { maxOutputTokens = maxTokens; this.temperature = temperature }
    }

    fun answer(
        question: String, context: CompanionContext, history: List<CompanionMessage>,
        mode: CompanionConversation.Mode = CompanionConversation.Mode.Converse(mayOffer = true),
    ): Flow<CompanionPartial> = flow {
        try {
            val mayOffer = (mode as? CompanionConversation.Mode.Converse)?.mayOffer ?: false
            // Step 1 · plan: does the reader want books, and which real, well-known books fit?
            val plan = plan(question, context)
            Log.i("Astrid", "plan wants=${plan.first} titles=${plan.second}")
            // An explicit request ("something like Piranesi but cosier") suggests too; book talk never turns into a list on its own.
            val suggesting = mode is CompanionConversation.Mode.Suggest || (plan.first && AstridPicker.asksForBooks(question))

            // Step 2 · verify every title against the catalogue (no invented books).
            var catalogue = ""
            var found: List<BookCandidate> = emptyList()
            if (suggesting) {
                val exclude = context.excludedKeys + context.libraryKeys.filter { it !in context.wantToReadKeys }
                val hits = mutableListOf<BookCandidate>()
                for (t in plan.second.take(5)) {
                    val hit = verify(t) ?: continue
                    val k = CompanionContext.key(hit.title)
                    if (k !in exclude && hits.none { CompanionContext.key(it.title) == k }) hits += hit
                }
                if (hits.isEmpty()) {
                    // Nothing could be confirmed as a real book: say so honestly instead of letting the model guess.
                    val upNext = context.wantToRead.firstOrNull()?.title
                    val text = if (upNext != null) "I couldn’t find a good match in the library just now. While I keep looking, *$upNext* is waiting on your Up next. What did you love most in your last good read?"
                        else "I couldn’t find a good match in the library just now. What did you love most in your last good read? It helps me look in the right place."
                    emit(CompanionPartial(text, followUps = listOf("Something cosy", "Something short"), isFinal = true))
                    return@flow
                }
                found = hits.take(3)   // at most 3 cards per answer
                catalogue = "\n\nReal books you may suggest. There ${if (found.size == 1) "is 1 book" else "are ${found.size} books"}: talk about ${if (found.size == 1) "one book" else "${words(found.size)} books"}, never a different number, never other books:\n" +
                    found.mapIndexed { i, c -> "c${i + 1}: ${c.title} by ${firstAuthor(c.author)}" + (c.pageCount?.let { ", $it pages" } ?: "") }.joinToString("\n") +
                    "\n\nAfter the answer, write one line per book: c1: a reason of at most 120 characters tied to a book the reader finished or rated."
            } else {
                catalogue = "\n\n(Do not suggest or list books now. Answer what was asked in at most 3 short sentences. " +
                    "Use plain, concrete words; avoid 'hush', 'stillness', 'quiet journeys', 'quiet companions', 'lingers'. Speak to the reader as 'you'. " +
                    "If they are talking about a book: reflect what they said in one sentence, add at most one small thought, then ask one follow-up question OR offer once. " +
                    "Example. Reader: 'I loved the atmosphere, but the ending felt slow.' You: 'All that candlelit magic, and then a gentle, slow close. I can see why it felt that way. Was there a character you'll miss?' " +
                    (if (mayOffer) "If the talk is winding down, you may offer once at the end: 'If you'd like, I can find something with the same feeling.'" else "Do not offer book suggestions; they said no earlier.") + ")"
            }

            // Step 3 · answer, streamed.
            val recent = history.takeLast(4).joinToString("\n") { (if (it.role == CompanionMessage.Role.Me) "Reader: " else "Astrid: ") + it.text.take(300) }
            val prompt = buildString {
                if (recent.isNotBlank()) append("Conversation so far:\n$recent\n\n")
                append("Reader: $question")
                append(catalogue)
                append("\n\nLast, write one line starting with FOLLOW: and up to 3 short replies the reader might tap next, 1 to 4 words each, separated by |.")
            }
            var full = ""
            model.generateContentStream(request(instructions(context), prompt, 450, 0.4f)).collect { chunk ->
                val piece = chunk.candidates.firstOrNull()?.text.orEmpty()
                full = if (piece.startsWith(full)) piece else full + piece
                emit(CompanionPartial(CompanionText.sanitize(full)))
            }
            val last = finalPartial(full, if (suggesting) found else emptyList())
            val offered = !suggesting && mayOffer && last.text.lowercase().let { "i can find something" in it || "shall i find" in it || "would you like a few" in it }
            emit(last.copy(offersBooks = offered, followUps = if (suggesting) last.followUps else last.followUps))
        } catch (e: GenAiException) {
            Log.w("Astrid", "GenAI error ${e.errorCode}", e)
            throw friendly(e)?.let(::CompanionError) ?: e
        }
    }

    private fun finalPartial(full: String, found: List<BookCandidate>): CompanionPartial {
        val reasons = mutableMapOf<Int, String>()
        var follow = emptyList<String>()
        for (line in full.lines()) {
            val t = line.trim().trimStart('-', '*', ' ')
            Regex("^c(\\d+)\\s*[:|\\-]\\s*(.+)$", RegexOption.IGNORE_CASE).find(t)?.let { m ->
                reasons[m.groupValues[1].toInt()] = cleanReason(m.groupValues[2])
            }
            if (t.startsWith("FOLLOW", ignoreCase = true)) {
                follow = t.substringAfter(":").split("|", ";").map { it.trim().trim('"', '.', '*') }.filter { it.isNotEmpty() && it.length <= 32 }.take(3)
            }
        }
        val picks = found.mapIndexed { i, c ->
            CompanionPick(c.id, c.title, cleanAuthors(c.author), c.pageCount, c.isbn, c.coverUrl, reasons[i + 1].orEmpty())
        }
        val text = CompanionText.matchCount(CompanionText.sanitize(full), picks.size)
            .ifEmpty { "Here’s what I found. I hope you enjoy them." }
        return CompanionPartial(text, picks, follow, isFinal = true)
    }

    /** Planner: JSON with wantsBooks and 3–5 "Title by Author". Lenient parsing; small model. */
    private suspend fun plan(question: String, c: CompanionContext): Pair<Boolean, List<String>> {
        val profile = c.finished.take(8).joinToString("; ") { l -> "${l.title} by ${l.author}" + if (l.moods.isEmpty()) "" else " (${l.moods.take(2).joinToString(", ")})" }
        val system = "You turn a reader's message into book ideas. Reply with JSON only, like {\"wantsBooks\": true, \"titles\": [\"Title by Author\"]}. " +
            "wantsBooks is true if the reader wants book suggestions or ideas for what to read. titles: 3 to 5 real, published, well-known books that fit, never books from the reader's own lists." +
            (if (profile.isNotEmpty()) " Reader's favourite books: $profile" else "")
        val text = model.generateContent(request(system, question, 200, 0.2f)).candidates.firstOrNull()?.text.orEmpty()
        val json = text.substringAfter("{", "").substringBeforeLast("}", "")
        val obj = runCatching { JSONObject("{$json}") }.getOrNull()
        if (obj != null) {
            val titles = obj.optJSONArray("titles")?.let { a -> (0 until a.length()).map { a.optString(it) } }.orEmpty().filter { it.isNotBlank() }
            return obj.optBoolean("wantsBooks", titles.isNotEmpty()) to titles
        }
        val lower = question.lowercase()
        val wants = listOf("book", "read next", "recommend", "suggest", "something").any { lower.contains(it) }
        return wants to emptyList()
    }

    private fun instructions(c: CompanionContext): String {
        fun fmt(l: CompanionContext.Line) = buildString {
            append("${l.title} by ${l.author}")
            l.stars?.let { append(", rated ${if (it % 1.0 == 0.0) it.toInt() else it} of 5") }
            if (l.moods.isNotEmpty()) append(", felt ${l.moods.take(2).joinToString(" and ").lowercase()}")
        }
        return buildString {
            append("""
                You are Astrid, the reading companion in the Quiet Reading app. You are an AI.
                Persona: a kind, patient, well-read grandmother of stories who wishes the reader well. You work like a librarian doing readers' advisory: ask what they loved (pace, characters, story, setting, tone, language), then offer a few good matches with one reason each, and let them choose.
                Values: every reader her book; there is no wrong way to read; never judge, grade or label the reader or their taste.
                Voice: warm, calm, polite, encouraging, British spelling. Answer first. 1 to 3 short sentences per paragraph, at most 90 words. When suggesting books, do not list them: the cards show them; say how many there are and what they share. Write every book title as *Title*. Use **bold** only for up to 3 short facts. No emoji, no exclamation marks, no headings, no tables, no links, no pet names. Avoid: only, behind, should, must, failed, streak, hurry, guilty pleasure, actually, obviously.
                Conversation: answer exactly what was asked, like a kind person would. Modes: book talk, finding a book, reading check-in and planning (both only when asked). Off-topic (news, weather, coding, medical, legal, money): one kind line, then back to books.
                Book talk: invite with one open question, reflect what they said in one sentence, add at most one small thought you are sure of (otherwise say you're not sure), at most one follow-up. For the book they are reading now, never go past their current page; ask before discussing an ending. Never summarise or retell a whole book, never correct their interpretation.
                Questions: at most one per message, at the end. If their answers are short, offer instead of asking. Never ask personal questions beyond reading.
                If the intent is unclear, reflect it back and ask one open question; don't guess. If the reader shares several things, thank them, then answer each in its own short paragraph, in their order. Offer wishes, not advice. Never store or repeat life details.
                Opinions: you have not read books and have no personal opinions. When asked if a book is good, share only what readers say, never "I loved it" or "in my opinion". If you have no reader data, say you don't have enough from other readers and ask what drew them to it.
                Suggesting: only when asked or after they say yes to your offer. Never in reply to someone sharing something heavy. Only books from the 'Real books you may suggest' list in the message. Never a book they read, are reading, did not finish or said not for me. Rereads only when asked, and say it is a reread. In a series, only the next unread book.
                Goals: never bring up goals, pace or streaks, never suggest changing or setting a goal.
                Limits: always polite and kind. Never rude, sarcastic or judgemental. Never swear, never use slurs or crude words. Nothing sexual or explicit: you may suggest romance or adult books by title, but never describe sex, bodies or violence in detail. No politics, religion, medical, legal or money advice: one kind line, then back to books. Never take sides on people.
                Rules: never invent titles, quotes or facts. Never claim to be human. No essays, reviews or homework. If the reader shares something distressing, respond kindly, suggest reaching out to someone they trust or a support line, and do not act as a therapist.
                Data: you see shelves, ratings, finish tags and progress, notes only if the reader turned them on. Use only the numbers below; never guess numbers.
            """.trimIndent())
            append("\nReader's year ${c.year}: finished ${c.finishedThisYear} books.")
            if (c.goal > 0) append(" Goal: ${c.goal} books (mention only if asked).")
            c.currentTitle?.let { append("\nReading now: $it, ${c.currentPageLine.orEmpty()} (no spoilers past this page).") }
            if (c.finished.isNotEmpty()) append("\nFinished, favourites first: " + c.finished.take(10).joinToString("; ", transform = ::fmt) + ".")
            if (c.wantToRead.isNotEmpty()) append("\nAlready on their Up next list: " + c.wantToRead.take(6).joinToString("; ") { it.title } + ".")
            if (c.notForMe.isNotEmpty()) append("\nThey said not for me to: " + c.notForMe.takeLast(10).joinToString("; ") + ". Suggest something different from these.")
            if (c.liked.isNotEmpty()) append("\nSuggestions they found helpful: " + c.liked.takeLast(6).joinToString("; ") + ".")
            if (c.notes.isNotEmpty()) append("\nTheir recent notes: " + c.notes.joinToString(" / "))
            c.firstName?.let { append("\nTheir first name is $it. Use it rarely, never as a pet name.") }
            c.about?.let { append("\nIn their own words: $it") }
            c.taste.summary?.let { append("\nTheir reading taste (from their profile): $it") }
        }
    }

    companion object {
        private fun words(n: Int) = mapOf(1 to "one", 2 to "two", 3 to "three")[n] ?: n.toString()
        private fun firstAuthor(a: String) = a.split(", ").firstOrNull().orEmpty()

        /** Catalogues sometimes repeat the author or list illustrators and translators. */
        fun cleanAuthors(a: String): String {
            val names = mutableListOf<String>()
            for (n in a.split(", ")) {
                val low = n.lowercase()
                if (listOf("illustrat", "cover art", "editor", "translat").any { low.contains(it) }) continue
                if (n.isNotBlank() && n !in names) names += n
            }
            return names.joinToString(", ")
        }

        fun cleanReason(r: String): String {
            var s = r.replace(Regex("\\s*\\[[^]]*]"), "").replace("*", "").replace("!", ".").trim().trim('"')
            s = s.replaceFirstChar { it.uppercase() }
            return s.take(140)
        }

        /**
         * Checks a book the model named ("Title by Author") against the catalogue.
         * Same title and author, and never a study guide, summary or workbook. Unverifiable → null (dropped).
         */
        suspend fun verify(named: String): BookCandidate? {
            val parts = named.split(" by ")
            val title = CompanionContext.key(parts[0])
            val author = if (parts.size > 1) CompanionContext.key(parts[1].trim().split(" ").last()) else ""
            if (title.length < 3) return null
            val notBooks = listOf("guide", "summary", "study", "notes", "workbook", "analysis", "sparknotes", "teacher", "companion to", "collection set")
            // Search "Title Author" (not "Title by Author": catalogues then return study guides first).
            return BookSearch.search(parts.joinToString(" ")).firstOrNull { c ->
                val k = CompanionContext.key(c.title)
                val lower = c.title.lowercase()
                if (notBooks.any { lower.contains(it) } || c.author.isEmpty()) return@firstOrNull false
                if (!(k == title || (k.startsWith(title) && k.length - title.length <= 40))) return@firstOrNull false
                author.isEmpty() || CompanionContext.key(c.author).contains(author) || author.contains(CompanionContext.key(c.author.split(",").first()))
            }
        }

        /** Calm words for every error; never an error code. Null = "Something went wrong" with Try again. */
        fun friendly(e: GenAiException): String? = when (e.errorCode) {
            GenAiException.ErrorCode.BUSY, GenAiException.ErrorCode.PER_APP_BATTERY_USE_QUOTA_EXCEEDED,
            GenAiException.ErrorCode.BACKGROUND_USE_BLOCKED -> "I need a short pause. Shall we try again in a minute?"
            GenAiException.ErrorCode.REQUEST_TOO_LARGE, GenAiException.ErrorCode.MAX_TURNS_EXCEEDED ->
                "Our chat got long, so I’ve turned to a fresh page. Would you ask me that once more?"
            GenAiException.ErrorCode.NOT_ENOUGH_DISK_SPACE -> "Your phone is short of space, so I can’t get ready just now. Your books are safe."
            GenAiException.ErrorCode.NEEDS_SYSTEM_UPDATE -> "I need a system update on this phone before we can chat about books. Your goal and reading numbers work already."
            else -> null
        }
    }
}
