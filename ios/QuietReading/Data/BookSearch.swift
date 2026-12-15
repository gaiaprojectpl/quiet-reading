import Foundation

/// One edition found online, shown in "Is this the book?" and search results.
nonisolated struct BookCandidate: Identifiable, Hashable, Sendable {
    var id: String
    var title: String
    var author: String
    var pageCount: Int?
    var isbn: String?
    var coverURL: URL?
    /// "English edition", "Polish edition", "Audiobook"…
    var detail: String?
}

/// Finds books online: Google Books first (editions, languages, covers), Open Library as a fallback.
/// Runs without an API key (fine for personal use; a key or a small server comes before release).
nonisolated enum BookSearch {
    /// Study guides and summaries about a book (SparkNotes, CliffsNotes, York Notes…), not the book itself.
    static func isStudyGuide(title: String, author: String, of bookAuthor: String? = nil) -> Bool {
        let t = (title + " " + author).lowercased()
        let words = ["sparknotes", "spark notes", "cliffsnotes", "cliffs notes", "york notes", "study guide", "summary of", "summary & analysis",
                     "summary and analysis", "analysis of", "a guide to", "notes on", "teacher's guide", "reader's guide", "literature guide",
                     "bookrags", "gradesaver", "shmoop", "litcharts", "quicklet", "maxnotes", "barron's book notes", "monarch notes", "workbook"]
        if words.contains(where: { t.contains($0) }) { return true }
        // A different author entirely (the guide's writer), when we know who wrote the book.
        if let bookAuthor, let surname = bookAuthor.components(separatedBy: ",").first?.split(separator: " ").last?.lowercased(),
           surname.count > 2, !author.isEmpty, !author.lowercased().contains(surname) { return true }
        return false
    }

    static func search(_ query: String) async -> [BookCandidate] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var results = await googleBooks("q=\(encode(q))")
        if results.isEmpty { results = await openLibrary("q=\(encode(q))") }
        return rank(results, for: q)
    }

    /// A cover for a book that isn't on this phone (a friend's profile): the best search match, remembered on
    /// this phone so the profile shows it straight away next time.
    static func coverURL(title: String, author: String) async -> URL? {
        let key = "coverURL3." + (title + "|" + author).lowercased()
        if let saved = UserDefaults.standard.string(forKey: key) { return saved.isEmpty ? nil : URL(string: saved) }
        // Same title first: "Fourth Wing" must not show the next book in the series.
        // Open Library first: its title + author search has the right edition's cover more often than Google Books.
        let fromOpenLibrary = await openLibrary("title=\(encode(title))&author=\(encode(author))")
        let found = (fromOpenLibrary + (await search("\(title) \(author)"))).filter { $0.coverURL != nil }
        let want = title.lowercased()
        let url = (found.first { $0.title.lowercased() == want } ?? found.first { $0.title.lowercased().hasPrefix(want) })?.coverURL
        UserDefaults.standard.set(url?.absoluteString ?? "", forKey: key)
        return url
    }

    /// Books whose title and author share the most words with the query come first (stable otherwise).
    private static func rank(_ results: [BookCandidate], for query: String) -> [BookCandidate] {
        let words = Set(query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 1 })
        guard !words.isEmpty else { return results }
        func score(_ c: BookCandidate) -> Double {
            let titleWords = Set(c.title.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            let authorWords = Set(c.author.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
            let hits = Double(words.intersection(titleWords).count) * 2 + Double(words.intersection(authorWords).count)
            let extra = Double(titleWords.subtracting(words).count)   // "cookbook", "retold", "study guide"…
            return hits - extra
        }
        return results.enumerated()
            .sorted { (score($0.element), -$0.offset) > (score($1.element), -$1.offset) }
            .map(\.element)
    }

    static func lookup(isbn: String) async -> [BookCandidate] {
        let google = await googleBooks("q=isbn:\(isbn)")
        if !google.isEmpty { return google }
        return await openLibrary("isbn=\(isbn)")
    }

    /// A cover for an ISBN: Open Library first, then Google Books.
    static func coverData(isbn: String?, fallbackURL: URL? = nil) async -> Data? {
        if let data = await CoverFetcher.cover(isbn: isbn) { return data }
        if let isbn, let url = await googleBooks("q=isbn:\(isbn)").first?.coverURL, let data = await download(url) { return data }
        if let fallbackURL { return await download(fallbackURL) }
        return nil
    }

    // MARK: Google Books

    /// Google Books search for other features (Add › Scan a bookshelf).
    static func google(_ text: String) async -> [BookCandidate] { await googleBooks("q=\(encode(text))") }

    private static func googleBooks(_ query: String) async -> [BookCandidate] {
        let fields = "items(id,volumeInfo(title,subtitle,authors,pageCount,language,printType,industryIdentifiers,imageLinks/thumbnail))"
        guard let url = URL(string: "https://www.googleapis.com/books/v1/volumes?\(query)&maxResults=12&printType=books&fields=\(fields)"),
              let data = await get(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let info = item["volumeInfo"] as? [String: Any], let title = info["title"] as? String else { return nil }
            let ids = (info["industryIdentifiers"] as? [[String: String]]) ?? []
            let isbn = ids.first { $0["type"] == "ISBN_13" }?["identifier"] ?? ids.first { $0["type"] == "ISBN_10" }?["identifier"]
            let thumb = ((info["imageLinks"] as? [String: String])?["thumbnail"])?
                .replacingOccurrences(of: "http://", with: "https://")
                .replacingOccurrences(of: "&edge=curl", with: "")
            return BookCandidate(
                id: (item["id"] as? String) ?? UUID().uuidString,
                title: title,
                author: ((info["authors"] as? [String]) ?? []).joined(separator: ", "),
                pageCount: (info["pageCount"] as? Int).flatMap { $0 > 0 ? $0 : nil },
                isbn: isbn,
                coverURL: thumb.flatMap(URL.init(string:)),
                detail: (info["language"] as? String).flatMap(editionName)
            )
        }
    }

    // MARK: Open Library

    private static func openLibrary(_ query: String) async -> [BookCandidate] {
        guard let url = URL(string: "https://openlibrary.org/search.json?\(query)&limit=12&fields=key,title,author_name,isbn,number_of_pages_median,cover_i,language"),
              let data = await get(url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = json["docs"] as? [[String: Any]] else { return [] }
        return docs.compactMap { doc in
            guard let title = doc["title"] as? String else { return nil }
            let isbn = (doc["isbn"] as? [String])?.first { $0.count == 13 } ?? (doc["isbn"] as? [String])?.first
            let cover = (doc["cover_i"] as? Int).flatMap { URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg") }
            let language = (doc["language"] as? [String])?.first
            return BookCandidate(
                id: (doc["key"] as? String) ?? UUID().uuidString,
                title: title,
                author: ((doc["author_name"] as? [String]) ?? []).prefix(2).joined(separator: ", "),
                pageCount: doc["number_of_pages_median"] as? Int,
                isbn: isbn,
                coverURL: cover,
                detail: language.flatMap(editionName)
            )
        }
    }

    // MARK: Helpers

    /// "en" / "eng" → "English edition"; unknown languages → nil.
    private static func editionName(_ code: String) -> String? {
        guard !["un", "und", "mul", "zxx"].contains(code.lowercased()) else { return nil }
        let short = code.count == 3 ? (Locale.LanguageCode(code).identifier(.alpha2) ?? code) : code
        let name = Locale.current.localizedString(forLanguageCode: short) ?? code
        return String(localized: "\(name.capitalized) edition")
    }

    private static func encode(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s
    }

    private static func get(_ url: URL) async -> Data? {
        var request = GoogleBooksKey.signed(URLRequest(url: url, timeoutInterval: 12))
        request.setValue("QuietReading/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    static func download(_ url: URL) async -> Data? {
        guard let data = await get(url), data.count > 1_000 else { return nil }
        return data
    }
}

/// The Google Books key (Secrets.env → tools/make_secrets.py → Secrets.plist, never in git). Locked in Google Cloud
/// to this iOS app and the Books API, so it's safe in the app. Without it Google Books still answers, but the
/// shared free allowance for apps without a key is usually used up.
nonisolated enum GoogleBooksKey {
    static let value: String? = {
        guard let url = Bundle.main.url(forResource: "Secrets", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] else { return nil }
        return dict["GoogleBooksKey"].flatMap { $0.isEmpty ? nil : $0 }
    }()

    /// Adds the key and the app's bundle ID (the key's iOS restriction checks it) to Google Books requests.
    static func signed(_ request: URLRequest) -> URLRequest {
        guard let key = value, let url = request.url, url.host?.contains("googleapis.com") == true,
              var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return request }
        c.queryItems = (c.queryItems ?? []) + [URLQueryItem(name: "key", value: key)]
        var r = request
        r.url = c.url
        r.setValue(Bundle.main.bundleIdentifier ?? "app.quietreading", forHTTPHeaderField: "X-Ios-Bundle-Identifier")
        return r
    }
}
