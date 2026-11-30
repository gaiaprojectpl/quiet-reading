import Foundation
import SwiftData

/// Which *work* a book is (all its editions and translations), and which series it belongs to.
/// - Work: Open Library work key ("OL66554W"), found by ISBN, otherwise by title + author.
/// - Series: Wikidata ("part of the series" + "series ordinal"), looked up by the Open Library ID.
/// Both are free and need no key. (Hardcover IDs replace or add to this when the backend exists.)
nonisolated enum WorkIndex {
    struct Series: Codable, Hashable, Sendable {
        /// Wikidata item of the series, e.g. "Q62626262".
        let id: String
        let name: String
        let number: Double?
    }

    struct Member: Codable, Hashable, Sendable {
        let workKey: String?
        let title: String
        let number: Double
    }

    // MARK: Work keys

    /// The Open Library work for a book: by ISBN (exact edition → its work), else best title + author match.
    static func workKey(isbn: String?, title: String, author: String) async -> String? {
        if let isbn, !isbn.isEmpty,
           let key = await firstWork("q=isbn:\(isbn)", title: nil) { return key }
        let q = "\(title) \(author.components(separatedBy: ",").first ?? author)"
        return await firstWork("q=\(encode(q))", title: title)
    }

    private static func firstWork(_ query: String, title: String?) async -> String? {
        guard let url = URL(string: "https://openlibrary.org/search.json?\(query)&fields=key,title&limit=5"),
              let data = await get(url),
              let docs = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["docs"] as? [[String: Any]] else { return nil }
        let want = title.map(key)
        let doc = docs.first { d in want == nil || key((d["title"] as? String) ?? "").hasPrefix(want!.prefix(12)) }
        return (doc?["key"] as? String)?.replacingOccurrences(of: "/works/", with: "")
    }

    // MARK: Series (Wikidata)

    /// Series for many works in one query: work key → series (only works that are in a series).
    static func series(for workKeys: [String]) async -> [String: Series] {
        let keys = Array(Set(workKeys)).filter { $0.hasPrefix("OL") }.prefix(60)
        guard !keys.isEmpty else { return [:] }
        let values = keys.map { "\"\($0)\"" }.joined(separator: " ")
        let query = """
        SELECT ?olid ?series ?seriesLabel ?ord WHERE {
          VALUES ?olid { \(values) }
          ?book wdt:P648 ?olid; p:P179 ?st. ?st ps:P179 ?series.
          OPTIONAL { ?st pq:P1545 ?ord. }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
        }
        """
        var out: [String: Series] = [:]
        for row in await sparql(query) {
            guard let olid = row["olid"], let item = row["series"], let name = row["seriesLabel"] else { continue }
            let id = item.components(separatedBy: "/").last ?? item
            let number = row["ord"].flatMap(Double.init)
            // Keep the series with a number when a work is in several (e.g. a universe and a trilogy).
            if out[olid]?.number == nil || number != nil { out[olid] = Series(id: id, name: name, number: number) }
        }
        return out
    }

    /// Fallback when Wikidata links the series to another Open Library record of the same book
    /// (The Fellowship of the Ring): find the book by its English title and the author's surname.
    static func series(title: String, author: String) async -> Series? {
        let clean = title.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "\\", with: "")
        guard let surname = author.components(separatedBy: ",").first?.split(separator: " ").last?.lowercased()
            .replacingOccurrences(of: "\"", with: ""), !clean.isEmpty else { return nil }
        let query = """
        SELECT ?series ?seriesLabel ?ord WHERE {
          ?book rdfs:label "\(clean)"@en; wdt:P50 ?a. ?a rdfs:label ?an.
          FILTER(LANG(?an) = "en" && CONTAINS(LCASE(?an), "\(surname)"))
          ?book p:P179 ?st. ?st ps:P179 ?series.
          OPTIONAL { ?st pq:P1545 ?ord. }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
        } LIMIT 6
        """
        var best: Series?
        for row in await sparql(query) {
            guard let item = row["series"], let name = row["seriesLabel"] else { continue }
            let s = Series(id: item.components(separatedBy: "/").last ?? item, name: name, number: row["ord"].flatMap(Double.init))
            if best?.number == nil || s.number != nil { best = s }
        }
        return best
    }

    /// Every numbered book in a series, in order (English titles).
    static func members(of seriesID: String) async -> [Member] {
        let query = """
        SELECT ?bookLabel ?ord ?olid WHERE {
          ?book p:P179 ?st. ?st ps:P179 wd:\(seriesID). ?st pq:P1545 ?ord.
          OPTIONAL { ?book wdt:P648 ?olid. }
          SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
        }
        """
        var seen = Set<Double>()
        return await sparql(query).compactMap { row -> Member? in
            guard let title = row["bookLabel"], let n = row["ord"].flatMap(Double.init), !title.hasPrefix("Q") else { return nil }
            return Member(workKey: row["olid"], title: title, number: n)
        }
        .sorted { $0.number < $1.number }
        .filter { seen.insert($0.number).inserted }
    }

    // MARK: Helpers

    static func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    private static func encode(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }

    private static func sparql(_ query: String) async -> [[String: String]] {
        var c = URLComponents(string: "https://query.wikidata.org/sparql")!
        c.queryItems = [.init(name: "query", value: query), .init(name: "format", value: "json")]
        guard let url = c.url, let data = await get(url, accept: "application/sparql-results+json"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = ((json["results"] as? [String: Any])?["bindings"]) as? [[String: [String: Any]]] else { return [] }
        return rows.map { row in row.compactMapValues { $0["value"] as? String } }
    }

    private static func get(_ url: URL, accept: String? = nil) async -> Data? {
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.setValue("QuietReading/0.1 (iOS reading app)", forHTTPHeaderField: "User-Agent")
        if let accept { r.setValue(accept, forHTTPHeaderField: "Accept") }
        guard let (data, response) = try? await URLSession.shared.data(for: r),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

/// Series members, cached on this phone (series rarely change; refreshed after 30 days).
@MainActor
enum SeriesCache {
    private struct Entry: Codable { let members: [WorkIndex.Member]; let date: Date }
    private static var memory: [String: Entry] = load()
    private static var url: URL { URL.applicationSupportDirectory.appending(path: "series-cache.json") }

    static func members(_ seriesID: String) -> [WorkIndex.Member]? { memory[seriesID]?.members }

    static func ensure(_ seriesIDs: Set<String>) async {
        for id in seriesIDs where (memory[id]?.date ?? .distantPast) < .now.addingTimeInterval(-30 * 86_400) {
            let members = await WorkIndex.members(of: id)
            if !members.isEmpty { memory[id] = Entry(members: members, date: .now) }
        }
        save()
    }

    private static func load() -> [String: Entry] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    private static func save() {
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(memory) { try? data.write(to: url, options: .atomic) }
    }
}

/// The next book to read in a series, for the reader's library.
@MainActor
enum SeriesGuide {
    struct Next: Equatable {
        let title: String
        let author: String
        let seriesName: String
        let number: Double
        /// Already on Want to read.
        let onShelf: Book?
        static func == (a: Next, b: Next) -> Bool { a.title == b.title && a.number == b.number }
    }

    /// "Book 2 of The Murderbot Diaries"
    static func label(_ book: Book) -> String? {
        guard let name = book.seriesName else { return nil }
        guard let n = book.seriesNumber else { return String(localized: "Part of \(name)") }
        return String(localized: "Book \(n.formatted(.number.precision(.fractionLength(0...1)))) of \(name)")
    }

    /// The next unread book after the furthest one the reader read, started or put down in this series.
    /// Main numbered books only (1, 2, 3…; novellas like 4.5 are skipped).
    static func next(after book: Book, in library: [Book]) -> Next? {
        guard let sid = book.seriesID, let members = SeriesCache.members(sid) else { return nil }
        let inSeries = library.filter { $0.seriesID == sid }
        let done = inSeries.filter { $0.status != .toRead }.compactMap(\.seriesNumber)
        guard let furthest = done.max() else { return nil }
        let mine = Dictionary(inSeries.map { (WorkIndex.key($0.title), $0) }, uniquingKeysWith: { a, _ in a })
        let mineWorks = Dictionary(inSeries.compactMap { b in b.workKey.map { ($0, b) } }, uniquingKeysWith: { a, _ in a })
        for m in members where m.number > furthest && m.number == m.number.rounded() {
            let own = m.workKey.flatMap { mineWorks[$0] } ?? mine[WorkIndex.key(m.title)]
            if let own, own.status != .toRead { continue }   // read / reading / didn't finish: not "next"
            return Next(title: m.title, author: book.author, seriesName: book.seriesName ?? "", number: m.number, onShelf: own)
        }
        return nil
    }

    /// True when the reader hasn't read an earlier main book of this series (never suggest volume 3 before 2).
    static func skipsAhead(series: WorkIndex.Series, read: Set<Double>) -> Bool {
        guard let n = series.number, n > 1, let members = SeriesCache.members(series.id) else { return false }
        return members.contains { $0.number < n && $0.number == $0.number.rounded() && !read.contains($0.number) }
    }
}

/// Fills in work keys and series for books on the shelf (by ISBN or title + author), 25 at a time.
@MainActor
enum WorkBackfill {
    static func run(context: ModelContext) async {
        // Once: books checked before the title + author fallback existed get one more look for a series.
        if !UserDefaults.standard.bool(forKey: "seriesFallbackV1") {
            for b in (try? context.fetch(FetchDescriptor<Book>())) ?? [] where b.seriesID == nil { b.identityChecked = nil }
            try? context.save()
            UserDefaults.standard.set(true, forKey: "seriesFallbackV1")
        }
        let books = ((try? context.fetch(FetchDescriptor<Book>())) ?? []).filter { $0.identityChecked == nil }.prefix(25)
        guard !books.isEmpty else { return }
        for b in books {
            b.workKey = await WorkIndex.workKey(isbn: b.isbn, title: b.title, author: b.author)
        }
        let series = await WorkIndex.series(for: books.compactMap(\.workKey))
        for b in books {
            var s = b.workKey.flatMap { series[$0] }
            if s == nil { s = await WorkIndex.series(title: b.title, author: b.author) }   // other record of the same book
            if let s { b.seriesID = s.id; b.seriesName = s.name; b.seriesNumber = s.number }
            b.identityChecked = .now
        }
        try? context.save()
        await SeriesCache.ensure(Set(books.compactMap(\.seriesID)))
    }
}
