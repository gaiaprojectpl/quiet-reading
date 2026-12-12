import SwiftUI
import SwiftData
import os

/// Flow 12 · Reading companion. Settings keys (Companion & privacy).
nonisolated enum CompanionKeys {
    static let enabled = "companionEnabled"          // set by the consent screen
    static let includeNotes = "companionIncludeNotes"
    /// Off by default: Astrid may use the reader's first name and "About me" from their profile.
    static let includeProfile = "companionIncludeProfile"
    static let nudge = "companionNudge"              // one Home card near the end of a book
    static let historyDays = "companionHistoryDays"  // 30 (default), 7, 0 = don't keep
    static let notForMe = "companionNotForMe"        // titles the reader turned down
    static let nudgeDismissed = "companionNudgeDismissed"
    static let leftPane = ProfileKeys.leftHanded   // one reading-hand setting (Profile & Settings › Reading hand)
}

/// One turn in the conversation.
struct CompanionMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case me, companion }
    enum Status: String, Codable { case done, streaming, failed }

    var id = UUID()
    var role: Role
    var text: String
    var picks: [CompanionPick] = []
    var followUps: [String] = []
    var showGoal = false
    var status: Status = .done
    var date = Date.now
    var feedback: Int = 0   // 1 helpful, -1 not helpful
    /// Astrid offered book ideas and waits for a yes (persona v0.3: offer once, cards only after yes).
    var offersBooks: Bool? = nil
    /// Astrid asked her one question before suggesting ("cosy, or a bit more adventure?").
    var askedPreference: Bool? = nil
    /// Astrid asked "Would you like to add it to your Want to read?" about her one card: a typed yes adds it.
    var offersAdd: Bool? = nil
}

/// A real book suggested inside an answer (Chat book card). Always from the catalogue.
struct CompanionPick: Identifiable, Codable, Equatable {
    enum State: String, Codable { case open, added, notForMe }
    var id: String
    var title: String
    var author: String
    var pageCount: Int?
    var isbn: String?
    var coverURL: URL?
    var reason: String
    var state: State = .open
    /// Already on the reader's Want to read list: shown first, "Open book" instead of "Add".
    var onWantToRead: Bool? = nil
}

/// The conversation, its state and the companion's settings. Lives for the app session;
/// the chat text is kept on this phone for the chosen number of days.
@Observable
final class CompanionStore {
    enum Phase: Equatable { case idle, thinking, answering }
    enum Availability: Equatable { case available, notEligible, appleIntelligenceOff, notReady, needsNewerIOS }

    var messages: [CompanionMessage] = []
    var phase: Phase = .idle
    /// The reader said no to an offer of book ideas: don't offer again in this conversation.
    private var declinedOffer = false
    /// The last shelf request, so "More like these" / "Something shorter" / "Something different" build on it.
    private var lastPickerRequest: AstridPicker.Request?
    var isOpen = false
    /// Screens with buttons pinned to the bottom (Explore › book preview) hide the floating button.
    var buttonHidden = false
    /// A question to ask as soon as the chat opens (Home nudge, starters from elsewhere).
    var pendingPrompt: String?
    private(set) var availability: Availability = .available
    private var task: Task<Void, Never>?
    private var engine: AnyObject?

    init() {
        load()
        availability = CompanionEngineFactory.availability()
    }

    /// Stored (observable) so the consent screen switches to the chat straight away.
    var isEnabled: Bool = UserDefaults.standard.bool(forKey: CompanionKeys.enabled) {
        didSet { UserDefaults.standard.set(isEnabled, forKey: CompanionKeys.enabled) }
    }

    func refreshAvailability() { availability = CompanionEngineFactory.availability() }

    /// Guided Astrid: no on-device AI here (or it's off / still getting ready), so she works with tap choices.
    var isGuided: Bool { availability != .available }

    // MARK: Asking

    func send(_ text: String, books: [Book], goal: Int) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, phase == .idle else { return }
        messages.append(CompanionMessage(role: .me, text: question))
        if tasteStep != nil && !isGuided { answerTaste(question); return }
        if isGuided { tasteStep = nil; runGuided(question, books: books, goal: goal); return }
        run(question, books: books, goal: goal)
    }

    // MARK: Getting to know you (Kaja, 30 Nov)

    /// Astrid's short "getting to know you" in the first chat: 0 = may I ask?, 1 genres, 2 books & authors,
    /// 3 not for you, 4 places & films. nil = not running. Every answer goes to Profile › Your reading taste.
    var tasteStep: Int? {
        didSet { UserDefaults.standard.set(tasteStep ?? -1, forKey: "tasteStep") }
    }

    /// First chat, nothing known yet: ask once, gently, and let the reader skip.
    func startGettingToKnow() {
        let d = UserDefaults.standard
        // Guided Astrid can't take typed answers, so the questions wait for a phone with on-device AI.
        guard !isGuided, messages.isEmpty, !d.bool(forKey: ReadingTaste.asked), ReadingTaste.isEmpty else { return }
        d.set(true, forKey: ReadingTaste.asked)
        tasteStep = 0
        messages.append(CompanionMessage(role: .companion,
            text: String(localized: "Before we start, may I ask a few quick things about what you like to read? It helps me find books you’ll love. You can skip any of it and add it later in your profile."),
            followUps: [String(localized: "Yes, ask me"), String(localized: "Skip for now")]))
        save()
    }

    private func answerTaste(_ answer: String) {
        let l = answer.lowercased()
        let step = tasteStep ?? 0
        // "No sad endings" answers the "rather not read" question; it isn't a "no" to the question.
        let skipped = ["skip", "not now", "no thanks", "no thank you", "maybe later", "pass", "next"].contains { l.contains($0) }
            || (step != 3 && CompanionConversation.classify(answer) == .no)
        let d = UserDefaults.standard
        // An insult or sexual message is never saved as a taste answer; the question stays open.
        if CompanionSafety.crossesLine(answer) {
            reply(CompanionSafety.boundaryLine)
            return
        }
        if step == 0 && skipped {
            tasteStep = nil
            reply(String(localized: "Of course. You can tell me any time, or add it in your profile. Where shall we start?"))
            return
        }
        if !skipped {
            switch step {
            case 1:
                let found = ReadingTaste.genres(in: answer)
                if !found.isEmpty { ReadingTaste.save(genres: found) }
                // Words that aren't genres ("books that make me cry") still help: keep them with favourites.
                if found.isEmpty { d.set(answer, forKey: ReadingTaste.favourites) }
            case 2: d.set([ReadingTaste.text(ReadingTaste.favourites), answer].compactMap { $0 }.joined(separator: "; "), forKey: ReadingTaste.favourites)
            case 3: d.set(answer, forKey: ReadingTaste.avoid)
            case 4: d.set(answer, forKey: ReadingTaste.worlds)
            default: break
            }
        }
        let next = step + 1
        let skip = String(localized: "Skip")
        switch next {
        case 1:
            tasteStep = 1
            reply(String(localized: "Lovely. Which kinds of books do you enjoy most?"),
                  follow: [String(localized: "Fantasy"), String(localized: "Literary"), String(localized: "Mystery"), skip])
        case 2:
            tasteStep = 2
            reply(String(localized: "Are there books or authors you’ve loved? A few names are plenty."), follow: [skip])
        case 3:
            tasteStep = 3
            reply(String(localized: "Is there anything you’d rather not read?"),
                  follow: [String(localized: "No sad endings"), String(localized: "No horror"), skip])
        case 4:
            tasteStep = 4
            reply(String(localized: "Last one, just for fun: places you’d love to visit, or films and series you love? I can find books set there, or with the same feeling."),
                  follow: [skip])
        default:
            tasteStep = nil
            var m = CompanionMessage(role: .companion,
                text: String(localized: "Thank you. I’ve saved this in your profile, where you can change it any time. Shall I find your next book?"))
            m.offersBooks = true
            append(m)
            save()
        }
    }

    private func reply(_ text: String, follow: [String] = []) {
        append(CompanionMessage(role: .companion, text: text, followUps: follow))
        save()
    }

    /// The card a typed "yes" would add: Astrid's last answer asked to add its one open card.
    var pendingAdd: (CompanionPick, CompanionMessage)? {
        guard let last = messages.last, last.role == .companion, last.offersAdd == true,
              last.picks.count == 1, let pick = last.picks.first, pick.state == .open else { return nil }
        return (pick, last)
    }

    /// "Yes" to adding her one card: the reader's words, then a short thank-you (the view saves the book).
    func confirmAdd(_ text: String, title: String) {
        messages.append(CompanionMessage(role: .me, text: text))
        messages.append(CompanionMessage(role: .companion, text: String(localized: "Lovely choice. *\(title)* is waiting on your Want to read list.")))
        save()
    }

    /// "Not sent · Tap to try again".
    func retry(_ message: CompanionMessage, books: [Book], goal: Int) {
        guard let i = messages.firstIndex(of: message) else { return }
        messages[i].status = .done
        if i + 1 < messages.count, messages[i + 1].status == .failed { messages.remove(at: i + 1) }
        run(message.text, books: books, goal: goal)
    }

    func stop() {
        task?.cancel()
        task = nil
        if let last = messages.indices.last, messages[last].status == .streaming { messages[last].status = .done }
        phase = .idle
    }

    /// Guided Astrid: one tap, one answer from `GuidedAstrid` (no model).
    private func runGuided(_ choice: String, books: [Book], goal: Int) {
        phase = .thinking
        let context = CompanionContext(books: books, goal: goal, includeNotes: false, includeProfile: false,
                                       notForMe: notForMe, liked: [])
        let previous = lastPickerRequest
        task = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            let (message, request) = await GuidedAstrid.answer(choice, context: context, previous: previous)
            guard let self, !Task.isCancelled else { return }
            if let request { self.lastPickerRequest = request }
            self.append(message)
            self.phase = .idle
            self.save()
        }
    }

    private func run(_ question: String, books: [Book], goal: Int) {
        phase = .thinking
        // 👍 / 👎 shape the next answers: picks from helpful answers are "liked", from unhelpful ones "not for me".
        let liked = messages.filter { $0.feedback == 1 }.flatMap { $0.picks.map(\.title) }
        let disliked = messages.filter { $0.feedback == -1 }.flatMap { $0.picks.map(\.title) }
        let context = CompanionContext(books: books, goal: goal,
                                       includeNotes: UserDefaults.standard.bool(forKey: CompanionKeys.includeNotes),
                                       includeProfile: UserDefaults.standard.bool(forKey: CompanionKeys.includeProfile),
                                       notForMe: notForMe + disliked, liked: liked)
        task = Task { [weak self] in
            guard let self else { return }
            do {
                // Persona v0.3 · natural answers first (greetings, who are you, thanks, goals): no model, no cards.
                let intent = CompanionConversation.classify(question)
                let lastAstrid = messages.dropLast().last { $0.role == .companion }
                if intent == .no, lastAstrid?.offersBooks == true { declinedOffer = true }
                let alreadyAsked = lastAstrid?.askedPreference == true
                // v0.4 · "Is it good?": what readers say, from catalogue data only (never her own opinion).
                if case .opinion(let named) = intent,
                   let title = named ?? CompanionStore.bookInTalk(question: question, last: lastAstrid?.text, context: context) {
                    append(await AstridReaders.answer(title: title, context: context))
                    phase = .idle
                    save()
                    return
                }
                if !(intent == .vagueRequest && alreadyAsked),
                   let local = CompanionConversation.reply(to: intent, context: context,
                                                           includeNotes: UserDefaults.standard.bool(forKey: CompanionKeys.includeNotes),
                                                           includeProfile: UserDefaults.standard.bool(forKey: CompanionKeys.includeProfile)) {
                    try await Task.sleep(for: .milliseconds(500))
                    append(local)
                    phase = .idle
                    save()
                    return
                }
                // Suggest only when asked, after a yes to an offer, or right after her one question.
                let yesToOffer = intent == .yes && lastAstrid?.offersBooks == true
                let answeringHerQuestion = alreadyAsked
                let mode: CompanionConversation.Mode = (yesToOffer || answeringHerQuestion || intent == .vagueRequest)
                    ? .suggest(rereads: CompanionConversation.asksReread(question))
                    : .converse(mayOffer: !declinedOffer)
                // Suggestions from Astrid's shelf first: reliable real books that fit the request and the reader's
                // favourites, persona wording, fast, and they work without Apple Intelligence.
                let wantsBooks: Bool = { if case .suggest = mode { return true }; return AstridPicker.asksForBooks(question) }()
                if wantsBooks || yesToOffer {
                    let basis = yesToOffer ? question + " " + (lastAstrid?.text ?? "") : (answeringHerQuestion ? question + " " + (lastAstrid?.text ?? "") : question)
                    let request = AstridPicker.request(from: basis, previous: lastPickerRequest)
                    if let (message, used) = await AstridPicker.suggest(question, context: context, request: request,
                                                                        rereads: CompanionConversation.asksReread(question)) {
                        append(message)
                        lastPickerRequest = used
                        phase = .idle
                        save()
                        return
                    }
                }
                if availability != .available {
                    append(CompanionFallback.unavailable(availability))
                    phase = .idle
                    save()
                    return
                }
                var reply = CompanionMessage(role: .companion, text: "", status: .streaming)
                var asked = yesToOffer ? String(localized: "Yes, please suggest a few books.") + " (" + (lastAstrid?.text ?? "") + ")" : question
                // Book talk: real facts about the book being discussed, so her "one small thought" is true.
                if case .converse = mode, let title = CompanionStore.bookInTalk(question: question, last: lastAstrid?.text, context: context),
                   let facts = await CompanionStore.facts(about: title) {
                    asked += "\n\n(Facts about *\(title)* from the catalogue, use at most one small one and never spoil beyond what the reader said: \(facts))"
                }
                let stream = try CompanionEngineFactory.engine(&engine).answer(asked, context: context, history: Array(messages.suffix(6)), mode: mode)
                for try await partial in stream {
                    if Task.isCancelled { break }
                    reply.text = CompanionText.sanitize(partial.text)
                    // Reduce Motion: the whole answer appears at once (no streaming).
                    if UIAccessibility.isReduceMotionEnabled && !partial.isFinal { continue }
                    if phase == .thinking, !reply.text.isEmpty {
                        phase = .answering
                        messages.append(reply)
                    } else if let i = messages.firstIndex(where: { $0.id == reply.id }) {
                        messages[i].text = reply.text
                    }
                    if partial.isFinal, let i = messages.firstIndex(where: { $0.id == reply.id }) {
                        messages[i].picks = partial.picks
                        messages[i].text = CompanionText.matchCount(messages[i].text, picks: partial.picks.count)
                        messages[i].followUps = partial.followUps
                        messages[i].showGoal = partial.showGoal
                        messages[i].offersBooks = partial.offersBooks
                        messages[i].status = .done
                        if messages[i].picks.isEmpty {
                            // No cards: no "Here are two…" lines, and talk stays short (at most 4 sentences).
                            messages[i].text = CompanionText.talk(messages[i].text)
                        }
                        if messages[i].text.isEmpty { messages[i].text = String(localized: "Here’s what I found. I hope you enjoy them.") }
                    }
                }
                if !messages.contains(where: { $0.id == reply.id }) {
                    append(CompanionMessage(role: .companion, text: String(localized: "I couldn’t find a good answer to that. Would you ask me another way?")))
                }
            } catch is CancellationError {
            } catch let error as CompanionError {
                append(CompanionMessage(role: .companion, text: error.message))
            } catch {
                Logger(subsystem: "app.quietreading", category: "companion").error("Companion failed: \(String(describing: error), privacy: .public)")
                // Flow 12 › Something went wrong: the question stays, marked "Not sent".
                if let last = messages.lastIndex(where: { $0.role == .me }) {
                    messages.append(CompanionMessage(role: .companion, text: String(localized: "Something went wrong on my side. Your message is saved; shall I try again?"), status: .failed))
                    messages[last].status = .failed
                }
                engine = nil   // start a fresh session next time
            }
            phase = .idle
            save()
        }
    }

    /// The book being talked about: named in the question, or in Astrid's last message ("You finished *X*…").
    static func bookInTalk(question: String, last: String?, context: CompanionContext) -> String? {
        let all = context.finished + context.reading + context.wantToRead
        let q = CompanionContext.key(question)
        if let named = all.first(where: { q.contains(CompanionContext.key($0.title)) && $0.title.count > 3 }) { return named.title }
        if let last, let r = last.range(of: #"\*([^*]+)\*"#, options: .regularExpression) {
            return String(last[r]).replacingOccurrences(of: "*", with: "")
        }
        return nil
    }

    /// First sentences of a book's description (Open Library, Google Books), at most ~280 characters.
    static func facts(about title: String) async -> String? {
        guard let book = try? await ExploreCatalog.search(text: title, filters: ExploreFilters(language: .any), sort: .bestMatch, limit: 1).books.first,
              CompanionContext.key(book.title).hasPrefix(CompanionContext.key(title).prefix(8)),
              let about = await ExploreCatalog.description(for: book) else { return nil }
        var out = ""
        for sentence in about.components(separatedBy: ". ") where out.count + sentence.count < 280 { out += sentence + ". " }
        return out.isEmpty ? String(about.prefix(280)) : out.trimmingCharacters(in: .whitespaces)
    }

    private func append(_ m: CompanionMessage) {
        messages.append(m)
    }

    // MARK: Picks & feedback

    var notForMe: [String] {
        get { UserDefaults.standard.stringArray(forKey: CompanionKeys.notForMe) ?? [] }
        set { UserDefaults.standard.set(Array(newValue.suffix(50)), forKey: CompanionKeys.notForMe) }
    }

    func setPick(_ pick: CompanionPick, in message: CompanionMessage, state: CompanionPick.State) {
        guard let m = messages.firstIndex(where: { $0.id == message.id }),
              let p = messages[m].picks.firstIndex(where: { $0.id == pick.id }) else { return }
        messages[m].picks[p].state = state
        if state == .notForMe {
            notForMe.append(pick.title)
            // Astrid · key line "Not for me" (only once per answer).
            if !messages[m].picks.contains(where: { $0.state == .notForMe && $0.id != pick.id }) {
                messages.insert(CompanionMessage(role: .companion, text: String(localized: "Thank you for telling me. I’ll remember that and find something different.")), at: m + 1)
            }
        }
        save()
    }

    func rate(_ message: CompanionMessage, _ value: Int) {
        guard let i = messages.firstIndex(where: { $0.id == message.id }) else { return }
        messages[i].feedback = messages[i].feedback == value ? 0 : value
        save()
    }

    // MARK: History (kept on this phone only)

    private static var url: URL { URL.applicationSupportDirectory.appending(path: "companion-chat.json") }

    private var keepDays: Int {
        let d = UserDefaults.standard.object(forKey: CompanionKeys.historyDays) as? Int
        return d ?? 30
    }

    func save() {
        guard keepDays > 0 else { return }
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        let kept = messages.filter { $0.status != .streaming }
        if let data = try? JSONEncoder().encode(kept) { try? data.write(to: Self.url, options: .atomic) }
    }

    private func load() {
        guard let data = try? Data(contentsOf: Self.url),
              let saved = try? JSONDecoder().decode([CompanionMessage].self, from: data) else { return }
        let cutoff = Date.now.addingTimeInterval(-Double(keepDays) * 86_400)
        messages = keepDays > 0 ? saved.filter { $0.date >= cutoff } : []
    }

    func deleteHistory() {
        stop()
        messages = []
        declinedOffer = false
        lastPickerRequest = nil
        engine = nil
        try? FileManager.default.removeItem(at: Self.url)
    }

    /// Ends the chat when the companion is turned off.
    func turnOff() {
        deleteHistory()
        isEnabled = false
        isOpen = false
    }
}

/// What the companion knows about the reader. Titles, authors, ratings, moods and progress only:
/// never the email, photo or location. Notes, and the first name + "About me", only when the reader turns them on.
nonisolated struct CompanionContext: Sendable {
    struct Line: Sendable { let title: String; let author: String; let stars: Double?; let moods: [String]; let pages: Int? }
    let finished: [Line]
    let reading: [Line]
    let wantToRead: [Line]
    let notes: [String]
    let notForMe: [String]
    let finishedThisYear: Int
    let goal: Int
    let year: Int
    let perMonth: Double
    let onPaceFor: Int
    let pagesLeftInCurrent: Int?
    let currentTitle: String?
    /// Books Astrid must never suggest: read, reading now, didn't finish, "Not for me" (by title key).
    let excludedKeys: Set<String>
    /// Books on Want to read: allowed, and shown first when they fit.
    let wantToReadKeys: Set<String>
    /// "on page 120 of 340" for the book being read now (spoiler line).
    let currentPageLine: String?
    /// The page they're on in the Reading now book (nil before they start).
    let currentPage: Int?
    /// Same rule as `excludedKeys`, by Open Library work (catches other editions and translations).
    let excludedWorkKeys: Set<String>
    /// The next unread book in series the reader is reading or finished (from the series cache).
    struct NextInSeries: Sendable, Equatable { let title: String; let author: String; let seriesName: String; let number: Double; let onShelf: Bool }
    let seriesNext: [NextInSeries]
    /// Series id → book numbers the reader read, is reading or put down (to keep series order).
    let readInSeries: [String: Set<Double>]
    let liked: [String]
    /// This year's finished books with the highest ratings ("How is my reading year going?").
    let topThisYear: [String]
    /// Profile › Your reading taste (genres, favourites, not for you, places and films), when filled in.
    let taste: String?
    /// First name, only with "Include my profile" on.
    let firstName: String?
    /// "About me" from the profile, only with "Include my profile" on.
    let about: String?

    @MainActor init(books: [Book], goal: Int, includeNotes: Bool, includeProfile: Bool = false, notForMe: [String], liked: [String] = []) {
        self.liked = liked
        taste = ReadingTaste.summary
        let d = UserDefaults.standard
        let first = d.string(forKey: ProfileKeys.name)?.split(separator: " ").first.map(String.init)
        firstName = includeProfile ? first.flatMap { $0.isEmpty ? nil : $0 } : nil
        about = includeProfile ? d.string(forKey: ProfileKeys.about).flatMap { $0.isEmpty ? nil : String($0.prefix(200)) } : nil
        let stats = ReadingStats(books: books)
        func line(_ b: Book) -> Line {
            Line(title: b.title, author: b.author, stars: b.stars ?? b.rating.map(Double.init), moods: b.moods, pages: b.pageCount)
        }
        finished = stats.finished.sorted { ($0.stars ?? 0, $0.dateFinished ?? .distantPast) > ($1.stars ?? 0, $1.dateFinished ?? .distantPast) }
            .prefix(25).map(line)
        let readingBooks = books.filter { $0.status == .reading }.sorted { $0.lastUpdated > $1.lastUpdated }
        reading = readingBooks.map(line)
        wantToRead = books.filter { $0.status == .toRead }.prefix(10).map(line)
        notes = includeNotes ? books.flatMap { $0.sessions.compactMap(\.note) }.suffix(10).map { String($0.prefix(160)) } : []
        self.notForMe = notForMe
        let thisYear = Calendar.current.component(.year, from: .now)
        topThisYear = stats.finished.filter { $0.dateFinished.map { Calendar.current.component(.year, from: $0) == thisYear } ?? false }
            .filter { ($0.stars ?? 0) >= 4 }
            .sorted { ($0.stars ?? 0, $0.dateFinished ?? .distantPast) > ($1.stars ?? 0, $1.dateFinished ?? .distantPast) }
            .prefix(2).map(\.title)
        let g = stats.goal(goal, year: stats.currentYear)
        finishedThisYear = g.done
        self.goal = goal
        year = stats.currentYear
        perMonth = g.perMonth
        onPaceFor = g.onPaceFor
        currentTitle = readingBooks.first?.title
        pagesLeftInCurrent = readingBooks.first.flatMap { b in b.pageCount.map { max(0, $0 - b.currentPage) } }
        excludedKeys = Set(books.filter { $0.status != .toRead }.map { CompanionContext.key($0.title) })
            .union(notForMe.map { CompanionContext.key($0) })
        wantToReadKeys = Set(books.filter { $0.status == .toRead }.map { CompanionContext.key($0.title) })
        excludedWorkKeys = Set(books.filter { $0.status != .toRead }.compactMap(\.workKey))
        var read: [String: Set<Double>] = [:]
        for b in books where b.status != .toRead { if let id = b.seriesID, let n = b.seriesNumber { read[id, default: []].insert(n) } }
        readInSeries = read
        var nexts: [NextInSeries] = []
        for b in books.filter({ $0.seriesID != nil && ($0.status == .read || $0.status == .reading) })
            .sorted(by: { $0.lastUpdated > $1.lastUpdated }) where nexts.count < 2 {
            if let n = SeriesGuide.next(after: b, in: books) {
                let line = NextInSeries(title: n.title, author: n.author, seriesName: n.seriesName, number: n.number, onShelf: n.onShelf != nil)
                if !nexts.contains(line) { nexts.append(line) }
            }
        }
        seriesNext = nexts
        currentPage = readingBooks.first.flatMap { $0.currentPage > 0 ? $0.currentPage : nil }
        currentPageLine = readingBooks.first.map { b in
            b.currentPage > 0 ? "on page \(b.currentPage)" + (b.pageCount.map { " of \($0)" } ?? "") : "just starting"
        }
    }

    nonisolated static func key(_ title: String) -> String {
        title.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// The model returns a small Markdown subset; anything outside it is removed before display
/// (headings, emoji, links, code, tables, exclamation marks).
enum CompanionText {
    /// Books can be dropped when the catalogue can't confirm them, so make "two/three books" match the cards shown.
    static func matchCount(_ text: String, picks: Int) -> String {
        guard picks > 0 else { return text }
        let words = [1: "one", 2: "two", 3: "three", 4: "four", 5: "five"]
        guard let right = words[picks] else { return text }
        var out = text
        for (n, w) in words where n != picks {
            for form in [w, w.capitalized] {
                let replacement = form == w ? right : right.capitalized
                out = out.replacingOccurrences(of: "**\(form) ", with: "**\(replacement) ")
                out = out.replacingOccurrences(of: "\(form) ", with: "\(replacement) ", options: [], range: out.range(of: "\(form) "))
            }
        }
        if picks == 1 {
            for (a, b) in [("books", "book"), ("tales", "tale"), ("stories", "story"), ("standalones", "standalone"), ("reads", "read"),
                           ("companions", "companion"), ("paths", "path"), ("picks", "pick"), ("novels", "novel"), ("choices", "choice"),
                           ("They carry", "It carries"), ("they carry", "it carries"), ("It carry", "It carries"), ("Both share", "It shares"),
                           ("Both", "It"), ("both", "it")] {
                out = out.replacingOccurrences(of: " \(a) ", with: " \(b) ").replacingOccurrences(of: " \(a)**", with: " \(b)**")
                    .replacingOccurrences(of: "\(a) ", with: "\(b) ", options: .anchored)
            }
        }
        if picks == 1, let regex = try? NSRegularExpression(pattern: #"\*\*one ([^*]*?)([a-z]+[^s])s\*\*"#, options: .caseInsensitive) {
            // "**one quiet pieces**" → "**one quiet piece**" (any plural noun at the end of the bold phrase).
            let ns = out as NSString
            out = regex.stringByReplacingMatches(in: out, range: NSRange(location: 0, length: ns.length), withTemplate: "**one $1$2**")
        }
        if picks == 1 {
            // One book: "Here are **one** quiet tale… It carry" → "Here is **one** quiet tale… It carries".
            for (a, b) in [("Here are **one", "Here is **one"), ("There are **one", "There is **one"), ("Here are one", "Here is one"),
                           ("There are one", "There is one"), ("It carry ", "It carries "), ("It offer ", "It offers "),
                           ("It share ", "It shares "), ("It feel ", "It feels "), ("It bring ", "It brings "), ("It have ", "It has "),
                           ("It end ", "It ends "), ("It hold ", "It holds "), ("It move ", "It moves ")] {
                out = out.replacingOccurrences(of: a, with: b)
            }
        }
        return out
    }

    /// A reply without book cards: drop sentences that announce books ("Here are **two**…"), keep 4 sentences at most.
    static func talk(_ text: String) -> String {
        let regex = try? NSRegularExpression(pattern: #"[^.?]+[.?]+"#)
        let ns = text as NSString
        var sentences = (regex?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? [])
            .map { ns.substring(with: $0.range).trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !sentences.isEmpty else { return text }
        sentences.removeAll { s in let l = s.lowercased(); return l.hasPrefix("here are") || l.hasPrefix("here is") || l.hasPrefix("here’s") || l.hasPrefix("both ") }
        if sentences.count > 4 {
            // Keep the first three and a question if there is one.
            let question = sentences.dropFirst(3).first { $0.hasSuffix("?") }
            sentences = Array(sentences.prefix(3)) + (question.map { [$0] } ?? [])
        }
        return sentences.joined(separator: " ")
    }

    static func unboldLong(_ line: String) -> String {
        var out = line
        let regex = try? NSRegularExpression(pattern: #"\*\*([^*]+)\*\*"#)
        let ns = line as NSString
        for m in (regex?.matches(in: line, range: NSRange(location: 0, length: ns.length)) ?? []).reversed() {
            let inner = ns.substring(with: m.range(at: 1))
            if inner.split(separator: " ").count > 5 {
                out = (out as NSString).replacingCharacters(in: m.range, with: inner)
            }
        }
        return out
    }

    static func sanitize(_ s: String) -> String {
        // Astrid never swears or says anything explicit: such a reply is replaced (CompanionSafety).
        if CompanionSafety.isUnsafe(s) { return CompanionSafety.fallbackLine }
        var lines: [String] = []
        for raw in s.components(separatedBy: "\n") {
            var l = raw
            if l.trimmingCharacters(in: .whitespaces).hasPrefix("#") { l = l.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespaces) }
            if l.contains("|") && l.filter({ $0 == "|" }).count >= 2 { continue }      // tables
            if l.hasPrefix("```") { continue }
            // Internal fields must never show (ids, field names).
            let low = l.lowercased().trimmingCharacters(in: .whitespaces)
            if low.hasPrefix("picks") || low.hasPrefix("followups") || low.hasPrefix("follow-ups") || low.hasPrefix("showgoal") { break }
            l = l.replacingOccurrences(of: #"\s*\[?\bc\d+\b\]?"#, with: "", options: .regularExpression)
            l = l.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
            l = l.replacingOccurrences(of: "!", with: ".")
            l = String(l.unicodeScalars.filter { !($0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x2000)) }.map(Character.init))
            // Bold is for short key facts only: unbold anything longer than 5 words.
            l = unboldLong(l)
            l = l.replacingOccurrences(of: "  ", with: " ")
            lines.append(l)
        }
        return lines.joined(separator: "\n").replacingOccurrences(of: "\n\n\n", with: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Answers that don't need the model (numbers always come from the app), and calm
/// explanations when the on-device model isn't available.
enum CompanionFallback {
    static func unavailable(_ a: CompanionStore.Availability) -> CompanionMessage {
        let text: String
        switch a {
        case .appleIntelligenceOff:
            text = String(localized: "I run on Apple Intelligence. Whenever you’re ready, turn it on in iPhone Settings › Apple Intelligence & Siri and come back. Everything else in Quiet Reading works as usual.")
        case .notReady:
            text = String(localized: "I’m still getting ready on your iPhone. This can take a few minutes after Apple Intelligence is turned on. Take your time.")
        case .needsNewerIOS, .notEligible:
            text = String(localized: "On this iPhone I can tell you how your reading year is going. Talking about books needs an Apple Intelligence iPhone, I’m sorry to say.")
        case .available:
            text = ""
        }
        return CompanionMessage(role: .companion, text: text, followUps: [String(localized: "How is my reading goal going?")])
    }
}

struct CompanionError: Error { let message: String }
