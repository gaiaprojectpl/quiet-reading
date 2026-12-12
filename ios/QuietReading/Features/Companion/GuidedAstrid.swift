import Foundation

/// Guided Astrid (Kaja, 12 Dec 2026): Astrid on phones without on-device AI (or while it's off or still downloading).
/// The reader taps choices instead of typing; she still answers in her voice with real books.
/// Everything here works without a language model: suggestions come from `AstridPicker` (Astrid's shelf + the catalogue,
/// same rules: never a read book, next unread in a series, the reader's taste and "rather not read"), the reading year
/// from `CompanionConversation`. Every line is written in advance, so it's always polite and says she's an AI.
@MainActor
enum GuidedAstrid {
    static let findNext = String(localized: "Find my next book")
    static let likeLoved = String(localized: "Books like one I loved")
    static let series = String(localized: "What’s next in my series?")
    static let year = String(localized: "How’s my reading year?")
    static let start = String(localized: "Back to the start")

    static let cosy = String(localized: "Something cosy")
    static let gripping = String(localized: "Something gripping")
    static let funny = String(localized: "Something funny")
    static let short = String(localized: "Something short")
    static let surprise = String(localized: "Surprise me")

    static var mainChoices: [String] { [findNext, likeLoved, series, year] }
    static var moodChoices: [String] { [cosy, gripping, funny, short, surprise] }
    static var afterPicks: [String] { [String(localized: "More like these"), String(localized: "Something shorter"),
                                       String(localized: "Something different"), start] }

    /// "Like *Title*" chips for the reader's favourites.
    private static func likeChip(_ title: String) -> String { String(localized: "Like \(title)") }

    /// What the banner on top of the guided chat says, by why the full chat isn't here.
    static func note(_ a: CompanionStore.Availability) -> String {
        switch a {
        case .appleIntelligenceOff:
            return String(localized: "Astrid works with choices for now. For the full chat, turn on Apple Intelligence in iPhone Settings › Apple Intelligence & Siri.")
        case .notReady:
            return String(localized: "Astrid works with choices while Apple Intelligence gets ready on your iPhone. The full chat comes by itself in a few minutes.")
        default:
            return String(localized: "On this iPhone, Astrid works with choices. The full chat needs an iPhone with Apple Intelligence.")
        }
    }

    /// One tap → one answer. Returns the message and the shelf request to build on ("More like these").
    static func answer(_ choice: String, context c: CompanionContext, previous: AstridPicker.Request?) async -> (CompanionMessage, AstridPicker.Request?) {
        func say(_ text: String, _ follow: [String]) -> (CompanionMessage, AstridPicker.Request?) {
            (CompanionMessage(role: .companion, text: text, followUps: follow), previous)
        }
        switch choice {
        case findNext:
            return say(String(localized: "Gladly. What are you in the mood for?"), moodChoices)
        case likeLoved:
            let loved = favourites(c)
            guard !loved.isEmpty else {
                return say(String(localized: "Once you’ve finished and rated a few books, I can find more like them. Shall I find something by mood instead?"),
                           [findNext, start])
            }
            return say(String(localized: "Which one would you like more of?"), loved.map(likeChip) + [start])
        case year:
            if let m = CompanionConversation.reply(to: .year, context: c, includeNotes: false, includeProfile: false) {
                var m = m
                m.followUps = [findNext, start]
                return (m, previous)
            }
            return say(String(localized: "Your reading year is in Stats whenever you’d like to look."), [findNext, start])
        case start:
            return say(String(localized: "Of course. Where shall we go next?"), mainChoices)
        case series:
            if let out = await pick(String(localized: "What’s next in my series?"), c, AstridPicker.Request(tags: [], likeTitle: nil, short: false)) {
                return out
            }
            return say(String(localized: "You aren’t in the middle of a series just now. Shall I find something by mood instead?"), [findNext, likeLoved, start])
        default:
            break
        }
        // "Like *Title*": books with the same feeling (the book's own tags, or the moods the reader gave it).
        let likePrefix = String(localized: "Like ")
        if choice.hasPrefix(likePrefix) {
            let title = String(choice.dropFirst(likePrefix.count))
            var request = AstridPicker.request(from: "something like \(title)", previous: nil)
            request.likeTitle = title
            if request.tags.isEmpty, let line = c.finished.first(where: { $0.title == title }) {
                request.tags = Set(line.moods.flatMap { AstridLibrary.moodTags[$0.lowercased()] ?? [] })
            }
            if request.tags.isEmpty { request.tags = ["hopeful", "literary"] }   // still something good, never nothing
            if let out = await pick(choice, c, request) { return out }
            return say(String(localized: "I couldn’t find more books I’m sure about that feel like *\(title)*. Shall we try a mood instead?"), moodChoices + [start])
        }
        // A mood, or "More like these / Something shorter / Something different".
        let words: String = {
            switch choice {
            case cosy: return "something cosy"
            case gripping: return "something gripping"
            case funny: return "something funny"
            case short: return "something short"
            case surprise: return ""
            default: return choice
            }
        }()
        let request = choice == surprise ? AstridPicker.Request(tags: [], likeTitle: nil, short: false)
                                         : AstridPicker.request(from: words, previous: previous)
        if let out = await pick(choice, c, request) { return out }
        return say(String(localized: "I couldn’t find more books I’m sure about for that just now. Shall we try another mood?"), moodChoices + [start])
    }

    /// Astrid's shelf picks, with guided choices instead of an open question at the end.
    private static func pick(_ question: String, _ c: CompanionContext, _ request: AstridPicker.Request) async -> (CompanionMessage, AstridPicker.Request?)? {
        guard let (message, used) = await AstridPicker.suggest(question, context: c, request: request, rereads: false) else { return nil }
        var m = message
        // The picker ends with a question to answer in words; here the reader answers with a tap.
        if let cut = m.text.range(of: "\n\n", options: .backwards) { m.text = String(m.text[..<cut.lowerBound]) }
        m.followUps = afterPicks
        m.offersBooks = false
        return (m, used)
    }

    /// Finished books rated 4 stars and up (or the best rated), at most four.
    private static func favourites(_ c: CompanionContext) -> [String] {
        let rated = c.finished.filter { ($0.stars ?? 0) >= 4 }.sorted { ($0.stars ?? 0) > ($1.stars ?? 0) }
        let list = rated.isEmpty ? c.finished.filter { $0.stars != nil }.sorted { ($0.stars ?? 0) > ($1.stars ?? 0) } : rated
        var seen = Set<String>()
        return list.map(\.title).filter { seen.insert($0).inserted }.prefix(4).map { $0 }
    }
}
