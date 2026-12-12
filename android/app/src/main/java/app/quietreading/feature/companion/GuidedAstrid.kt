package app.quietreading.feature.companion

import android.content.Context

/**
 * Guided Astrid (Kaja, 12 Dec 2026): Astrid on phones without Gemini Nano (or while it's still downloading).
 * The reader taps choices instead of typing; she still answers in her voice with real books. Same as iOS GuidedAstrid.
 * Everything here works without a language model: suggestions come from [AstridPicker] (Astrid's shelf + the catalogue,
 * same rules: never a read book, next unread in a series, the reader's taste), the reading year from [CompanionConversation].
 */
object GuidedAstrid {
    const val findNext = "Find my next book"
    const val likeLoved = "Books like one I loved"
    const val series = "What’s next in my series?"
    const val year = "How’s my reading year?"
    const val start = "Back to the start"

    const val cosy = "Something cosy"
    const val gripping = "Something gripping"
    const val funny = "Something funny"
    const val short = "Something short"
    const val surprise = "Surprise me"

    val mainChoices = listOf(findNext, likeLoved, series, year)
    val moodChoices = listOf(cosy, gripping, funny, short, surprise)
    val afterPicks = listOf("More like these", "Something shorter", "Something different", start)
    private const val likePrefix = "Like "

    /** What the banner on top of the guided chat says, by why the full chat isn't here. */
    fun note(a: Availability) = when (a) {
        Availability.Downloadable, Availability.Downloading ->
            "Astrid works with choices while Gemini Nano gets ready on your phone. The full chat comes by itself once it has downloaded."
        else -> "On this phone, Astrid works with choices. The full chat needs a phone with Gemini Nano."
    }

    /** One tap → one answer. Returns the message and the shelf request to build on ("More like these"). */
    suspend fun answer(choice: String, c: CompanionContext, previous: AstridPicker.Request?, androidContext: Context?): Pair<CompanionMessage, AstridPicker.Request?> {
        fun say(text: String, follow: List<String>) = CompanionMessage(CompanionMessage.Role.Companion, text, followUps = follow) to previous
        when (choice) {
            findNext -> return say("Gladly. What are you in the mood for?", moodChoices)
            likeLoved -> {
                val loved = favourites(c)
                if (loved.isEmpty()) return say("Once you’ve finished and rated a few books, I can find more like them. Shall I find something by mood instead?", listOf(findNext, start))
                return say("Which one would you like more of?", loved.map { likePrefix + it } + start)
            }
            year -> {
                val m = CompanionConversation.reply(CompanionConversation.Intent.Year, c, false, false)
                    ?: return say("Your reading year is in Stats whenever you’d like to look.", listOf(findNext, start))
                return m.copy(followUps = listOf(findNext, start)) to previous
            }
            start -> return say("Of course. Where shall we go next?", mainChoices)
            series -> {
                pick(series, c, AstridPicker.Request(tags = emptySet()), androidContext)?.let { return it }
                return say("You aren’t in the middle of a series just now. Shall I find something by mood instead?", listOf(findNext, likeLoved, start))
            }
        }
        // "Like Title": books with the same feeling (the book's own tags, or the moods the reader gave it).
        if (choice.startsWith(likePrefix)) {
            val title = choice.removePrefix(likePrefix)
            var request = AstridPicker.request("something like $title", null).copy(likeTitle = title)
            if (request.tags.isEmpty()) {
                val moods = c.finished.firstOrNull { it.title == title }?.moods.orEmpty()
                request = request.copy(tags = moods.flatMap { AstridLibrary.moodTags[it.lowercase()].orEmpty() }.toSet())
            }
            if (request.tags.isEmpty()) request = request.copy(tags = setOf("hopeful", "literary"))   // still something good, never nothing
            pick(choice, c, request, androidContext)?.let { return it }
            return say("I couldn’t find more books I’m sure about that feel like *$title*. Shall we try a mood instead?", moodChoices + start)
        }
        // A mood, or "More like these / Something shorter / Something different".
        val words = when (choice) { cosy -> "something cosy"; gripping -> "something gripping"; funny -> "something funny"; short -> "something short"; surprise -> ""; else -> choice }
        val request = if (choice == surprise) AstridPicker.Request(tags = emptySet()) else AstridPicker.request(words, previous)
        pick(choice, c, request, androidContext)?.let { return it }
        return say("I couldn’t find more books I’m sure about for that just now. Shall we try another mood?", moodChoices + start)
    }

    /** Astrid's shelf picks, with guided choices instead of an open question at the end. */
    private suspend fun pick(question: String, c: CompanionContext, request: AstridPicker.Request, androidContext: Context?): Pair<CompanionMessage, AstridPicker.Request?>? {
        val (message, used) = AstridPicker.suggest(question, c, request, rereads = false, androidContext = androidContext) ?: return null
        // The picker ends with a question to answer in words; here the reader answers with a tap.
        val cut = message.text.lastIndexOf("\n\n")
        val text = if (cut > 0) message.text.substring(0, cut) else message.text
        return message.copy(text = text, followUps = afterPicks, offersBooks = false) to used
    }

    /** Finished books rated 4 stars and up (or the best rated), at most four. */
    private fun favourites(c: CompanionContext): List<String> {
        val rated = c.finished.filter { (it.stars ?: 0.0) >= 4 }.sortedByDescending { it.stars ?: 0.0 }
        val list = rated.ifEmpty { c.finished.filter { it.stars != null }.sortedByDescending { it.stars ?: 0.0 } }
        return list.map { it.title }.distinct().take(4)
    }
}
