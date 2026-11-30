import Foundation

/// Persona v0.4 · "What readers think" (Kaja, 30 Nov): Astrid hasn't read books and has no opinions,
/// so "Is it good?" gets what readers say, attributed to readers, then a link to this reader's taste.
/// Data: for books on Astrid's shelf, `astrid-readers.json` (built from Hardcover reader ratings, mood tags and
/// character tags by tools/build_astrid_readers.py; no token in the app). Other books: Open Library ratings and
/// moods read from its subjects. When the data is thin she says so instead of guessing.
enum AstridReaders {
    struct View: Sendable {
        let book: ExploreBook
        let rating: Double?
        let ratingsCount: Int
        let moods: [String]
        var liked: [String] = []
        var disliked: [String] = []
        var enoughData: Bool { ratingsCount >= 20 && !moods.isEmpty }
        var mixed: Bool { (rating ?? 5) < 3.7 && ratingsCount >= 20 }
    }

    /// Catalogue tag → how readers describe a book.
    private static let tagWords: [String: String] = [
        "cosy": "cosy", "hopeful": "hopeful", "funny": "funny", "moving": "moving", "dark": "dark", "tense": "suspenseful",
        "thoughtful": "thoughtful", "gentle": "gentle", "magical": "magical", "adventure": "adventurous", "romance": "romantic",
    ]
    /// Open Library subject (lowercased, contains) → mood word, for books outside Astrid's shelf.
    private static let subjectWords: [(String, String)] = [
        ("suspense", "suspenseful"), ("gothic", "gothic"), ("humor", "funny"), ("humour", "funny"), ("psychological", "psychological"),
        ("atmospher", "atmospheric"), ("love stories", "romantic"), ("romance", "romantic"), ("adventure", "adventurous"),
        ("coming of age", "coming-of-age"), ("magic", "magical"), ("dystopia", "dystopian"), ("satire", "satirical"),
        ("friendship", "warm"), ("family", "family-centred"), ("war", "moving"), ("grief", "moving"),
    ]

    /// Hardcover reader data for Astrid's shelf (bundled; see tools/build_astrid_readers.py).
    private struct Stored: Decodable {
        let rating: Double?; let ratings_count: Int; let top_moods: [String]; let liked: [String]; let disliked: [String]; let enough_data: Bool
    }
    private static let stored: [String: Stored] = {
        guard let url = Bundle.main.url(forResource: "astrid-readers", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Stored].self, from: data)) ?? [:]
    }()

    static func view(of title: String) async -> View? {
        guard let book = try? await ExploreCatalog.search(text: title, filters: ExploreFilters(language: .any), sort: .bestMatch, limit: 1).books.first,
              CompanionContext.key(book.title).hasPrefix(CompanionContext.key(title).prefix(8)) else { return nil }
        if let s = stored[CompanionContext.key(book.title)] ?? stored[CompanionContext.key(title)], s.enough_data {
            return View(book: book, rating: s.rating, ratingsCount: s.ratings_count, moods: Array(s.top_moods.prefix(2)),
                        liked: s.liked, disliked: s.disliked)
        }
        var moods: [String] = []
        if let entry = AstridLibrary.all.first(where: { CompanionContext.key($0.title) == CompanionContext.key(book.title) }) {
            moods = entry.tagList.compactMap { tagWords[$0] }
        }
        if moods.count < 2 {
            let subjects = book.subjects.map { $0.lowercased() }
            for (s, w) in subjectWords where subjects.contains(where: { $0.contains(s) }) && !moods.contains(w) { moods.append(w) }
        }
        return View(book: book, rating: book.rating, ratingsCount: book.ratingsCount ?? 0, moods: Array(moods.prefix(2)))
    }

    /// The answer, following T09 / T28 / T29. At most one question, at the end.
    @MainActor
    static func answer(title: String, context c: CompanionContext) async -> CompanionMessage {
        let key = CompanionContext.key(title)
        // They've read it: their view first.
        if let mine = c.finished.first(where: { CompanionContext.key($0.title) == key }) {
            return CompanionMessage(role: .companion, text: String(localized: "You’ve read *\(mine.title)* yourself. What did you think of it?"))
        }
        guard let v = await view(of: title), v.enoughData else {
            let name = await view(of: title)?.book.title ?? title
            return CompanionMessage(role: .companion, text: String(localized: "I don’t have enough from other readers to say much about *\(name)*, and I’d rather not guess. What drew you to it?"))
        }
        let t = v.book.title
        let moods = v.moods.joined(separator: String(localized: " and "))
        var text = v.mixed
            ? String(localized: "Readers are a little divided on *\(t)*. Many describe it as **\(moods)**.")
            : String(localized: "Based on readers’ reviews and comments, *\(t)* is often described as **\(moods)**.")
        // Honest balance, from aggregated reader tags (T28 / T29): what many love, what some find.
        let loved = v.liked.prefix(2).joined(separator: String(localized: " and "))
        switch (loved.isEmpty, v.disliked.first) {
        case (false, let some?): text += " " + String(localized: "Many readers love \(loved), and some find \(some).")
        case (false, nil): text += " " + String(localized: "Many readers love \(loved).")
        case (true, let some?): text += " " + String(localized: "Some readers find \(some).")
        case (true, nil): if v.mixed { text += " " + String(localized: "Some find it isn’t quite for them.") }
        }
        if let r = v.rating {
            let count = v.ratingsCount >= 1000 ? (Double(v.ratingsCount) / 1000).formatted(.number.precision(.fractionLength(0...1))) + "k" : "\(v.ratingsCount)"
            text += " " + String(localized: "It’s rated **\(String(format: "%.1f", r))** by around \(count) readers.")
        }
        // Link to this reader: a 4★+ finished book that shares a feeling.
        let wanted = Set(v.moods)
        if let link = c.finished.first(where: { l in
            (l.stars ?? 0) >= 4 && (AstridLibrary.all.first { CompanionContext.key($0.title) == CompanionContext.key(l.title) }
                .map { !wanted.isDisjoint(with: $0.tagList.compactMap { tagWords[$0] }) } ?? !wanted.isDisjoint(with: l.moods.map { $0.lowercased() }))
        }), let stars = link.stars {
            let s = stars.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(stars))" : String(format: "%.1f", stars)
            text += " " + String(localized: "Since you gave *\(link.title)* \(s) stars, I think the mood might suit you.")
        }
        var m = CompanionMessage(role: .companion, text: text)
        if c.wantToReadKeys.contains(key) || c.wantToReadKeys.contains(CompanionContext.key(t)) {
            m.text += " " + String(localized: "It’s already waiting on your Want to read list.")
        } else if !c.excludedKeys.contains(CompanionContext.key(t)) {
            m.text += " " + String(localized: "Would you like to add it to your Want to read?")
            m.offersAdd = true
            m.picks = [CompanionPick(id: v.book.id, title: t, author: v.book.author, pageCount: v.book.pages, isbn: v.book.isbn,
                                     coverURL: v.book.coverURL, reason: "")]
        }
        return m
    }
}
