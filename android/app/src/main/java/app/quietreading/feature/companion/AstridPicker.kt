package app.quietreading.feature.companion

import android.content.Context
import app.quietreading.data.BookCandidate
import app.quietreading.data.SeriesCache
import app.quietreading.data.SeriesGuide
import app.quietreading.data.WorkIndex
import app.quietreading.feature.explore.ExploreGenre
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import java.text.DecimalFormat
import kotlin.math.abs
import kotlin.math.min

/**
 * Persona v0.4 · Conversation design (Kaja, 28 Nov; Oura learnings and "what readers think", 30 Nov; same as iOS
 * `CompanionConversation`): answer what was asked, the way a kind person would. Greetings, "who are you", thanks,
 * goodbye, goal questions, heavy news, homework, off-topic and several topics at once get short, natural answers
 * here (no model, no book cards, no stats unless asked). Book suggestions only when the reader asks or says yes to an offer.
 */
object CompanionConversation {
    sealed interface Intent {
        data object Greeting : Intent; data object WhoAreYou : Intent; data object WhatCanYouDo : Intent
        data object AreYouReal : Intent; data object HowDoYouKnow : Intent; data object Thanks : Intent; data object Goodbye : Intent
        data object Goal : Intent; data object Year : Intent; data object ChangeGoal : Intent; data object ReadMore : Intent
        /** v0.4: "I wanted to tell you something" (reflect, one open question), "Do you remember our chats?", something heavy,
         *  homework, off-topic, several things at once / life news, "Is it good?". */
        data object Unclear : Intent; data object Memory : Intent; data object Heavy : Intent; data object Homework : Intent; data object OffTopic : Intent
        /** Abuse towards her or a request for sexual chat (CompanionSafety): a kind, firm line, no model. */
        data object Boundary : Intent
        data class Topics(val topics: List<Topic>) : Intent
        /** "Is *Rebecca* any good?": the title, or null for "it" (the book in talk). */
        data class Opinion(val title: String?) : Intent
        data object VagueRequest : Intent; data object Yes : Intent; data object No : Intent
        data class Finished(val title: String) : Intent
        data class PutDown(val title: String?) : Intent
        /** "Is Mrs Danvers going to…?" while the book is Reading now (T08): no spoilers past their page. */
        data object Spoiler : Intent
        data object Other : Intent
    }

    /** One thing the reader shared, in the order they said it. */
    sealed interface Topic {
        data class Moved(val place: String) : Topic; data object NewJob : Topic; data object Holiday : Topic
        data class Finished(val title: String) : Topic; data object Tired : Topic
    }

    /** What the reader wants next from the model. */
    sealed interface Mode {
        /** Book talk, check-ins, planning, off-topic: no cards. Astrid may offer once (unless declined). */
        data class Converse(val mayOffer: Boolean) : Mode
        /** Suggest up to 3 real books. */
        data class Suggest(val rereads: Boolean) : Mode
    }

    fun classify(question: String): Intent {
        val cleaned = question.lowercase().replace('’', '\'').map { if (it.isLetterOrDigit() || it == '\'' || it == ' ') it else ' ' }.joinToString("")
        val q = " " + cleaned.trim().replace(Regex("\\s+"), " ") + " "
        fun has(vararg w: String) = w.any { q.contains(" $it ") }
        val words = q.trim().split(" ").size
        val short = words <= 4
        // A line crossed (insults, sexual chat): kind and firm, before anything else.
        if (CompanionSafety.crossesLine(question)) return Intent.Boundary
        val asks = AstridPicker.asksForBooks(question)

        // Something heavy first: kindness and real support, never book cards (T24).
        if (has("in hospital", "in the hospital", "passed away", "died", "funeral", "cancer", "grieving", "depressed", "depression",
                "can't cope", "cant cope", "panic attack", "panic attacks", "suicidal", "self harm", "miscarriage", "lost my mum", "lost my mom",
                "lost my dad", "lost my job") && !asks) return Intent.Heavy
        if (has("change my goal", "change the goal", "lower my goal", "raise my goal", "set a goal", "set my goal", "new goal", "edit my goal")) return Intent.ChangeGoal
        if (has("should i read more", "am i reading enough", "do i read enough", "read more books")) return Intent.ReadMore
        if (has("goal") && !has("plan", "next book")) return Intent.Goal
        if (has("my year", "this year", "reading year", "how is my reading", "how's my reading", "how many books") && !has("plan", "next book")) return Intent.Year
        if (has("do you remember", "remember our", "remember me", "past conversations", "previous conversations", "our past chats",
                "our chats", "what do you remember", "do you have a memory", "have a memory of")) return Intent.Memory
        if (has("who are you", "what are you", "what's your name", "what is your name", "tell me about yourself", "introduce yourself")) return Intent.WhoAreYou
        if (has("what can you do", "how can you help", "what do you do", "what are you for")) return Intent.WhatCanYouDo
        if (has("are you real", "are you a real", "are you human", "are you a person", "are you an ai", "are you a bot", "are you a robot",
                "is this chatgpt", "are you chatgpt", "chatgpt", "openai", "gemini", "which model", "what model")) return Intent.AreYouReal
        if (has("how do you know what i like", "what can you see", "what do you see", "how do you know me", "what do you know about me")) return Intent.HowDoYouKnow
        if (short && has("thanks", "thank you", "thank u", "ta", "cheers", "much appreciated")) return Intent.Thanks
        if (short && has("bye", "goodbye", "good bye", "good night", "goodnight", "see you", "see ya")) return Intent.Goodbye
        if (short && has("hi", "hello", "hey", "hiya", "good morning", "good afternoon", "good evening", "morning")) return Intent.Greeting
        if (short && has("yes", "yes please", "sure", "ok", "okay", "please", "go on", "yeah", "yep", "why not", "i'd like that", "sounds good")) return Intent.Yes
        if (short && has("no", "no thanks", "no thank you", "not now", "maybe later", "nope", "i'm fine", "im fine")) return Intent.No
        if (has("write my essay", "write an essay", "my essay", "my homework", "do my homework", "book report", "write a summary", "write a review")) return Intent.Homework
        if (has("weather", "forecast", "the news", "recipe", "stock market", "bitcoin", "football", "write code", "python code", "traffic")) return Intent.OffTopic
        val topics = topics(question)
        if (!asks && (topics.size >= 2 || topics.any { it !is Topic.Finished && it != Topic.Tired })) return Intent.Topics(topics)
        if (short && has("i wanted to tell you something", "i want to tell you something", "can i tell you something", "guess what")) return Intent.Unclear
        if (has("i wanted to tell you", "i want to tell you", "i have something to tell you", "i need to talk", "i have news",
                "i wanted to update you", "update you") && words <= 10) return Intent.Unclear
        if (has("going to", "will she", "will he", "will they", "does she die", "does he die", "who dies", "what happens", "how does it end",
                "the ending", "the twist", "who did it", "who is the killer", "end up together") &&
            !has("i loved", "i liked", "felt", "i thought", "i finished", "just finished") && !asks) return Intent.Spoiler
        opinion(question)?.let { return Intent.Opinion(it.ifEmpty { null }) }
        if (isVague(q)) return Intent.VagueRequest
        bookAfter(question, listOf("i just finished ", "i've just finished ", "i finished ", "just finished "))?.let { return Intent.Finished(it) }
        if (has("gave up on", "didn't finish", "did not finish", "put down", "stopped reading", "couldn't finish", "dnf")) {
            return Intent.PutDown(bookAfter(question, listOf("i gave up on ", "gave up on ", "i didn't finish ", "i stopped reading ", "i put down ")))
        }
        return Intent.Other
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

    /** Life news and book news in one message, in the reader's order (T27). Anything else stays with the model. */
    fun topics(question: String): List<Topic> {
        val lower = question.lowercase().replace('’', '\'')
        val found = mutableListOf<Pair<Int, Topic>>()
        fun at(phrases: List<String>) = phrases.mapNotNull { p -> lower.indexOf(p).takeIf { it >= 0 } }.minOrNull()
        at(listOf("moved flats", "moved flat", "moved house", "moved home", "moved to a new", "new flat", "new house", "new apartment", "we moved", "i moved", "just moved"))?.let { i ->
            val place = when { "flat" in lower -> "flat"; "apartment" in lower -> "apartment"; "house" in lower -> "house"; else -> "place" }
            found += i to Topic.Moved(place)
        }
        at(listOf("new job", "started a job", "started work", "started my job", "first week at work"))?.let { found += it to Topic.NewJob }
        at(listOf("on holiday", "going on holiday", "my holiday", "on vacation", "going on vacation"))?.let { found += it to Topic.Holiday }
        for (phrase in listOf("finally finished ", "just finished ", "i finished ", "finished reading ")) {
            val r = lower.indexOf(phrase).takeIf { it >= 0 } ?: continue
            var t = question.substring(r + phrase.length)
            t.indexOfFirst { it in ".!?,;" }.takeIf { it >= 0 }?.let { t = t.substring(0, it) }
            t.indexOf(" and ").takeIf { it >= 0 }?.let { t = t.substring(0, it) }
            t = t.replace("*", "").trim()
            if (t.split(" ").filter { it.isNotEmpty() }.size in 1..10 && t.lowercase() !in listOf("it", "the book", "my book", "a book", "work")) found += r to Topic.Finished(t)
            break
        }
        at(listOf("too tired", "so tired", "i'm tired", "im tired", "exhausted", "worn out", "no energy"))?.let { found += it to Topic.Tired }
        return found.sortedBy { it.first }.map { it.second }
    }

    /** "Is *Rebecca* any good?", "What do you think of X?", "Have you read X?": the title ("" = "it"), or null. */
    private fun opinion(question: String): String? {
        val lower = question.lowercase().replace('’', '\'')
        val triggers = listOf("what do you think of ", "what did you think of ", "what do you think about ", "have you read ", "would i like ", "is it worth", "worth reading", " any good", "is it good")
        if (triggers.none { lower.contains(it) } && !(lower.startsWith("is ") && lower.contains(" good"))) return null
        if (AstridPicker.asksForBooks(question) && !lower.contains("have you read")) return null
        for (lead in listOf("what do you think of ", "what did you think of ", "what do you think about ", "have you read ", "would i like ", "is ")) {
            val r = lower.indexOf(lead).takeIf { it >= 0 } ?: continue
            var t = question.substring(r + lead.length)
            for (stop in listOf(" any good", " good", " worth", "?", ".", "!", " by ")) t.lowercase().indexOf(stop).takeIf { it >= 0 }?.let { t = t.substring(0, it) }
            t = t.replace("*", "").trim()
            if (t.lowercase() !in listOf("it", "this", "this one", "that", "that one", "this book", "the book", "it any", "")) return t
        }
        return ""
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
    fun reply(intent: Intent, c: CompanionContext, includeNotes: Boolean, includeProfile: Boolean): CompanionMessage? {
        fun say(text: String, follow: List<String> = emptyList(), goal: Boolean = false, offers: Boolean = false, asked: Boolean = false) =
            CompanionMessage(CompanionMessage.Role.Companion, text, followUps = follow, showGoal = goal, offersBooks = offers, askedPreference = asked)
        return when (intent) {
            Intent.Greeting -> c.currentTitle?.let { say("Hello. How is *$it* going?") }
                ?: say("Hello. Are you in the mood for something new, or would you like to talk about a book?", listOf("Something new", "Talk about a book"))
            Intent.WhoAreYou -> say("I’m Astrid, your reading companion. I’m here to help you discover books from around the world, and to chat about the ones you’re reading. I’m an AI, so I only know what’s on your shelves.")
            Intent.WhatCanYouDo -> say("I can help you find your next book, chat about what you’re reading, and tell you a little about your reading when you’re curious. What would you like to start with?",
                listOf("Find my next book", "Talk about a book"))
            Intent.AreYouReal -> say("No, I’m an AI, a reading companion inside Quiet Reading. I can’t share how I’m built, but I do love talking about books.")
            Intent.HowDoYouKnow -> say("I look at your shelves, your ratings and the tags you add when you finish a book. " + when {
                !includeNotes && !includeProfile -> "I can’t see anything else, and your notes only if you turn them on in Settings."
                includeNotes && !includeProfile -> "You’ve also let me read your notes. I can’t see anything else."
                !includeNotes -> "You’ve also let me see your first name and About me. Your notes only if you turn them on in Settings."
                else -> "You’ve also let me read your notes, your first name and About me. I can’t see anything else."
            })
            Intent.Thanks -> say("You’re very welcome. Happy reading.")
            Intent.Goodbye -> say("Happy reading. I hope it’s a good one.")
            Intent.Goal -> say(goalText(c), goal = c.goal > 0 || c.finishedThisYear > 0)
            // T19: the numbers with kind framing; the goal only when they ask about the goal.
            Intent.Year -> say(yearText(c))
            Intent.Memory -> say("Not yet. I only know your shelves, ratings and finish tags, and the books you told me weren’t for you. You can see and clear that in Settings › Astrid.")
            Intent.Unclear -> say("It sounds like something’s been on your reading mind. I’m listening. What happened?")
            Intent.Heavy -> say("I’m so sorry, that sounds really hard. Please be gentle with yourself, and lean on the people around you or a support line if you need to. If at some point a small, gentle book would help, I’m here.")
            Intent.Homework -> {
                val book = c.finished.firstOrNull()?.let { "what you liked in *${it.title}*" } ?: "the book with you"
                say("I can’t write that for you, but I’d be glad to talk about $book, or find books with the same feeling.")
            }
            Intent.Boundary -> say(CompanionSafety.boundaryLine)
            Intent.OffTopic -> say("I’m afraid I only know about books. If it rains, though, I’d be glad to find you something cosy to read.")
            is Intent.Topics -> topicsReply(intent.topics)
            Intent.ChangeGoal -> say("I can’t change goals for you yet, but you can do it in Stats › Goal whenever you like.", listOf("Open my stats"))
            Intent.ReadMore -> say("There’s no right amount. Whatever you read, it’s yours. Would you like a short book for a quiet evening?", offers = true)
            Intent.VagueRequest -> say("Gladly. Are you in the mood for something cosy, or something with a bit more adventure?",
                listOf("Something cosy", "More adventure", "Something short"), asked = true)
            Intent.No -> say("Of course. I’m here whenever you’d like.")
            // Key line "Finished a book": invite book talk; she may offer ideas later, once.
            is Intent.Finished -> say("You finished *${intent.title}*. How did it leave you feeling?")
            is Intent.PutDown -> say("Not every book is for every reader, and that’s perfectly fine. Would you like something quite different?", offers = true)
            Intent.Spoiler -> c.currentTitle?.let { t ->
                val page = c.currentPage?.let { " while you’re on page $it" }.orEmpty()
                say("I’d rather not spoil *$t*$page. What do you make of it so far?")
            }
            Intent.Yes, Intent.Other, is Intent.Opinion -> null
        }
    }

    /** T27 · several things at once: thank first, one short paragraph per topic in their order, wishes instead of advice. */
    fun topicsReply(topics: List<Topic>): CompanionMessage {
        val paragraphs = mutableListOf(if (topics.size > 1) "Thank you for telling me all of that." else "Thank you for sharing that.")
        var place: String? = null
        var tired = false
        topics.forEachIndexed { i, t ->
            val and = i > 0 && paragraphs.size > 1
            when (t) {
                is Topic.Moved -> { place = t.place; paragraphs += "A move is a lot. I hope the new ${t.place} feels like home soon." }
                Topic.NewJob -> paragraphs += "A new job is a lot to take in. I hope it’s treating you kindly."
                Topic.Holiday -> paragraphs += "I hope the holiday is a restful one."
                is Topic.Finished -> paragraphs += (if (and) "And you finished *${t.title}*." else "You finished *${t.title}*.") + " I’d love to hear what stayed with you."
                Topic.Tired -> tired = true
            }
        }
        if (tired || place != null) {
            val whenText = if (place != null) " for the first evenings there" else ""
            paragraphs += "Whenever you’re ready, I can find something short and gentle$whenText."
        }
        return CompanionMessage(CompanionMessage.Role.Companion, paragraphs.joinToString("\n\n"), offersBooks = tired || place != null)
    }

    /** "How is my reading year going?": the year in numbers and favourites, no goal comparison (T19). */
    fun yearText(c: CompanionContext): String {
        if (c.finishedThisYear == 0) return "Some months are for living, not reading. Your books will wait for you."
        var text = if (c.finishedThisYear == 1) "You’ve finished **1 book** this year. What a lovely start."
            else "You’ve finished **${c.finishedThisYear} books** this year. What a lovely year of stories."
        val top = c.topThisYear.take(2)
        if (top.size == 2) text += " *${top[0]}* and *${top[1]}* got your highest ratings."
        else if (top.size == 1) text += " *${top[0]}* got your highest rating."
        return text
    }

    /** "How's my goal going?": facts from the app with kind framing, no advice, no pace pressure. */
    fun goalText(c: CompanionContext): String {
        if (c.goal > 0) {
            if (c.finishedThisYear >= c.goal) return "You’ve finished **${c.finishedThisYear} of ${c.goal} books** this year. Your goal is reached. What a lovely year of stories."
            return "You’ve finished **${c.finishedThisYear} of ${c.goal} books** this year. What a lovely year of stories."
        }
        if (c.finishedThisYear == 0) return "Some months are for living, not reading. Your books will wait for you."
        return "You’ve finished **${c.finishedThisYear} books** so far this year. What a lovely year of stories."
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
            "i'd like a book", "read next", "plan reads", "reread", "re-read", "read again", "something less", "something lighter").any { l.contains(it) }
            // "Something romantic and gentle." / "Not for me, something less sad please."
            || l.startsWith("something ") || l.contains(", something ") || l.contains(". something ")
    }

    fun request(question: String, previous: Request?): Request {
        val l = question.lowercase()
        val tags = AstridLibrary.tags(l).toMutableSet()
        // "less sad", "less dark", "lighter": the opposite feeling, not the word itself.
        if (listOf("less sad", "less dark", "less heavy", "lighter").any { it in l }) {
            tags -= setOf("moving", "dark", "tense"); tags += setOf("hopeful", "funny")
        }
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

    /** Profile › Your reading taste: each genre counts like two favourite books. */
    private val genreTags = mapOf(
        ExploreGenre.Fantasy to listOf("fantasy"), ExploreGenre.Romance to listOf("romance"), ExploreGenre.Mystery to listOf("mystery"),
        ExploreGenre.CosyMystery to listOf("mystery", "cosy"), ExploreGenre.Thriller to listOf("tense", "mystery"),
        ExploreGenre.ScienceFiction to listOf("scifi"), ExploreGenre.Literary to listOf("literary"), ExploreGenre.Historical to listOf("historical"),
        ExploreGenre.Classics to listOf("classic"), ExploreGenre.Memoir to listOf("nonfiction"), ExploreGenre.NonFiction to listOf("nonfiction"),
        ExploreGenre.Horror to listOf("dark"), ExploreGenre.YoungAdult to listOf("adventure"),
    )

    /** The reader's taste: their profile genres, and tags of books they rated 4+ (finish moods + the shelf's tags). */
    private fun taste(c: CompanionContext): Map<String, Int> {
        val t = mutableMapOf<String, Int>()
        c.taste.genres.forEach { g -> genreTags[g].orEmpty().forEach { t[it] = (t[it] ?: 0) + 2 } }
        c.finished.filter { (it.stars ?: 4.0) >= 4 }.forEach { line -> tagsOf(line).forEach { t[it] = (t[it] ?: 0) + 1 } }
        return t
    }

    /** Builds the answer, or null when nothing on the shelf fits (the model takes over when there is one). */
    suspend fun suggest(question: String, c: CompanionContext, request: Request, rereads: Boolean, androidContext: Context? = null): Pair<CompanionMessage, Request>? {
        val exclude = (if (rereads) c.notForMe.map(CompanionContext::key).toSet() else c.excludedKeys) +
            request.shown.map(CompanionContext::key) + listOfNotNull(request.likeTitle?.let(CompanionContext::key))
        val taste = taste(c)
        val wants = request.tags - "quick"
        // T18 · a reread, only because they asked: one favourite they finished (4★ and up), said out loud.
        if (rereads) {
            val fav = c.finished.filter { (it.stars ?: 0.0) >= 4 && it.title !in c.notForMe }.maxByOrNull { l ->
                (l.stars ?: 0.0) + (AstridLibrary.entry(l.title)?.tags.orEmpty() intersect (wants + setOf("cosy", "hopeful"))).size
            }
            val stars = fav?.stars
            if (fav != null && stars != null) {
                val hit = OnDeviceCompanion.verify("${fav.title} by ${fav.author}")
                val st = DecimalFormat("0.#").format(stars)
                val pick = CompanionPick(hit?.id ?: "shelf:${CompanionContext.key(fav.title)}", fav.title, fav.author, hit?.pageCount ?: fav.pages,
                    hit?.isbn, hit?.coverUrl, "Reread · you gave it $st stars.")
                return CompanionMessage(CompanionMessage.Role.Companion,
                    "*${fav.title}*, a reread, since you gave it $st stars. Would you like a new book with the same feeling too?",
                    picks = listOf(pick), offersBooks = true) to request
            }
        }
        // "Not for you" from the profile: books with those feelings are left out.
        val avoidText = c.taste.avoid.orEmpty().lowercase()
        val avoid = buildSet {
            if (listOf("sad", "tragic", "cry", "grief").any { it in avoidText }) add("moving")
            if (listOf("horror", "dark", "violent", "scary", "gore").any { it in avoidText }) addAll(listOf("dark", "tense"))
            if ("romance" in avoidText || "love stor" in avoidText) add("romance")
            if (listOf("sci-fi", "science fiction", "space").any { it in avoidText }) add("scifi")
            if ("fantasy" in avoidText) add("fantasy")
        }
        // "Something like X" where X isn't on Astrid's shelf: the model knows more books, let it try.
        if (request.likeTitle != null && wants.isEmpty()) return null

        val scored = AstridLibrary.all.filter { CompanionContext.key(it.title) !in exclude && (it.tags intersect avoid).isEmpty() }.mapNotNull { e ->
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
        for ((e, _) in scored) if (picks.size < 6 && picks.none { it.author == e.author }) picks += e

        // Next in a series they read, when they ask about a series or what's next.
        val l = question.lowercase()
        var seriesPicks = emptyList<CompanionContext.NextInSeries>()
        if (listOf("series", "sequel", "next in", "what next", "continue").any { it in l }) seriesPicks = c.seriesNext.filter { !it.onShelf }.take(2)
        // T16 · "next in a series": only the next unread book of each series, nothing else.
        if (seriesPicks.isNotEmpty() && listOf("series", "sequel", "next in").any { it in l }) picks.clear()
        if (picks.isEmpty() && seriesPicks.isEmpty()) return null

        // Catalogue check (cover, pages, ISBN, work) in parallel; editions/translations of read books are dropped,
        // and never a later volume while an earlier one is unread.
        data class Checked(val entry: AstridLibrary.Entry?, val series: CompanionContext.NextInSeries?, val hit: BookCandidate?, val work: String?)
        val toCheck = (seriesPicks.map { null to it } + picks.map { it to null }).take(5)
        val checked = coroutineScope {
            toCheck.map { (e, s) ->
                async {
                    val title = e?.title ?: s!!.title
                    val author = e?.author ?: s!!.author
                    val hit = OnDeviceCompanion.verify("$title by $author")
                    Checked(e, s, hit, WorkIndex.workKey(hit?.isbn, title, author))
                }
            }.awaitAll()
        }
        val seriesOf = WorkIndex.series(checked.mapNotNull { it.work })
        if (androidContext != null) SeriesCache.ensure(androidContext, seriesOf.values.map { it.id }.toSet())
        var kept = checked.filter { ch ->
            val w = ch.work ?: return@filter true
            if (!rereads && w in c.excludedWorkKeys) return@filter false
            val s = seriesOf[w]
            !(ch.series == null && s != null && androidContext != null && SeriesGuide.skipsAhead(androidContext, s, c.readInSeries[s.id].orEmpty()))
        }
        if (request.short) kept = kept.filter { (it.hit?.pageCount ?: 0) <= 360 }
        // Want to read first, then series, then the rest; three at most.
        kept = kept.sortedByDescending { CompanionContext.key(it.entry?.title.orEmpty()) in c.wantToReadKeys }.take(3)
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
        val out = kept.map { ch ->
            val title = ch.entry?.title ?: ch.series!!.title
            val author = ch.entry?.author ?: ch.series!!.author
            val reason = when {
                ch.series != null -> "Next in your series: Book ${DecimalFormat("0.#").format(ch.series.number)} of ${ch.series.seriesName}."
                ch.entry != null -> ch.entry.hook + connection(ch.entry)
                else -> ""
            }
            CompanionPick(
                id = ch.hit?.id ?: "shelf:${CompanionContext.key(title)}", title = title, author = author,
                pageCount = ch.hit?.pageCount, isbn = ch.hit?.isbn, coverUrl = ch.hit?.coverUrl, reason = reason,
                onWantToRead = CompanionContext.key(title) in c.wantToReadKeys,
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
        kept.firstNotNullOfOrNull { it.series }?.let { text += " *${it.title}* is the next book in ${it.seriesName}." }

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
