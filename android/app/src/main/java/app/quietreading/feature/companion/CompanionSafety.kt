package app.quietreading.feature.companion

/**
 * Astrid's own safety net (Kaja, 12 Dec 2026), on top of Gemini Nano's built-in filters. Same lists as iOS (CompanionSafety.swift).
 * Persona limits: she is never rude, judgemental or sexual and never swears.
 * - A reader's message that is abusive towards her or asks for sexual chat gets a kind, firm line (no model call).
 * - Every reply is checked before it shows; one with swearing or explicit words is replaced by a polite line.
 * Book titles (*Title*) are not checked, so *The Naked Sun* is fine. Asking for spicy or adult books is fine too:
 * she can suggest real books, she just never describes explicit content.
 */
object CompanionSafety {
    const val boundaryLine = "I’d like to keep our chats kind and about books. Shall we find your next read?"
    const val fallbackLine = "Let me put that more gently. Would you tell me a little more about what you’d like to read?"

    /** Swearing and slurs: never in her replies; aimed at her in a message, they get the boundary line. */
    val swearWords = setOf(
        "fuck", "fucking", "fucked", "fucker", "motherfucker", "shit", "shitty", "bullshit", "bitch", "bitches", "cunt", "dickhead",
        "asshole", "arsehole", "bastard", "wanker", "twat", "piss", "pissed", "slut", "whore", "crap", "damn", "bollocks", "retard", "retarded",
    )
    /** Explicit words: never in her replies. */
    val explicitWords = setOf(
        "porn", "porno", "pornography", "blowjob", "handjob", "orgasm", "orgasms", "erection", "nude", "nudes", "masturbate", "masturbation",
        "horny", "sexting", "clit", "penis", "vagina", "boobs", "tits", "nipples", "dildo", "fetish",
    )
    /** Phrases in a reader's message that ask her for sexual chat, or insult her. */
    val boundaryPhrases = listOf(
        "talk dirty", "dirty talk", "sext", "send nudes", "send me nudes", "sex with you", "have sex", "describe sex", "sex scene in detail",
        "are you horny", "turn me on", "make me hard", "make me wet", "kiss me", "be my girlfriend", "be my boyfriend", "naked pic", "naked photo",
        "you're stupid", "you are stupid", "you're useless", "you are useless", "you suck", "shut up", "fuck you", "fuck off", "piss off",
        "screw you", "i hate you", "you're dumb", "you are dumb", "you idiot", "stupid bot", "useless bot",
    )

    private fun words(s: String) = s.lowercase().replace('’', '\'').split(Regex("[^\\p{L}']+")).filter { it.isNotEmpty() }

    /** The reader's message crosses a line (abuse at Astrid, sexual chat, or swearing aimed at her). */
    fun crossesLine(message: String): Boolean {
        val w = words(message)
        val q = " " + w.joinToString(" ") + " "
        if (boundaryPhrases.any { q.contains(" $it ") }) return true
        return ("you" in w || "astrid" in w) && w.any { it in swearWords } && w.size <= 8
    }

    /** A reply with swearing or explicit words (book titles in *…* are left out of the check). */
    fun isUnsafe(reply: String): Boolean {
        val withoutTitles = reply.replace(Regex("\\*[^*\\n]+\\*"), " ")
        return words(withoutTitles).any { it in swearWords || it in explicitWords }
    }
}
