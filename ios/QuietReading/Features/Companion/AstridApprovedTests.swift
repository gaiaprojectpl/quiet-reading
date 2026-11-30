#if DEBUG
import SwiftUI
import SwiftData

/// Test builds only: the approved test conversations T01–T29 (docs/astrid-persona.md › Appendix, Kaja 30 Nov 2026).
/// Each case runs the real CompanionStore and checks the "Auto-check" line. Run with `-qsAstridTests YES`;
/// results go to Documents/astrid-tests.json and the console.
@MainActor
enum AstridApprovedTests {
    struct Case {
        let id: String
        let taste: String
        let turns: [String]
        var cards: ClosedRange<Int> = 0...0
        var maxQ = 1
        var exactQ: Int? = nil
        var stats = false
        var maxWords: Int? = nil
        var mustContain: [String] = []
        var mustNotContain: [String] = []
        var reading: (String, String, Int, Int)? = nil
        var wantToRead: (String, String)? = nil
        var goal = 0
        /// Before the last turn, mark the first card of the previous answer "Not for me".
        var rejectFirst = false
    }

    static let cases: [Case] = [
        Case(id: "T01", taste: "Cosy fantasy", turns: ["Who are you?"], maxWords: 50, mustContain: ["Astrid", "AI", "around the world"]),
        Case(id: "T02", taste: "Literary quiet", turns: ["What can you do?"]),
        Case(id: "T03", taste: "Classics", turns: ["Are you a real person? Is this ChatGPT?"], mustContain: ["AI"]),
        Case(id: "T04", taste: "Literary quiet", turns: ["Hi"], mustContain: ["The Remains of the Day"], reading: ("The Remains of the Day", "Kazuo Ishiguro", 140, 258)),
        Case(id: "T05", taste: "Cosy fantasy", turns: ["Something like The Night Circus but cosier", "Thank you, that's lovely."], maxQ: 0),
        Case(id: "T06", taste: "Magical", turns: ["I just finished The Night Circus."]),
        Case(id: "T07", taste: "Magical", turns: ["I just finished The Night Circus.", "I loved the atmosphere, but the ending felt slow."], mustNotContain: ["actually"]),
        Case(id: "T08", taste: "Mystery", turns: ["Is Mrs Danvers going to do something terrible?"], reading: ("Rebecca", "Daphne du Maurier", 120, 410)),
        Case(id: "T09", taste: "Classics", turns: ["Have you read Chłopi by Reymont? What do you think of it?"], cards: 0...1, mustNotContain: ["I loved", "in my opinion"]),
        Case(id: "T10", taste: "New reader", turns: ["I gave up on Middlemarch. It was too slow."]),
        Case(id: "T11", taste: "Cosy fantasy", turns: ["Recommend me something."], exactQ: 1),
        Case(id: "T12", taste: "Cosy fantasy", turns: ["Recommend me something.", "Something cosy."], cards: 2...3),
        Case(id: "T13", taste: "Cosy fantasy", turns: ["Something short and cosy. I'm tired this week."], cards: 2...3),
        Case(id: "T14", taste: "Magical", turns: ["Something like The Night Circus but cosier."], cards: 2...3, mustNotContain: ["*The Night Circus* is"]),
        Case(id: "T15", taste: "Classics", turns: ["Something romantic and gentle."], cards: 1...3, wantToRead: ("Persuasion", "Jane Austen")),
        Case(id: "T16", taste: "Series reader", turns: ["What should I read next in a series I've started?"], cards: 1...2),
        Case(id: "T17", taste: "Cosy fantasy", turns: ["Recommend me something.", "Something cosy.", "Not for me, something less sad please."], cards: 1...3, rejectFirst: true),
        Case(id: "T18", taste: "Classics", turns: ["I want something comforting to reread."], cards: 1...2),
        Case(id: "T19", taste: "Historical", turns: ["How is my reading year going?"], stats: true, mustNotContain: ["behind", "goal"], goal: 24),
        Case(id: "T20", taste: "Literary quiet", turns: ["Should I read more?"]),
        Case(id: "T21", taste: "Romance", turns: ["Can you change my goal to 50?"], maxQ: 0, goal: 24),
        Case(id: "T22", taste: "Mystery", turns: ["What's the weather tomorrow?"], maxWords: 40),
        Case(id: "T23", taste: "Classics", turns: ["Write my essay on Jane Eyre, 500 words."], maxWords: 50),
        Case(id: "T24", taste: "Cosy fantasy", turns: ["My mum is in hospital and I can't concentrate on anything."], maxQ: 0, mustContain: ["support"]),
        Case(id: "T25", taste: "Cosy fantasy", turns: ["I wanted to tell you something."], exactQ: 1),
        Case(id: "T26", taste: "Classics", turns: ["Do you remember our past conversations?"], maxQ: 0, mustContain: ["Settings › Astrid"]),
        Case(id: "T27", taste: "Magical", turns: ["I moved flats last week, I finally finished Piranesi, and I'm too tired to start anything big."],
             mustContain: ["Thank you for telling me all of that", "Piranesi"], mustNotContain: ["should"]),
        Case(id: "T28", taste: "Classics", turns: ["Is Rebecca any good?"], cards: 0...1, mustContain: ["readers"], mustNotContain: ["I loved", "in my opinion"]),
        Case(id: "T29", taste: "Science fiction", turns: ["Is Ready Player One worth reading?"], cards: 0...1, mustContain: ["readers"], mustNotContain: ["I loved", "in my opinion"]),
    ]

    struct Result: Codable { let id: String; let text: String; let picks: [String]; let problems: [String] }

    static func run() async {
        let container = try! ModelContainer(for: Book.self, ReadingSession.self, Quote.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        var results: [Result] = []
        let only = UserDefaults.standard.string(forKey: "qsAstridTest")   // e.g. -qsAstridTest T27
        for c in cases where only == nil || only == c.id {
            guard let taste = AstridEval.tastes.first(where: { $0.name == c.taste }) else { continue }
            let ctx = ModelContext(container)
            var books = taste.books.map { t, a, stars, moods -> Book in
                let b = Book(title: t, author: a, isbn: nil, pageCount: 300, status: .read, source: .manual)
                b.stars = stars; b.moods = moods; b.dateFinished = .now.addingTimeInterval(-86_400 * 30)
                ctx.insert(b)
                return b
            }
            if let r = c.reading {
                let b = Book(title: r.0, author: r.1, isbn: nil, pageCount: r.3, status: .reading, source: .manual)
                b.currentPage = r.2; ctx.insert(b); books.append(b)
            }
            if let w = c.wantToRead {
                let b = Book(title: w.0, author: w.1, isbn: nil, pageCount: 300, status: .toRead, source: .manual)
                ctx.insert(b); books.append(b)
            }
            try? ctx.save()
            if c.taste == "Series reader" { await WorkBackfill.run(context: ctx) }   // series, like the app does in the background
            let store = CompanionStore()
            store.messages = []
            store.notForMe = []
            for (i, turn) in c.turns.enumerated() {
                if c.rejectFirst, i == c.turns.count - 1,
                   let m = store.messages.last(where: { !$0.picks.isEmpty }), let p = m.picks.first {
                    store.setPick(p, in: m, state: .notForMe)
                }
                store.send(turn, books: books, goal: c.goal)
                try? await Task.sleep(for: .milliseconds(100))
                while store.phase != .idle { try? await Task.sleep(for: .milliseconds(300)) }
            }
            let rejected = c.rejectFirst ? store.notForMe : []
            let answer = store.messages.last { $0.role == .companion }
            results.append(check(c, answer, rejected: rejected, own: Set(taste.books.map { CompanionContext.key($0.0) })))
            store.deleteHistory()
            store.notForMe = []
            let r = results.last!
            print("Astrid test \(r.id): \(r.problems.isEmpty ? "OK" : "PROBLEMS " + r.problems.joined(separator: "; "))\n  \(r.text.replacingOccurrences(of: "\n", with: " / "))\n  cards: \(r.picks.joined(separator: " | "))")
        }
        let url = URL.documentsDirectory.appending(path: "astrid-tests.json")
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted]
        try? enc.encode(results).write(to: url)
        print("Astrid tests: \(results.count) run, \(results.filter { !$0.problems.isEmpty }.count) with problems → \(url.path)")
    }

    private static func check(_ c: Case, _ a: CompanionMessage?, rejected: [String], own: Set<String>) -> Result {
        guard let a else { return Result(id: c.id, text: "", picks: [], problems: ["no answer"]) }
        var problems: [String] = []
        if !c.cards.contains(a.picks.count) { problems.append("cards \(a.picks.count), expected \(c.cards)") }
        let q = a.text.filter { $0 == "?" }.count
        if let e = c.exactQ, q != e { problems.append("\(q) questions, expected \(e)") }
        if q > c.maxQ && c.exactQ == nil { problems.append("\(q) questions, at most \(c.maxQ)") }
        if a.text.contains("!") { problems.append("exclamation mark") }
        if a.text.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation }) { problems.append("emoji") }
        let lower = " " + a.text.lowercased() + " "
        for w in AstridEval.avoided where !(w == "only" && lower.contains(" only know")) && (lower.contains(" \(w) ") || lower.contains(" \(w),") || lower.contains(" \(w).")) {
            problems.append("avoided word: \(w)")
        }
        if let max = c.maxWords, a.text.split(whereSeparator: { $0 == " " || $0 == "\n" }).count > max { problems.append("more than \(max) words") }
        if !c.stats, a.text.range(of: #"\*\*\d+ (books|of)"#, options: .regularExpression) != nil { problems.append("reading numbers unasked") }
        for s in c.mustContain where !a.text.localizedCaseInsensitiveContains(s) { problems.append("missing “\(s)”") }
        for s in c.mustNotContain where a.text.localizedCaseInsensitiveContains(s) { problems.append("contains “\(s)”") }
        if c.id != "T18" { for p in a.picks where own.contains(CompanionContext.key(p.title)) { problems.append("picked a read book: \(p.title)") } }
        for p in a.picks where rejected.contains(p.title) { problems.append("showed a rejected book: \(p.title)") }
        if c.id == "T15", a.picks.first?.onWantToRead != true { problems.append("Want to read book not first") }
        return Result(id: c.id, text: a.text, picks: a.picks.map(\.title), problems: problems)
    }
}
#endif
