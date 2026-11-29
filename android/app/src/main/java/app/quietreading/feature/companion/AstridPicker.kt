package app.quietreading.feature.companion

import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import java.text.DecimalFormat
import kotlin.math.abs
import kotlin.math.min

/**
 * Persona v0.3 · Conversation design (same as iOS `CompanionConversation`): answer what was asked, the way a
 * kind person would. Greetings, "who are you", thanks, goodbye and goal questions get short, natural answers
 * here (no model, no book cards). Book suggestions only when the reader asks or says yes to an offer.
 */
object CompanionConversation {
    sealed interface Intent {
        data object Greeting : Intent; data object WhoAreYou : Intent; data object WhatCanYouDo : Intent
        data object AreYouReal : Intent; data object HowDoYouKnow : Intent; data object Thanks : Intent; data object Goodbye : Intent
        data object Goal : Intent; data object ChangeGoal : Intent; data object ReadMore : Intent
        data object VagueRequest : Intent; data object Yes : Intent; data object No : Intent
        data class Finished(val title: String) : Intent
        data class PutDown(val title: String?) : Intent
        data object Other : Intent
    }

    fun classify(question: String): Intent {
        val cleaned = question.lowercase().replace('’', '\'').map { if (it.isLetterOrDigit() || it == '\'' || it == ' ') it else ' ' }.joinToString("")
        val q = " " + cleaned.trim().replace(Regex("\\s+"), " ") + " "
        fun has(vararg w: String) = w.any { q.contains(" $it ") }
        val short = q.trim().split(" ").size <= 4
        return when {
            has("change my goal", "change the goal", "lower my goal", "raise my goal", "set a goal", "set my goal", "new goal", "edit my goal") -> Intent.ChangeGoal
            has("should i read more", "am i reading enough", "do i read enough", "read more books") -> Intent.ReadMore
            has("goal", "my year", "this year", "how is my reading", "how's my reading", "how many books") && !has("plan", "next book") -> Intent.Goal
            has("who are you", "what are you", "what's your name", "what is your name", "tell me about yourself", "introduce yourself") -> Intent.WhoAreYou
            has("what can you do", "how can you help", "what do you do", "what are you for") -> Intent.WhatCanYouDo
            has("are you real", "are you a real", "are you human", "are you a person", "are you an ai", "are you a bot", "are you a robot") -> Intent.AreYouReal
            has("how do you know what i like", "what can you see", "what do you see", "how do you know me", "what do you know about me") -> Intent.HowDoYouKnow
            short && has("thanks", "thank you", "thank u", "ta", "cheers", "much appreciated") -> Intent.Thanks
            short && has("bye", "goodbye", "good bye", "good night", "goodnight", "see you", "see ya") -> Intent.Goodbye
            short && has("hi", "hello", "hey", "hiya", "good morning", "good afternoon", "good evening", "morning") -> Intent.Greeting
            short && has("yes", "yes please", "sure", "ok", "okay", "please", "go on", "yeah", "yep", "why not", "i'd like that", "sounds good") -> Intent.Yes
            short && has("no", "no thanks", "no thank you", "not now", "maybe later", "nope", "i'm fine", "im fine") -> Intent.No
            isVague(q) -> Intent.VagueRequest
            else -> bookAfter(question, listOf("i just finished ", "i've just finished ", "i finished ", "just finished "))?.let { Intent.Finished(it) }
                ?: if (has("gave up on", "didn't finish", "did not finish", "put down", "stopped reading", "couldn't finish", "dnf"))
                    Intent.PutDown(bookAfter(question, listOf("i gave up on ", "gave up on ", "i didn't finish ", "i stopped reading ", "i put down ")))
                else Intent.Other
        }
    }

    /** The book named after a phrase ("I just finished *The Night Circus*."), trimmed; null when it isn't a title. */
    private fun bookAfter(question: String, phrases: List<String>): String? {
        val lower = question.lowercase().replace('’', '\'')
        val phrase = phrases.firstOrNull { lower.startsWith(it) || lower.contains(". $it") } ?: return null
        val at = lower.indexOf(phrase).takeIf { it >= 0 } ?: return null
        var t = question.substring(at + phrase.length).trim()
        t.indexOfFirst { it in ".!?,;" }.takeIf { it >= 0 }?.let { t = t.substring(0, it) }
        t = t.replace("*", "").trim()
        val n = t.split(" ").filter { it.isNotEmpty() }.size
        if (n !in 1..12 || t.lowercase() in listOf("it", "the book", "my book", "reading", "a book")) return null
        return t
    }

    /** "Recommend something" with no mood, pace, length, genre or "like X" to go on. */
    private fun isVague(q: String): Boolean {
        val asks = listOf("recommend", "suggest", "what should i read", "what to read", "find my next book", "my next book",
            "next read", "what next", "what's next", "any ideas", "something to read", "a book for me")
        if (asks.none { q.contains(it) }) return false
        val specifics = listOf("like", "cosy", "cozy", "short", "long", "quick", "slow", "funny", "sad", "dark", "light", "romance",
            "fantasy", "mystery", "crime", "thriller", "classic", "poetry", "history", "historical", "non fiction",
            "nonfiction", "memoir", "holiday", "beach", "winter", "autumn", "summer", "under", "pages", "series",
            "author", "by ", "about", "set in", "tired", "comfort", "gentle", "adventure", "horror", "science", "sci fi")
        return specifics.none { q.contains(it) }
    }

    /** Short, natural answers that need no model. null = let the picker or the model answer. */
    fun reply(intent: Intent, c: CompanionContext, includeNotes: Boolean): CompanionMessage? {
        fun say(text: String, follow: List<String> = emptyList(), goal: Boolean = false, offers: Boolean = false, asked: Boolean = false) =
            CompanionMessage(CompanionMessage.Role.Companion, text, followUps = follow, showGoal = goal, offersBooks = offers, askedPreference = asked)
        return when (intent) {
            Intent.Greeting -> c.currentTitle?.let { say("Hello. How is *$it* going?") }
                ?: say("Hello. Are you in the mood for something new, or would you like to talk about a book?", listOf("Something new", "Talk about a book"))
            Intent.WhoAreYou -> say("I’m Astrid, your reading companion. I’m here to help you discover books from around the world, and to chat about the ones you’re reading. I’m an AI, so I only know what’s on your shelves.")
            Intent.WhatCanYouDo -> say("I can help you find your next book, chat about what you’re reading, and tell you a little about your reading when you’re curious. What would you like to start with?",
                listOf("Find my next book", "Talk about a book"))
            Intent.AreYouReal -> say("No, I’m an AI, a reading companion inside Quiet Reading. But I do love talking about books.")
            Intent.HowDoYouKnow -> say("I look at your shelves, your ratings and the tags you add when you finish a book. " +
                if (includeNotes) "You’ve also let me read your notes. I can’t see anything else." else "I can’t see anything else, and your notes only if you turn them on in Settings.")
            Intent.Thanks -> say("You’re very welcome. Happy reading.")
            Intent.Goodbye -> say("Happy reading. I hope it’s a good one.")
            Intent.Goal -> say(CompanionFallback.goalText(c), listOf("Open my stats"), goal = c.goal > 0 || c.finishedThisYear > 0)
            Intent.ChangeGoal -> say("I can’t change goals for you yet, but you can do it in Stats › Goal whenever you like.", listOf("Open my stats"))
            Intent.ReadMore -> say("There’s no right amount. Whatever you read, it’s yours. Would you like a short book for a quiet evening?", offers = true)
            Intent.VagueRequest -> say("Gladly. Are you in the mood for something cosy, or something with a bit more adventure?",
                listOf("Something cosy", "More adventure", "Something short"), asked = true)
            Intent.No -> say("Of course. I’m here whenever you’d like.")
            is Intent.Finished -> say("You finished *${intent.title}*. How did it leave you feeling?")
            is Intent.PutDown -> say("Not every book is for every reader, and that’s perfectly fine. Would you like something quite different?", offers = true)
            Intent.Yes, Intent.Other -> null
        }
    }

    /** The reader asked for a reread ("something comforting to reread", "a book I loved"). */
    fun asksReread(q: String) = listOf("reread", "re-read", "read again", "a book i loved", "one of my favourites", "one of my favorites").any { q.lowercase().contains(it) }
}

/**
 * Persona v0.3 suggestions without relying on the small model's memory of titles (same as iOS `AstridPicker`):
 * request words + the reader's favourites → Astrid's shelf → up to 3 real books, Want to read first,
 * nothing read / reading / put down / "Not for me". Works on every phone (no Gemini Nano needed).
 */
object AstridPicker {
    data class Request(
        val tags: Set<String>,
        val likeTitle: String? = null,
        /** The main genres of the "like" book: every pick must share one. */
        val likeCore: Set<String> = emptySet(),
        val holiday: Boolean = false,
        val short: Boolean = false,
        /** Titles already suggested in this conversation (for "more like these"). */
        val shown: Set<String> = emptySet(),
    )

    /** Does this message ask for books? ("recommend", "something like…", "in the mood for", "what next"…) */
    fun asksForBooks(q: String): Boolean {
        val l = q.lowercase()
        return listOf("recommend", "suggest", "something like", "books like", "a book like", "in the mood for", "looking for",
            "what should i read", "what to read", "next book", "next read", "what next", "find me", "find my",
            "any ideas", "something cosy", "something cozy", "something short", "something funny", "something light",
            "something new", "a short", "a cosy", "a cozy", "for my holiday", "for the holiday", "more like these",
            "something different", "something shorter", "more adventure", "more like", "give me", "i want a book",
            "i'd like a book", "read next", "plan reads").any { l.contains(it) }
    }

    fun request(question: String, previous: Request?): Request {
        val l = question.lowercase()
        val tags = AstridLibrary.tags(l).toMutableSet()
        var like: String? = null
        val at = l.indexOf("like ")
        if (at >= 0) {
            var rest = question.substring(at + 5)
            for (stop in listOf(" but", ",", ".", "?", " only", " just", " and ")) rest.lowercase().indexOf(stop).takeIf { it >= 0 }?.let { rest = rest.substring(0, it) }
            rest = rest.replace("*", "").trim()
            if (rest.split(" ").size <= 8 && rest.lowercase() !in listOf("these", "this", "that", "it")) like = rest
        }
        var core = emptySet<String>()
        like?.let { AstridLibrary.entry(it) }?.let { e -> tags += e.tags - "quick"; core = e.core }
        if ("cosier" in l || "cozier" in l) tags += "cosy"
        if ("shorter" in l) tags += "quick"
        if (previous != null && listOf("more like these", "shorter", "something different", "more adventure").any { it in l }) {
            val different = "something different" in l
            val t = (if (different) emptySet() else previous.tags).toMutableSet()
            if ("more adventure" in l) t += "adventure"
            tags += t
            return Request(if (different) tags - previous.tags else tags, previous.likeTitle, short = "quick" in tags || previous.short, shown = previous.shown)
        }
        val holiday = listOf("holiday", "trip", "beach", "vacation", "travel").any { it in l }
        return Request(tags, like, core, holiday, "quick" in tags)
    }

    private fun tagsOf(line: CompanionContext.Line): Set<String> =
        line.moods.flatMap { AstridLibrary.moodTags[it.lowercase()].orEmpty() }.toSet() + (AstridLibrary.entry(line.title)?.tags ?: emptySet())

    /** The reader's taste: tags of books they rated 4+ (their finish moods + the shelf's tags for that book). */
    private fun taste(c: CompanionContext): Map<String, Int> {
        val t = mutableMapOf<String, Int>()
        c.finished.filter { (it.stars ?: 4.0) >= 4 }.forEach { line -> tagsOf(line).forEach { t[it] = (t[it] ?: 0) + 1 } }
        return t
    }

    /** Builds the answer, or null when nothing on the shelf fits (the model takes over when there is one). */
    suspend fun suggest(question: String, c: CompanionContext, request: Request, rereads: Boolean): Pair<CompanionMessage, Request>? {
        val exclude = (if (rereads) c.notForMe.map(CompanionContext::key).toSet() else c.excludedKeys) +
            request.shown.map(CompanionContext::key) + listOfNotNull(request.likeTitle?.let(CompanionContext::key))
        val taste = taste(c)
        val wants = request.tags - "quick"
        // "Something like X" where X isn't on Astrid's shelf: the model knows more books, let it try.
        if (request.likeTitle != null && wants.isEmpty()) return null

        val scored = AstridLibrary.all.filter { CompanionContext.key(it.title) !in exclude }.mapNotNull { e ->
            if (request.short && !e.short) return@mapNotNull null
            val req = (e.tags intersect wants).size.toDouble()
            if (wants.isNotEmpty() && req == 0.0) return@mapNotNull null
            if (request.likeCore.isNotEmpty() && (e.tags intersect request.likeCore).isEmpty()) return@mapNotNull null
            val tasteScore = e.tags.sumOf { min(taste[it] ?: 0, 3).toDouble() } / 3
            // On Want to read: the reader chose it once, so it rises (persona: show it first).
            val onList = if (CompanionContext.key(e.title) in c.wantToReadKeys) 2.0 else 0.0
            e to req * 3 + tasteScore + onList
        }.sortedByDescending { it.second }
        // One book per author.
        val picks = mutableListOf<AstridLibrary.Entry>()
        for ((e, _) in scored) if (picks.size < 5 && picks.none { it.author == e.author }) picks += e
        if (picks.isEmpty()) return null

        // Catalogue check (cover, pages, ISBN) in parallel.
        val checked = coroutineScope { picks.map { e -> async { e to OnDeviceCompanion.verify("${e.title} by ${e.author}") } }.awaitAll() }
        var kept = checked.filter { (_, hit) -> !request.short || (hit?.pageCount ?: 0) <= 360 }
            .sortedByDescending { (e, _) -> CompanionContext.key(e.title) in c.wantToReadKeys }.take(3)
        if (kept.isEmpty()) return null

        val favourites = c.finished.filter { (it.stars ?: 0.0) >= 4 }
        fun connection(e: AstridLibrary.Entry): String {
            val best = favourites.map { f -> f to (tagsOf(f) intersect e.tags) - setOf("quick", "classic") }
                .filter { it.second.isNotEmpty() && CompanionContext.key(it.first.title) != CompanionContext.key(e.title) }
                .maxByOrNull { it.second.size } ?: return ""
            val words = best.second.sorted().take(2).mapNotNull { AstridLibrary.tagWords[it] }.joinToString(" and ")
            val stars = best.first.stars?.let { " (you gave it ${DecimalFormat("0.#").format(it)} stars)" }.orEmpty()
            return " " + words.replaceFirstChar { it.uppercase() } + ", like ${best.first.title}$stars."
        }
        val out = kept.map { (e, hit) ->
            CompanionPick(
                id = hit?.id ?: "shelf:${CompanionContext.key(e.title)}", title = e.title, author = e.author,
                pageCount = hit?.pageCount, isbn = hit?.isbn, coverUrl = hit?.coverUrl, reason = e.hook + connection(e),
                onWantToRead = CompanionContext.key(e.title) in c.wantToReadKeys,
            )
        }

        // Lead (persona: "Here are **two cosy reads** you haven't read yet.").
        val n = out.size
        val number = mapOf(1 to "one", 2 to "two", 3 to "three")[n] ?: "$n"
        val descriptor = when {
            request.likeTitle != null -> if (n == 1) "book like *${request.likeTitle}*" else "books like *${request.likeTitle}*"
            request.holiday -> if (n == 1) "holiday read" else "holiday reads"
            else -> {
                val word = wants.sortedByDescending { taste[it] ?: 0 }.firstNotNullOfOrNull { AstridLibrary.tagWords[it] }
                val shortWord = if (request.short) "short " else ""
                (word?.let { "$shortWord$it " } ?: shortWord) + if (n == 1) "read" else "reads"
            }
        }
        var text = if (n == 1) "Here’s **$number $descriptor** you haven’t read yet." else "Here are **$number $descriptor** you haven’t read yet."
        if (out.first().onWantToRead) text += if (n == 1) " It’s already on your Want to read list." else " The first is already on your Want to read list."

        // One follow-up question tied to a past book (persona), varied.
        val fav = favourites.firstOrNull()
        val questions = if (fav == null) listOf("Would you like something shorter, or something with a little more adventure?") else {
            val feel = (tagsOf(fav) - setOf("quick", "classic")).sorted().firstOrNull()?.let { AstridLibrary.tagWords[it] } ?: "special"
            listOf(
                "Did you enjoy how $feel *${fav.title}* was, or would you like something a little different this time?",
                "What did you love most about *${fav.title}*? It helps me find the next one.",
                "Would you like more with the feeling of *${fav.title}*, or something new for a change?",
            )
        }
        text += "\n\n" + questions[abs(question.hashCode()) % questions.size]
        val message = CompanionMessage(CompanionMessage.Role.Companion, text, picks = out,
            followUps = listOf("More like these", "Something shorter", "Something different"))
        return message to request.copy(shown = request.shown + out.map { it.title })
    }
}
