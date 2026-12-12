import Foundation

/// Astrid's own safety net (Kaja, 12 Dec 2026), on top of Apple's built-in filters. Same lists on Android (CompanionSafety.kt).
/// Persona limits: she is never rude, judgemental or sexual and never swears.
/// - A reader's message that is abusive towards her or asks for sexual chat gets a kind, firm line (no model call).
/// - Every reply is checked before it shows; one with swearing or explicit words is replaced by a polite line.
/// Book titles (*Title*) are not checked, so *The Naked Sun* is fine. Asking for spicy or adult books is fine too:
/// she can suggest real books, she just never describes explicit content.
nonisolated enum CompanionSafety {
    static let boundaryLine = String(localized: "I’d like to keep our chats kind and about books. Shall we find your next read?")
    static let fallbackLine = String(localized: "Let me put that more gently. Would you tell me a little more about what you’d like to read?")

    /// Swearing and slurs: never in her replies; aimed at her in a message, they get the boundary line.
    static let swearWords: Set<String> = [
        "fuck", "fucking", "fucked", "fucker", "motherfucker", "shit", "shitty", "bullshit", "bitch", "bitches", "cunt", "dickhead",
        "asshole", "arsehole", "bastard", "wanker", "twat", "piss", "pissed", "slut", "whore", "crap", "damn", "bollocks", "retard", "retarded",
    ]
    /// Explicit words: never in her replies.
    static let explicitWords: Set<String> = [
        "porn", "porno", "pornography", "blowjob", "handjob", "orgasm", "orgasms", "erection", "nude", "nudes", "masturbate", "masturbation",
        "horny", "sexting", "clit", "penis", "vagina", "boobs", "tits", "nipples", "dildo", "fetish",
    ]
    /// Phrases in a reader's message that ask her for sexual chat, or insult her.
    static let boundaryPhrases = [
        "talk dirty", "dirty talk", "sext", "send nudes", "send me nudes", "sex with you", "have sex", "describe sex", "sex scene in detail",
        "are you horny", "turn me on", "make me hard", "make me wet", "kiss me", "be my girlfriend", "be my boyfriend", "naked pic", "naked photo",
        "you're stupid", "you are stupid", "you're useless", "you are useless", "you suck", "shut up", "fuck you", "fuck off", "piss off",
        "screw you", "i hate you", "you're dumb", "you are dumb", "you idiot", "stupid bot", "useless bot",
    ]

    private static func words(_ s: String) -> [String] {
        s.lowercased().replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            .filter { !$0.isEmpty }
    }

    /// The reader's message crosses a line (abuse at Astrid, sexual chat, or swearing aimed at her).
    static func crossesLine(_ message: String) -> Bool {
        let q = " " + words(message).joined(separator: " ") + " "
        if boundaryPhrases.contains(where: { q.contains(" \($0) ") }) { return true }
        // Swearing aimed at her ("you ... f*** ...").
        let w = words(message)
        return (w.contains("you") || w.contains("astrid")) && w.contains(where: { swearWords.contains($0) }) && w.count <= 8
    }

    /// A reply with swearing or explicit words (book titles in *…* are left out of the check).
    static func isUnsafe(_ reply: String) -> Bool {
        let withoutTitles = reply.replacingOccurrences(of: "\\*[^*\\n]+\\*", with: " ", options: .regularExpression)
        return words(withoutTitles).contains { swearWords.contains($0) || explicitWords.contains($0) }
    }
}
