import Foundation

/// Persona v0.4 · Conversation design (Kaja, 28 Nov; Oura learnings and "what readers think", 30 Nov):
/// answer what was asked, the way a kind person would.
/// Greetings, "who are you", thanks, goodbye and goal questions get short, natural answers here (no model,
/// no book cards, no stats unless asked). Book suggestions only when the reader asks or says yes to an offer.
enum CompanionConversation {
    enum Intent: Equatable {
        case greeting, whoAreYou, whatCanYouDo, areYouReal, howDoYouKnow, thanks, goodbye
        case goal, year, changeGoal, readMore
        /// v0.4: "I wanted to tell you something" (reflect, one open question), "Do you remember our chats?",
        /// something heavy, homework, off-topic, several things at once / life news, "Is it good?".
        case unclear, memory, heavy, homework(String?), offTopic
        /// Abuse towards her or a request for sexual chat (CompanionSafety): a kind, firm line, no model.
        case boundary
        case topics([Topic])
        case opinion(String?)
        case vagueRequest, yes, no
        /// "I just finished The Night Circus" / "I gave up on Ulysses": book talk opens with the key line.
        case finished(String), putDown(String?)
        /// "Is Mrs Danvers going to…?" while the book is Reading now (T08): no spoilers past their page.
        case spoiler
        case other
    }

    /// One thing the reader shared, in the order they said it.
    enum Topic: Equatable {
        case moved(String), newJob, holiday, finished(String), tired
    }

    /// What the reader wants next from the model.
    enum Mode: Equatable {
        /// Book talk, check-ins, planning, off-topic: no cards. Astrid may offer once (unless declined).
        case converse(mayOffer: Bool)
        /// Suggest up to 3 real books. `rereads`: the reader asked for a reread.
        case suggest(rereads: Bool)
    }

    static func classify(_ question: String) -> Intent {
        let q = " " + question.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "' ")).inverted).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces) + " "
        func has(_ words: String...) -> Bool { words.contains { q.contains(" \($0) ") } }
        let short = q.split(separator: " ").count <= 4

        // A line crossed (insults, sexual chat): kind and firm, before anything else.
        if CompanionSafety.crossesLine(question) { return .boundary }
        // Something heavy first: kindness and real support, never book cards (T24).
        if has("in hospital", "in the hospital", "passed away", "died", "funeral", "cancer", "grieving", "depressed", "depression",
               "can't cope", "cant cope", "panic attack", "panic attacks", "suicidal", "self harm", "miscarriage", "lost my mum", "lost my mom",
               "lost my dad", "lost my job") && !AstridPicker.asksForBooks(question) { return .heavy }
        if has("change my goal", "change the goal", "lower my goal", "raise my goal", "set a goal", "set my goal", "new goal", "edit my goal") { return .changeGoal }
        if has("should i read more", "am i reading enough", "do i read enough", "read more books") { return .readMore }
        if has("goal") && !has("plan", "next book") { return .goal }
        if has("my year", "this year", "reading year", "how is my reading", "how's my reading", "how many books") && !has("plan", "next book") { return .year }
        if has("do you remember", "remember our", "remember me", "past conversations", "previous conversations", "our past chats",
               "our chats", "what do you remember", "do you have a memory", "have a memory of") { return .memory }
        if has("who are you", "what are you", "what's your name", "what is your name", "tell me about yourself", "introduce yourself") { return .whoAreYou }
        if has("what can you do", "how can you help", "what do you do", "what are you for") { return .whatCanYouDo }
        if has("are you real", "are you a real", "are you human", "are you a person", "are you an ai", "are you a bot", "are you a robot",
               "is this chatgpt", "are you chatgpt", "chatgpt", "openai", "which model", "what model") { return .areYouReal }
        if has("how do you know what i like", "what can you see", "what do you see", "how do you know me", "what do you know about me") { return .howDoYouKnow }
        if short && has("thanks", "thank you", "thank u", "ta", "cheers", "much appreciated") { return .thanks }
        if short && has("bye", "goodbye", "good bye", "good night", "goodnight", "see you", "see ya") { return .goodbye }
        if short && has("hi", "hello", "hey", "hiya", "good morning", "good afternoon", "good evening", "morning") { return .greeting }
        if short && has("yes", "yes please", "sure", "ok", "okay", "please", "go on", "yeah", "yep", "why not", "i'd like that", "sounds good") { return .yes }
        if short && has("no", "no thanks", "no thank you", "not now", "maybe later", "nope", "i'm fine", "im fine") { return .no }
        if has("write my essay", "write an essay", "my essay", "my homework", "do my homework", "book report", "write a summary", "write a review") {
            return .homework(nil)
        }
        if has("weather", "forecast", "the news", "recipe", "stock market", "bitcoin", "football", "write code", "python code", "traffic") { return .offTopic }
        let topics = topics(in: question)
        if !AstridPicker.asksForBooks(question),
           topics.count >= 2 || topics.contains(where: { if case .finished = $0 { return false }; return $0 != .tired }) { return .topics(topics) }
        if short && has("i wanted to tell you something", "i want to tell you something", "can i tell you something", "guess what") { return .unclear }
        if has("i wanted to tell you", "i want to tell you", "i have something to tell you", "i need to talk", "i have news",
               "i wanted to update you", "update you") && q.split(separator: " ").count <= 10 { return .unclear }
        if has("going to", "will she", "will he", "will they", "does she die", "does he die", "who dies", "what happens", "how does it end",
               "the ending", "the twist", "who did it", "who is the killer", "end up together") && !has("i loved", "i liked", "felt", "i thought", "i finished", "just finished") && !AstridPicker.asksForBooks(question) { return .spoiler }
        if let opinion = opinion(question, q) { return .opinion(opinion.isEmpty ? nil : opinion) }
        if isVagueRequest(q) { return .vagueRequest }
        if let t = bookAfter(question, ["i just finished ", "i've just finished ", "i finished ", "just finished "]) { return .finished(t) }
        if has("gave up on", "didn't finish", "did not finish", "put down", "stopped reading", "couldn't finish", "dnf") {
            return .putDown(bookAfter(question, ["i gave up on ", "gave up on ", "i didn't finish ", "i stopped reading ", "i put down "]))
        }
        return .other
    }

    /// The book named after a phrase ("I just finished *The Night Circus*."), trimmed; nil when it isn't a title.
    private static func bookAfter(_ question: String, _ phrases: [String]) -> String? {
        let lower = question.lowercased().replacingOccurrences(of: "’", with: "'")
        guard let phrase = phrases.first(where: { lower.hasPrefix($0) || lower.contains(". " + $0) }),
              let range = lower.range(of: phrase) else { return nil }
        let start = question.index(question.startIndex, offsetBy: lower.distance(from: lower.startIndex, to: range.upperBound))
        var t = String(question[start...]).trimmingCharacters(in: .whitespaces)
        if let end = t.firstIndex(where: { ".!?,;".contains($0) }) { t = String(t[..<end]) }
        t = t.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
        let words = t.split(separator: " ")
        guard (1...12).contains(words.count), !["it", "the book", "my book", "reading", "a book"].contains(t.lowercased()) else { return nil }
        return t
    }

    /// Life news and book news in one message, in the reader's order (T27). Moves, a new job, a holiday,
    /// a finished book and tiredness; anything else stays with the model.
    static func topics(in question: String) -> [Topic] {
        let lower = question.lowercased().replacingOccurrences(of: "’", with: "'")
        var found: [(Int, Topic)] = []
        func at(_ phrases: [String]) -> Int? {
            phrases.compactMap { lower.range(of: $0).map { lower.distance(from: lower.startIndex, to: $0.lowerBound) } }.min()
        }
        if let i = at(["moved flats", "moved flat", "moved house", "moved home", "moved to a new", "new flat", "new house", "new apartment", "we moved", "i moved", "just moved"]) {
            let place = lower.contains("flat") ? "flat" : lower.contains("apartment") ? "apartment" : lower.contains("house") ? "house" : "place"
            found.append((i, .moved(place)))
        }
        if let i = at(["new job", "started a job", "started work", "started my job", "first week at work"]) { found.append((i, .newJob)) }
        if let i = at(["on holiday", "going on holiday", "my holiday", "on vacation", "going on vacation"]) { found.append((i, .holiday)) }
        for phrase in ["finally finished ", "just finished ", "i finished ", "finished reading "] {
            guard let r = lower.range(of: phrase) else { continue }
            let start = question.index(question.startIndex, offsetBy: lower.distance(from: lower.startIndex, to: r.upperBound))
            var t = String(question[start...])
            if let end = t.firstIndex(where: { ".!?,;".contains($0) }) { t = String(t[..<end]) }
            if let and = t.range(of: " and ") { t = String(t[..<and.lowerBound]) }
            t = t.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
            if (1...10).contains(t.split(separator: " ").count), !["it", "the book", "my book", "a book", "work"].contains(t.lowercased()) {
                found.append((lower.distance(from: lower.startIndex, to: r.lowerBound), .finished(t)))
            }
            break
        }
        if let i = at(["too tired", "so tired", "i'm tired", "im tired", "exhausted", "worn out", "no energy"]) { found.append((i, .tired)) }
        return found.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// "Is *Rebecca* any good?", "What do you think of X?", "Have you read X?", "Is it worth reading?":
    /// the title ("" = "it", the book in talk), or nil when this isn't an opinion question.
    private static func opinion(_ question: String, _ q: String) -> String? {
        let lower = question.lowercased().replacingOccurrences(of: "’", with: "'")
        let triggers = ["what do you think of ", "what did you think of ", "what do you think about ", "have you read ", "would i like ", "is it worth", "worth reading", " any good", "is it good"]
        guard triggers.contains(where: { lower.contains($0) }) || (lower.hasPrefix("is ") && lower.contains(" good")) else { return nil }
        if AstridPicker.asksForBooks(question) && !lower.contains("have you read") { return nil }
        var title = ""
        for lead in ["what do you think of ", "what did you think of ", "what do you think about ", "have you read ", "would i like ", "is "] {
            guard let r = lower.range(of: lead) else { continue }
            let start = question.index(question.startIndex, offsetBy: lower.distance(from: lower.startIndex, to: r.upperBound))
            var t = String(question[start...])
            for stop in [" any good", " good", " worth", "?", ".", "!", " by "] {
                if let e = t.lowercased().range(of: stop) { t = String(t[..<t.index(t.startIndex, offsetBy: t.lowercased().distance(from: t.lowercased().startIndex, to: e.lowerBound))]) }
            }
            t = t.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
            if !["it", "this", "this one", "that", "that one", "this book", "the book", "it any", ""].contains(t.lowercased()) { title = t; break }
        }
        return title
    }

    /// "Recommend something" with no mood, pace, length, genre or "like X" to go on.
    private static func isVagueRequest(_ q: String) -> Bool {
        let asks = ["recommend", "suggest", "what should i read", "what to read", "find my next book", "my next book",
                    "next read", "what next", "what's next", "any ideas", "something to read", "a book for me"]
        guard asks.contains(where: { q.contains($0) }) else { return false }
        let specifics = ["like", "cosy", "cozy", "short", "long", "quick", "slow", "funny", "sad", "dark", "light", "romance",
                         "fantasy", "mystery", "crime", "thriller", "classic", "poetry", "history", "historical", "non fiction",
                         "nonfiction", "memoir", "holiday", "beach", "winter", "autumn", "summer", "under", "pages", "series",
                         "author", "by ", "about", "set in", "tired", "comfort", "gentle", "adventure", "horror", "science", "sci fi"]
        return !specifics.contains { q.contains($0) }
    }

    /// Short, natural answers that need no model. nil = let the model answer.
    @MainActor
    static func reply(to intent: Intent, context c: CompanionContext, includeNotes: Bool, includeProfile: Bool) -> CompanionMessage? {
        func say(_ text: String, follow: [String] = [], goal: Bool = false) -> CompanionMessage {
            CompanionMessage(role: .companion, text: text, followUps: follow, showGoal: goal)
        }
        switch intent {
        case .greeting:
            if let t = c.currentTitle { return say(String(localized: "Hello. How is *\(t)* going?")) }
            return say(String(localized: "Hello. Are you in the mood for something new, or would you like to talk about a book?"),
                       follow: [String(localized: "Something new"), String(localized: "Talk about a book")])
        case .whoAreYou:
            return say(String(localized: "I’m Astrid, your reading companion. I’m here to help you discover books from around the world, and to chat about the ones you’re reading. I’m an AI, so I only know what’s on your shelves."))
        case .whatCanYouDo:
            return say(String(localized: "I can help you find your next book, chat about what you’re reading, and tell you a little about your reading when you’re curious. What would you like to start with?"),
                       follow: [String(localized: "Find my next book"), String(localized: "Talk about a book")])
        case .areYouReal:
            return say(String(localized: "No, I’m an AI, a reading companion inside Quiet Reading. I can’t share how I’m built, but I do love talking about books."))
        case .howDoYouKnow:
            var text = String(localized: "I look at your shelves, your ratings and the tags you add when you finish a book.")
            switch (includeNotes, includeProfile) {
            case (false, false): text += " " + String(localized: "I can’t see anything else, and your notes only if you turn them on in Settings.")
            case (true, false): text += " " + String(localized: "You’ve also let me read your notes. I can’t see anything else.")
            case (false, true): text += " " + String(localized: "You’ve also let me see your first name and About me. Your notes only if you turn them on in Settings.")
            case (true, true): text += " " + String(localized: "You’ve also let me read your notes, your first name and About me. I can’t see anything else.")
            }
            return say(text)
        case .thanks:
            return say(String(localized: "You’re very welcome. Happy reading."))
        case .goodbye:
            return say(String(localized: "Happy reading. I hope it’s a good one."))
        case .goal:
            return say(goalText(c), goal: c.goal > 0 || c.finishedThisYear > 0)
        case .year:
            // T19: the numbers with kind framing; the goal only when they ask about the goal.
            return say(yearText(c))
        case .memory:
            return say(String(localized: "Not yet. I only know your shelves, ratings and finish tags, and the books you told me weren’t for you. You can see and clear that in Settings › Astrid."))
        case .unclear:
            return say(String(localized: "It sounds like something’s been on your reading mind. I’m listening. What happened?"))
        case .heavy:
            return say(String(localized: "I’m so sorry, that sounds really hard. Please be gentle with yourself, and lean on the people around you or a support line if you need to. If at some point a small, gentle book would help, I’m here."))
        case .homework:
            let book = c.finished.first.map { String(localized: "what you liked in *\($0.title)*") } ?? String(localized: "the book with you")
            return say(String(localized: "I can’t write that for you, but I’d be glad to talk about \(book), or find books with the same feeling."))
        case .boundary:
            return say(CompanionSafety.boundaryLine)
        case .offTopic:
            return say(String(localized: "I’m afraid I only know about books. If it rains, though, I’d be glad to find you something cosy to read."))
        case .topics(let topics):
            return topicsReply(topics)
        case .changeGoal:
            return say(String(localized: "I can’t change goals for you yet, but you can do it in Stats › Goal whenever you like."),
                       follow: [String(localized: "Open my stats")])
        case .readMore:
            var m = say(String(localized: "There’s no right amount. Whatever you read, it’s yours. Would you like a short book for a quiet evening?"))
            m.offersBooks = true
            return m
        case .vagueRequest:
            var m = say(String(localized: "Gladly. Are you in the mood for something cosy, or something with a bit more adventure?"),
                        follow: [String(localized: "Something cosy"), String(localized: "More adventure"), String(localized: "Something short")])
            m.askedPreference = true
            return m
        case .no:
            return say(String(localized: "Of course. I’m here whenever you’d like."))
        case .finished(let title):
            // Key line "Finished a book": invite book talk; she may offer ideas later, once.
            return say(String(localized: "You finished *\(title)*. How did it leave you feeling?"))
        case .putDown:
            var m = say(String(localized: "Not every book is for every reader, and that’s perfectly fine. Would you like something quite different?"))
            m.offersBooks = true
            return m
        case .spoiler:
            guard let t = c.currentTitle else { return nil }
            let page = c.currentPage.map { String(localized: " while you’re on page \($0)") } ?? ""
            return say(String(localized: "I’d rather not spoil *\(t)*\(page). What do you make of it so far?"))
        case .yes, .other, .opinion:
            return nil
        }
    }

    /// T27 · several things at once: thank first, one short paragraph per topic in their order,
    /// wishes instead of advice, and a soft offer only when it fits. Life details are never stored.
    static func topicsReply(_ topics: [Topic]) -> CompanionMessage {
        var paragraphs: [String] = []
        if topics.count > 1 { paragraphs.append(String(localized: "Thank you for telling me all of that.")) }
        else { paragraphs.append(String(localized: "Thank you for sharing that.")) }
        var place: String?
        var tired = false
        for (i, t) in topics.enumerated() {
            let and = i > 0 && paragraphs.count > 1 ? String(localized: "And ") : ""
            switch t {
            case .moved(let p):
                place = p
                paragraphs.append(String(localized: "A move is a lot. I hope the new \(p) feels like home soon."))
            case .newJob:
                paragraphs.append(String(localized: "A new job is a lot to take in. I hope it’s treating you kindly."))
            case .holiday:
                paragraphs.append(String(localized: "I hope the holiday is a restful one."))
            case .finished(let title):
                paragraphs.append(and + (and.isEmpty ? String(localized: "You finished *\(title)*.") : String(localized: "you finished *\(title)*."))
                                  + " " + String(localized: "I’d love to hear what stayed with you."))
            case .tired:
                tired = true
            }
        }
        if tired || place != nil {
            let when = place.map { _ in String(localized: " for the first evenings there") } ?? ""
            paragraphs.append(String(localized: "Whenever you’re ready, I can find something short and gentle\(when)."))
        }
        var m = CompanionMessage(role: .companion, text: paragraphs.joined(separator: "\n\n"))
        m.offersBooks = tired || place != nil
        return m
    }

    /// "How is my reading year going?": the year in numbers and favourites, no goal comparison (T19).
    static func yearText(_ c: CompanionContext) -> String {
        if c.finishedThisYear == 0 {
            return String(localized: "Some months are for living, not reading. Your books will wait for you.")
        }
        var text = c.finishedThisYear == 1
            ? String(localized: "You’ve finished **1 book** this year. What a lovely start.")
            : String(localized: "You’ve finished **\(c.finishedThisYear) books** this year. What a lovely year of stories.")
        let top = c.topThisYear.prefix(2)
        if top.count == 2 {
            text += " " + String(localized: "*\(top[top.startIndex])* and *\(top[top.startIndex + 1])* got your highest ratings.")
        } else if let one = top.first {
            text += " " + String(localized: "*\(one)* got your highest rating.")
        }
        return text
    }

    /// "How's my goal going?": facts from the app with kind framing, no advice, no pace pressure.
    static func goalText(_ c: CompanionContext) -> String {
        if c.goal > 0 {
            if c.finishedThisYear >= c.goal {
                return String(localized: "You’ve finished **\(c.finishedThisYear) of \(c.goal) books** this year. Your goal is reached. What a lovely year of stories.")
            }
            return String(localized: "You’ve finished **\(c.finishedThisYear) of \(c.goal) books** this year. What a lovely year of stories.")
        }
        if c.finishedThisYear == 0 {
            return String(localized: "Some months are for living, not reading. Your books will wait for you.")
        }
        return String(localized: "You’ve finished **\(c.finishedThisYear) books** so far this year. What a lovely year of stories.")
    }

    /// The reader asked for a reread ("something comforting to reread", "a book I loved").
    static func asksReread(_ question: String) -> Bool {
        let q = question.lowercased()
        return ["reread", "re-read", "read again", "a book i loved", "one of my favourites", "one of my favorites"].contains { q.contains($0) }
    }
}
