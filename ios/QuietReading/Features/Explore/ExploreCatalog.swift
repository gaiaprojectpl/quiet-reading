import Foundation

/// Flow 12 · Explore: finds books the reader doesn't know yet.
/// The catalogue is Open Library (free, no key, works out of the box): search, genre (subjects),
/// length, published year, author and language, sorted by how many readers want to read each book.
/// Google Books fills in a description when Open Library has none.
/// (Hardcover needs a personal token that can't ship in the app; it comes with the backend.)
nonisolated struct ExploreBook: Identifiable, Hashable, Sendable {
    /// Open Library work key, e.g. "/works/OL66554W".
    let id: String
    let title: String
    let author: String
    let year: Int?
    let pages: Int?
    let coverID: Int?
    let isbn: String?
    let rating: Double?
    let ratingsCount: Int?
    let subjects: [String]
    /// Open Library author keys ("OL23919A"), same order as the names.
    var authorKeys: [String] = []
    /// Whether Open Library has an English edition (nil = it doesn't say).
    var englishEdition: Bool? = nil

    /// The first author, as a page to open.
    var firstAuthor: ExploreAuthor? {
        guard let key = authorKeys.first, !author.isEmpty else { return nil }
        return ExploreAuthor(key: key, name: author.components(separatedBy: ", ").first ?? author)
    }

    var coverURL: URL? { coverID.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg") } }
    var largeCoverURL: URL? { coverID.flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-L.jpg") } }

    /// "Jane Austen · 1817 · 272 pages"
    var detailLine: String {
        [author.isEmpty ? nil : author, year.map(String.init), pages.map { String(localized: "\($0) pages") }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// Up to two of our genres that this book belongs to.
    var genres: [ExploreGenre] {
        let lower = subjects.map { $0.lowercased() }
        return ExploreGenre.allCases.filter { g in lower.contains { s in g.matchWords.contains { s.contains($0) } } }.prefix(2).map { $0 }
    }
}

/// An author to open from Explore (Open Library author key + name).
nonisolated struct ExploreAuthor: Hashable, Sendable {
    let key: String
    let name: String
}

/// What Open Library knows about an author: years, a short bio and a photo.
nonisolated struct ExploreAuthorInfo: Sendable {
    let bio: String?
    let born: String?
    let died: String?
    let photoID: Int?
    var photoURL: URL? { photoID.flatMap { URL(string: "https://covers.openlibrary.org/a/id/\($0)-M.jpg") } }
    /// "1775–1817", "Born 1948"
    var years: String? {
        func year(_ s: String?) -> String? { s?.split(separator: " ").last.map(String.init) }
        switch (year(born), year(died)) {
        case let (b?, d?): return "\(b)–\(d)"
        case let (b?, nil): return String(localized: "Born \(b)")
        default: return nil
        }
    }
}

nonisolated enum ExploreGenre: String, CaseIterable, Identifiable, Sendable {
    // Chip order: the most-read genres first, then the quieter corners.
    case fantasy, romance, mystery, thriller, scienceFiction, literary, historical, cosyMystery, youngAdult,
         classics, memoir, nonFiction, graphicNovels, horror, poetry, shortStories
    var id: String { rawValue }

    var title: String {
        switch self {
        case .fantasy: String(localized: "Fantasy")
        case .romance: String(localized: "Romance")
        case .mystery: String(localized: "Mystery")
        case .thriller: String(localized: "Thriller")
        case .scienceFiction: String(localized: "Sci-fi")
        case .literary: String(localized: "Literary")
        case .historical: String(localized: "Historical")
        case .cosyMystery: String(localized: "Cosy mystery")
        case .youngAdult: String(localized: "Young adult")
        case .classics: String(localized: "Classics")
        case .memoir: String(localized: "Memoir")
        case .nonFiction: String(localized: "Non-fiction")
        case .graphicNovels: String(localized: "Graphic novels")
        case .horror: String(localized: "Horror")
        case .poetry: String(localized: "Poetry")
        case .shortStories: String(localized: "Short stories")
        }
    }

    /// Open Library subject query for this genre (checked against real results, Nov 2026).
    var query: String {
        switch self {
        case .fantasy: "subject:fantasy"
        case .romance: "subject:romance"
        case .mystery: "(subject:mystery -subject:fantasy)"
        case .thriller: "subject:thriller"
        case .scienceFiction: "(subject_key:science_fiction -subject:fantasy -subject:horror)"
        case .literary: "subject:\"literary fiction\""
        case .historical: "subject_key:historical_fiction"
        case .cosyMystery: "subject:\"cozy mysteries\""
        case .youngAdult: "subject_key:young_adult_fiction"
        case .classics: "subject:classics"
        case .memoir: "subject:memoir"
        case .nonFiction: "subject_key:nonfiction"
        case .graphicNovels: "subject:\"graphic novels\""
        case .horror: "subject:\"horror fiction\""
        case .poetry: "subject:poetry"
        case .shortStories: "subject_key:short_stories"
        }
    }

    /// A search that is just a genre ("fantasy", "cosy mystery books", "sci-fi") → that genre (Kaja, 30 Nov).
    static func named(_ text: String) -> ExploreGenre? {
        var t = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        for tail in [" books", " book", " novels", " novel"] where t.hasSuffix(tail) { t = String(t.dropLast(tail.count)) }
        t = t.replacingOccurrences(of: "cozy", with: "cosy")
        let extra: [String: ExploreGenre] = ["science fiction": .scienceFiction, "scifi": .scienceFiction, "sci fi": .scienceFiction,
            "ya": .youngAdult, "comics": .graphicNovels, "graphic novel": .graphicNovels, "nonfiction": .nonFiction,
            "biography": .memoir, "autobiography": .memoir, "crime": .mystery, "detective": .mystery, "suspense": .thriller,
            "history": .historical, "historical fiction": .historical, "literary fiction": .literary, "poems": .poetry, "cosy mysteries": .cosyMystery]
        if let g = extra[t] { return g }
        return allCases.first { $0.title.lowercased() == t || $0.title.lowercased() + "s" == t }
    }

    /// Words that point to this genre in free text (Astrid's "what do you enjoy?").
    var matchWordsPublic: [String] { matchWords }

    fileprivate var matchWords: [String] {
        switch self {
        case .fantasy: ["fantasy"]
        case .romance: ["romance", "love stories"]
        case .mystery: ["mystery", "detective"]
        case .thriller: ["thriller", "suspense"]
        case .scienceFiction: ["science fiction"]
        case .literary: ["literary fiction"]
        case .historical: ["historical fiction"]
        case .cosyMystery: ["cozy myster", "cosy myster"]
        case .youngAdult: ["young adult"]
        case .classics: ["classic"]
        case .memoir: ["memoir", "autobiography"]
        case .nonFiction: ["nonfiction", "non-fiction", "biography"]
        case .graphicNovels: ["graphic novel", "comics"]
        case .horror: ["horror"]
        case .poetry: ["poetry", "poems"]
        case .shortStories: ["short stories"]
        }
    }
}

nonisolated struct ExploreFilters: Equatable, Sendable {
    enum Length: String, CaseIterable, Sendable { case any, under300, over300 }
    enum Published: String, CaseIterable, Sendable { case any, before1900, from1900, since2000 }
    /// Where typed words are looked for (Kaja, 30 Nov): everywhere, only titles, or only authors.
    enum SearchIn: String, CaseIterable, Sendable { case everything, title, author }
    /// Book languages (Open Library codes). The phone's own language comes first and is the default.
    enum Language: String, CaseIterable, Sendable {
        case english = "eng", polish = "pol", german = "ger", french = "fre", spanish = "spa", italian = "ita",
             portuguese = "por", dutch = "dut", swedish = "swe", danish = "dan", norwegian = "nor", czech = "cze",
             ukrainian = "ukr", japanese = "jpn", any = "any"

        var title: String {
            if self == .any { return String(localized: "Any language") }
            let two = ["eng": "en", "pol": "pl", "ger": "de", "fre": "fr", "spa": "es", "ita": "it", "por": "pt", "dut": "nl",
                       "swe": "sv", "dan": "da", "nor": "nb", "cze": "cs", "ukr": "uk", "jpn": "ja"][rawValue] ?? "en"
            return Locale(identifier: "en").localizedString(forLanguageCode: two)?.capitalized ?? rawValue
        }
        /// Two-letter code Open Library uses to pick the edition (`lang=`).
        var twoLetter: String {
            ["pol": "pl", "ger": "de", "fre": "fr", "spa": "es", "ita": "it", "por": "pt", "dut": "nl", "swe": "sv",
             "dan": "da", "nor": "no", "cze": "cs", "ukr": "uk", "jpn": "ja"][rawValue] ?? "en"
        }
        /// The phone's language when Explore knows it, otherwise English.
        static var device: Language {
            let code = Locale.current.language.languageCode?.identifier ?? "en"
            return allCases.first { $0 != .any && ($0.twoLetter == code || (code == "nb" && $0 == .norwegian)) } ?? .english
        }
        /// Chips order: the phone's language, English, then the rest, then Any.
        static var ordered: [Language] {
            let d = device
            return [d] + (d == .english ? [] : [.english]) + allCases.filter { $0 != d && $0 != .english && $0 != .any } + [.any]
        }
    }

    var genres: Set<ExploreGenre> = []
    var length: Length = .any
    var published: Published = .any
    var author: String? = nil
    var language: Language = .device
    var searchIn: SearchIn = .everything

    /// How many filters the reader chose (the phone's language is the default, not a filter).
    var count: Int {
        genres.count + (length == .any ? 0 : 1) + (published == .any ? 0 : 1) + (author == nil ? 0 : 1)
            + (language == .device ? 0 : 1) + (searchIn == .everything ? 0 : 1)
    }
    var isEmpty: Bool { count == 0 }

    fileprivate var clauses: [String] {
        var q = genres.sorted { $0.rawValue < $1.rawValue }.map(\.query)
        switch length {
        case .any: break
        case .under300: q.append("number_of_pages_median:[1 TO 299]")
        case .over300: q.append("number_of_pages_median:[300 TO *]")
        }
        switch published {
        case .any: break
        case .before1900: q.append("first_publish_year:[* TO 1899]")
        case .from1900: q.append("first_publish_year:[1900 TO 1999]")
        case .since2000: q.append("first_publish_year:[2000 TO *]")
        }
        if let author { q.append("author:\"\(author.replacingOccurrences(of: "\"", with: ""))\"") }
        if language != .any { q.append("language:\(language.rawValue)") }
        return q
    }
}

nonisolated enum ExploreSort: String, CaseIterable, Sendable {
    case bestMatch, mostRead, topRated, newest, oldest
    var title: String {
        switch self {
        case .bestMatch: String(localized: "Best match")
        case .mostRead: String(localized: "Most read")
        case .topRated: String(localized: "Top rated")
        case .newest: String(localized: "Newest")
        case .oldest: String(localized: "Oldest")
        }
    }
    fileprivate var param: String {
        switch self {
        case .bestMatch: ""
        case .mostRead: "readinglog"
        case .topRated: "rating"
        case .newest: "new"
        case .oldest: "old"
        }
    }
}

nonisolated enum ExploreError: Error, Sendable { case offline, failed }

nonisolated enum ExploreCatalog {
    struct Page: Sendable { let books: [ExploreBook]; let total: Int }

    /// `editions` = the best English edition (with `lang=en`): its title replaces an original-language work title.
    private static let fields = "key,title,author_name,author_key,first_publish_year,number_of_pages_median,cover_i,isbn,ratings_average,ratings_count,subject,editions,editions.title,editions.language,editions.cover_i"

    /// One page of results (20). `text` can be a title, author or ISBN.
    static func search(text: String, filters: ExploreFilters, sort: ExploreSort, page: Int = 1, limit: Int = 20) async throws -> Page {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var clauses = filters.clauses
        let digits = t.filter(\.isNumber)
        if let g = ExploreGenre.named(t), !filters.genres.contains(g) {
            clauses.insert(g.query, at: 0)   // typed a genre: search that genre, not the word
        } else if !t.isEmpty {
            if (digits.count == 10 || digits.count == 13), digits.count >= t.count - 4 { clauses.insert("isbn:\(digits)", at: 0) }
            else {
                let words = t.replacingOccurrences(of: ":", with: " ")
                switch filters.searchIn {
                case .everything: clauses.insert("(\(words))", at: 0)
                case .title: clauses.insert("title:(\(words))", at: 0)
                case .author: clauses.insert("author:(\(words))", at: 0)
                }
            }
        }
        if clauses.isEmpty { clauses = ["subject:fiction"] }
        // Browsing stays calm: very explicit dark romance and erotica only show up when searched for by name.
        let calm = t.isEmpty || ExploreGenre.named(t) != nil ? " " + calmExclusions : ""
        var c = URLComponents(string: "https://openlibrary.org/search.json")!
        // Best match = Open Library's relevance (no sort); without typed text it means Most read.
        let sortParam = sort == .bestMatch && t.isEmpty ? ExploreSort.mostRead.param : sort.param
        c.queryItems = (sortParam.isEmpty ? [] : [URLQueryItem(name: "sort", value: sortParam)]) + [
            .init(name: "q", value: clauses.joined(separator: " AND ") + calm),
            .init(name: "fields", value: fields),
            .init(name: "limit", value: String(limit)),
            .init(name: "page", value: String(page)),
            .init(name: "lang", value: filters.language.twoLetter),
        ]
        let data = try await get(c.url!)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = json["docs"] as? [[String: Any]] else { throw ExploreError.failed }
        let books = docs.compactMap(book)
        return Page(books: books, total: (json["numFound"] as? Int) ?? books.count)
    }

    /// Subjects Explore leaves out of browsing (Kaja, 30 Nov 2026: a calm app, not a shelf of explicit dark romance).
    private static let calmExclusions = ["dark romance", "erotica", "erotic fiction", "erotic romance", "smut"]
        .map { "-subject:\"\($0)\"" }.joined(separator: " ")

    /// A browse shelf: most-read books for a query, English titles only, without books already on the reader's shelf.
    static func shelf(_ filters: ExploreFilters, since year: Int? = nil, excluding keys: Set<String>, count: Int = 12) async throws -> [ExploreBook] {
        var f = filters
        f.language = .english
        var c = URLComponents(string: "https://openlibrary.org/search.json")!
        var clauses = f.clauses
        if clauses.count == 1 { clauses.insert("subject:fiction", at: 0) }   // only "language:eng"
        if let year { clauses.append("first_publish_year:[\(year) TO *]") }
        c.queryItems = [
            .init(name: "q", value: clauses.joined(separator: " AND ") + " " + calmExclusions),
            .init(name: "sort", value: "readinglog"),
            .init(name: "fields", value: fields),
            .init(name: "limit", value: String(count * 3)),
            .init(name: "lang", value: "en"),
        ]
        return tidy(try await docs(c.url!), excluding: keys, count: count)
    }

    /// Trending this week on Open Library (what readers are opening right now), kept calm and English.
    /// `period`: "weekly" (Trending this week) or "monthly" (Popular lately: any year, so a classic back in the news counts).
    static func trending(_ period: String = "weekly", excluding keys: Set<String>, count: Int = 12) async throws -> [ExploreBook] {
        let data = try await get(URL(string: "https://openlibrary.org/trending/\(period).json?limit=80")!)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let works = json["works"] as? [[String: Any]] else { throw ExploreError.failed }
        let english = works.filter { (($0["language"] as? [String]) ?? []).contains("eng") }.compactMap { $0["key"] as? String }
        guard !english.isEmpty else { return [] }
        // Second look with subjects and page counts, so the calm filter and details work like every other shelf.
        var c = URLComponents(string: "https://openlibrary.org/search.json")!
        c.queryItems = [
            .init(name: "q", value: "key:(\(english.prefix(40).map { "\"\($0)\"" }.joined(separator: " OR "))) " + calmExclusions),
            .init(name: "fields", value: fields),
            .init(name: "limit", value: "40"),
            .init(name: "lang", value: "en"),
        ]
        let found = try await docs(c.url!)
        let order = Dictionary(english.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return tidy(found.sorted { (order[$0.id] ?? .max) < (order[$1.id] ?? .max) }, excluding: keys, count: count)
    }

    /// The genres Open Library gives a book on the reader's shelf ("Because you read …").
    static func genres(title: String, author: String) async -> (genres: [ExploreGenre], year: Int?) {
        var c = URLComponents(string: "https://openlibrary.org/search.json")!
        c.queryItems = [
            // Surname only: "TJ Klune" and "T. J. Klune" are the same author.
            .init(name: "q", value: "title:(\(title.replacingOccurrences(of: ":", with: " "))) author:(\((author.components(separatedBy: ",").first ?? author).split(separator: " ").last.map(String.init) ?? author))"),
            .init(name: "fields", value: fields), .init(name: "limit", value: "1"),
        ]
        guard let first = try? await docs(c.url!).first else { return ([], nil) }
        return (first.genres, first.year)
    }

    private static func docs(_ url: URL) async throws -> [ExploreBook] {
        let data = try await get(url)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = json["docs"] as? [[String: Any]] else { throw ExploreError.failed }
        return docs.compactMap(book)
    }

    /// One per title, Latin-script titles only (the app is English), none the reader already has.
    private static func tidy(_ books: [ExploreBook], excluding keys: Set<String>, count: Int) -> [ExploreBook] {
        var seen = keys
        return books.filter { b in
            !b.title.unicodeScalars.contains { $0.properties.isAlphabetic && $0.value > 0x024F }
                && b.englishEdition != false      // shelves show books an English reader can get
                // A modern book still listed under its original-language title ("Cadáver exquisito"): Open Library
                // often has no English edition title for it, so it stays out of the shelves (search still finds it).
                && !((b.year ?? 0) >= 1950 && b.title.lowercased().contains { "áàâãäåçéèêëíìîïñóòôõöúùûüýÿøæœ".contains($0) })
                && !BookSearch.isStudyGuide(title: b.title, author: b.author)
                && b.coverID != nil
                && seen.insert(ExploreAdder.key(title: b.title, author: b.author)).inserted
        }.prefix(count).map { $0 }
    }

    /// An author's books, most read first (their own works, in English editions when there are any).
    static func books(by author: ExploreAuthor, page: Int = 1) async throws -> Page {
        var c = URLComponents(string: "https://openlibrary.org/search.json")!
        c.queryItems = [
            .init(name: "q", value: "author_key:\(author.key)"),
            .init(name: "sort", value: "readinglog"),
            .init(name: "fields", value: fields),
            .init(name: "limit", value: "40"),
            .init(name: "page", value: String(page)),
            .init(name: "lang", value: "en"),
        ]
        let data = try await get(c.url!)
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = json["docs"] as? [[String: Any]] else { throw ExploreError.failed }
        // Skip collections and study guides that only list the author second.
        let books = docs.compactMap(book).filter { $0.authorKeys.first == author.key }
        return Page(books: books, total: (json["numFound"] as? Int) ?? books.count)
    }

    /// Years, bio and photo from the author's Open Library page.
    static func authorInfo(_ author: ExploreAuthor) async -> ExploreAuthorInfo? {
        guard let url = URL(string: "https://openlibrary.org/authors/\(author.key).json"),
              let data = try? await get(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let raw = (json["bio"] as? String) ?? ((json["bio"] as? [String: Any])?["value"] as? String)
        return ExploreAuthorInfo(
            bio: raw.map(clean).flatMap { $0.isEmpty ? nil : $0 },
            born: json["birth_date"] as? String, died: json["death_date"] as? String,
            photoID: (json["photos"] as? [Int])?.first { $0 > 0 })
    }

    /// The book's series from Wikidata (by the Open Library work, else by title + author), nil when it isn't in one.
    static func series(for book: ExploreBook) async -> WorkIndex.Series? {
        let olid = book.id.components(separatedBy: "/").last ?? book.id
        if let s = await WorkIndex.series(for: [olid])[olid] { return s }
        return await WorkIndex.series(title: book.title, author: book.author)
    }

    /// "Book 2 of The Expanse" / "Part of Discworld".
    static func seriesLine(_ s: WorkIndex.Series) -> String {
        guard let n = s.number else { return String(localized: "Part of \(s.name)") }
        return String(localized: "Book \(n.formatted(.number.precision(.fractionLength(0...1)))) of \(s.name)")
    }

    /// The catalogue book for a title + author (Astrid's picks, books in a series), best English match first.
    static func find(title: String, author: String) async -> ExploreBook? {
        let surname = author.components(separatedBy: ",").first?.split(separator: " ").last.map(String.init) ?? ""
        guard let books = try? await search(text: "\(title) \(surname)", filters: ExploreFilters(language: .any), sort: .bestMatch, limit: 5).books
        else { return nil }
        let want = ExploreAdder.key(title: title, author: author)
        return books.first { ExploreAdder.key(title: $0.title, author: $0.author) == want }
            ?? books.first { $0.title.lowercased().filter(\.isLetter).hasPrefix(title.lowercased().filter(\.isLetter).prefix(10)) }
    }

    /// Just the number of matches (the filter sheet's "Show 24 books").
    static func count(text: String, filters: ExploreFilters) async -> Int? {
        try? await search(text: text, filters: filters, sort: .mostRead, limit: 0).total
    }

    /// A book's description: Open Library's work, otherwise Google Books.
    static func description(for book: ExploreBook) async -> String? {
        if let url = URL(string: "https://openlibrary.org\(book.id).json"),
           let data = try? await get(url),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let raw = (json["description"] as? String) ?? ((json["description"] as? [String: Any])?["value"] as? String)
            if let text = raw.map(clean), !text.isEmpty { return text }
        }
        var c = URLComponents(string: "https://www.googleapis.com/books/v1/volumes")!
        c.queryItems = [.init(name: "q", value: book.isbn.map { "isbn:\($0)" } ?? "intitle:\(book.title) inauthor:\(book.author)"),
                        .init(name: "maxResults", value: "1"), .init(name: "fields", value: "items(volumeInfo/description)")]
        if let data = try? await get(c.url!),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let desc = ((json["items"] as? [[String: Any]])?.first?["volumeInfo"] as? [String: Any])?["description"] as? String {
            return clean(desc)
        }
        return nil
    }

    // MARK: Helpers

    private static func book(_ doc: [String: Any]) -> ExploreBook? {
        guard let key = doc["key"] as? String, var title = doc["title"] as? String else { return nil }
        let isbns = (doc["isbn"] as? [String]) ?? []
        // "La sombra del viento" → "The Shadow of the Wind": the English edition's title, when there is one.
        let edition = ((doc["editions"] as? [String: Any])?["docs"] as? [[String: Any]])?.first
        let languages = (edition?["language"] as? [String]) ?? []
        var cover = doc["cover_i"] as? Int
        if languages.contains("eng"), let english = edition?["title"] as? String, !english.isEmpty {
            title = english
            if let c = edition?["cover_i"] as? Int { cover = c }   // the English cover with the English title
        }
        return ExploreBook(
            id: key, title: title,
            author: ((doc["author_name"] as? [String]) ?? []).prefix(2).map(latinName).joined(separator: ", "),
            year: doc["first_publish_year"] as? Int,
            pages: doc["number_of_pages_median"] as? Int,
            coverID: cover,
            isbn: isbns.first { $0.hasPrefix("978") } ?? isbns.first,
            rating: doc["ratings_average"] as? Double,
            ratingsCount: doc["ratings_count"] as? Int,
            subjects: Array(((doc["subject"] as? [String]) ?? []).prefix(40)),
            authorKeys: Array(((doc["author_key"] as? [String]) ?? []).prefix(2)),
            englishEdition: languages.isEmpty ? nil : languages.contains("eng"))
    }

    /// "孙武 (Sun Tzu)" → "Sun Tzu": the app is English, so prefer the Latin form when there is one.
    private static func latinName(_ name: String) -> String {
        guard name.unicodeScalars.contains(where: { $0.value > 0x2E7F }),
              let open = name.firstIndex(of: "("), let close = name.lastIndex(of: ")"), open < close else { return name }
        let inner = name[name.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
        return inner.unicodeScalars.allSatisfy({ $0.value < 0x2E80 }) && !inner.isEmpty ? inner : name
    }

    /// Strips Open Library's markdown links, source notes and extra blank lines.
    private static func clean(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\r", with: "")
        t = t.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]+\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        if let r = t.range(of: "\n----") { t = String(t[..<r.lowerBound]) }
        if let r = t.range(of: "([source]") { t = String(t[..<r.lowerBound]) }
        t = t.replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated(unsafe) private static let cache = NSCache<NSURL, NSData>()   // NSCache is thread-safe
    /// The last good answers stay on disk, so Explore still shows books when Open Library is slow (it can take 30 s).
    private static let disk = URLCache(memoryCapacity: 0, diskCapacity: 30 * 1024 * 1024, directory: URL.cachesDirectory.appending(path: "explore"))

    /// Open Library can be very slow when busy: wait up to 30 s, try once more, then fall back to the last good answer.
    private static func get(_ url: URL) async throws -> Data {
        if let hit = cache.object(forKey: url as NSURL) { return hit as Data }
        do {
            return try await fetch(url)
        } catch ExploreError.failed {
            do { return try await fetch(url) } catch {
                if let saved = disk.cachedResponse(for: URLRequest(url: url))?.data { return saved }
                throw error
            }
        } catch ExploreError.offline {
            if let saved = disk.cachedResponse(for: URLRequest(url: url))?.data { return saved }
            throw ExploreError.offline
        }
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = GoogleBooksKey.signed(URLRequest(url: url, timeoutInterval: 30))
        request.setValue("QuietReading/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ExploreError.failed }
            cache.setObject(data as NSData, forKey: url as NSURL)
            disk.storeCachedResponse(CachedURLResponse(response: response, data: data), for: URLRequest(url: url))
            return data
        } catch let error as URLError where [.notConnectedToInternet, .dataNotAllowed].contains(error.code) {
            throw ExploreError.offline
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as ExploreError {
            throw e
        } catch {
            throw ExploreError.failed
        }
    }
}
