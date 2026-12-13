import Foundation

/// A book read from an export file, before it is saved.
nonisolated struct ImportedBook: Sendable, Equatable {
    var title: String
    var author: String
    var isbn: String?
    var pageCount: Int?
    var status: ReadingStatus
    var dateFinished: Date?
    var rating: Int?
    var source: BookSource
    var format: BookFormat = .paper
    /// The reader's own shelves in the source app (Goodreads "Bookshelves", StoryGraph "Tags"), as written there.
    /// Only made in Quiet Reading if the reader says yes (ImportSession › shelf offer).
    var shelves: [String] = []
    /// Earlier finishes from the export ("Read Count" 3 → 2 earlier reads; dates unknown unless StoryGraph lists them).
    var previousReads: [Date] = []
    /// Kindle highlights, saved as quotes.
    var highlights: [Highlight] = []

    struct Highlight: Sendable, Equatable { let text: String; let page: Int? }
}

nonisolated enum LibraryCSVError: Error, Equatable {
    case unreadable, notRecognised, empty
}

/// Reads Goodreads ("My Books › Import and export") and StoryGraph ("Manage account › Export") CSV files.
/// The format is detected from the header, so either file works whichever row the reader tapped.
nonisolated enum LibraryCSV {
    static func parse(_ data: Data) throws -> [ImportedBook] {
        guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw LibraryCSVError.unreadable
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        // Kindle "My Clippings.txt": entries separated by "==========".
        if text.contains("==========") { return try KindleClippings.parse(text) }
        let rows = CSV.rows(text)
        guard let header = rows.first else { throw LibraryCSVError.empty }
        let columns = Dictionary(header.enumerated().map { ($1.trimmingCharacters(in: .whitespaces), $0) },
                                 uniquingKeysWith: { first, _ in first })

        let books: [ImportedBook]
        if columns["Exclusive Shelf"] != nil, columns["Title"] != nil {
            books = rows.dropFirst().compactMap { goodreads($0, columns) }
        } else if columns["Read Status"] != nil, columns["Title"] != nil {
            books = rows.dropFirst().compactMap { storyGraph($0, columns) }
        } else {
            throw LibraryCSVError.notRecognised
        }
        guard !books.isEmpty else { throw LibraryCSVError.empty }
        return books
    }

    // MARK: Formats

    private static func goodreads(_ row: [String], _ c: [String: Int]) -> ImportedBook? {
        func v(_ key: String) -> String { value(row, c[key]) }
        let title = v("Title")
        guard !title.isEmpty else { return nil }
        let isbn = cleanISBN(v("ISBN13")) ?? cleanISBN(v("ISBN"))
        return ImportedBook(
            title: title,
            author: v("Author"),
            isbn: isbn,
            pageCount: Int(v("Number of Pages")).flatMap { $0 > 0 ? $0 : nil },
            status: status(v("Exclusive Shelf")),
            dateFinished: date(v("Date Read")),
            rating: Int(v("My Rating")).flatMap { $0 > 0 ? $0 : nil },
            source: .goodreads,
            format: format(v("Binding")),
            shelves: ownShelves(v("Bookshelves"), besides: v("Exclusive Shelf")),
            previousReads: earlierReads(count: Int(v("Read Count")) ?? 0, dates: [], last: date(v("Date Read")))
        )
    }

    private static func storyGraph(_ row: [String], _ c: [String: Int]) -> ImportedBook? {
        func v(_ key: String) -> String { value(row, c[key]) }
        let title = v("Title")
        guard !title.isEmpty else { return nil }
        return ImportedBook(
            title: title,
            author: v("Authors"),
            isbn: cleanISBN(v("ISBN/UID")),
            pageCount: nil,
            status: status(v("Read Status")),
            dateFinished: date(v("Last Date Read")),
            rating: Double(v("Star Rating")).map { Int($0.rounded()) }.flatMap { $0 > 0 ? $0 : nil },
            source: .storyGraph,
            format: format(v("Format")),
            shelves: ownShelves(v("Tags"), besides: v("Read Status")),
            previousReads: earlierReads(count: Int(v("Read Count")) ?? 0,
                                        dates: v("Dates Read").split(separator: ",").compactMap { date(String($0).split(separator: "-").last.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? "") },
                                        last: date(v("Last Date Read")))
        )
    }

    // MARK: Helpers

    /// Goodreads "Binding" / StoryGraph "Format" → paper, e-book or audiobook.
    static func format(_ raw: String) -> BookFormat {
        let l = raw.lowercased()
        if l.contains("audio") || l.contains("audible") { return .audio }
        if l.contains("kindle") || l.contains("ebook") || l.contains("e-book") || l.contains("digital") || l.contains("nook") { return .ebook }
        return .paper
    }

    private static func value(_ row: [String], _ index: Int?) -> String {
        guard let index, index < row.count else { return "" }
        return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func status(_ raw: String) -> ReadingStatus {
        switch raw.lowercased() {
        case "currently-reading": .reading
        case "read": .read
        // Goodreads readers often make their own "gave up" shelf; StoryGraph has "paused".
        case "did-not-finish", "dnf", "abandoned", "gave-up", "stopped", "stopped-reading": .stopped
        case "paused", "on-hold": .reading
        default: .toRead
        }
    }

    /// A read count of 3 means 2 earlier finishes. Known dates (StoryGraph) are used, oldest first; the rest are unknown.
    static func earlierReads(count: Int, dates: [Date], last: Date?) -> [Date] {
        guard count > 1 else { return [] }
        let earlier = dates.sorted().filter { $0 != last }
        let known = Array(earlier.suffix(count - 1))
        return Array(repeating: Date(timeIntervalSince1970: 0), count: max(0, count - 1 - known.count)) + known
    }

    /// "to-read, favourites, book-club" → ["favourites", "book-club"]: the status shelves are left out
    /// (they decide Reading / Want to read / Finished / Stopped instead).
    static func ownShelves(_ raw: String, besides status: String) -> [String] {
        let statusNames: Set<String> = ["read", "to-read", "currently-reading", "did-not-finish", "dnf", "abandoned",
                                        "gave-up", "stopped", "stopped-reading", "paused", "on-hold", status.lowercased()]
        return raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !statusNames.contains($0.lowercased()) }
            .uniquedIgnoringCase()
    }

    /// Goodreads writes ISBNs as ="9780…". Keep digits (and a final X) only.
    private static func cleanISBN(_ raw: String) -> String? {
        let digits = raw.uppercased().filter { $0.isNumber || $0 == "X" }
        return (digits.count == 10 || digits.count == 13) ? digits : nil
    }

    private static func date(_ raw: String) -> Date? {
        guard !raw.isEmpty else { return nil }
        for format in ["yyyy/MM/dd", "yyyy-MM-dd", "yyyy/MM", "yyyy"] {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            if let d = f.date(from: raw) { return d }
        }
        return nil
    }
}

/// Minimal RFC 4180 CSV reader (quoted fields, escaped quotes, CRLF or LF).
nonisolated enum CSV {
    static func rows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var scalars = text.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar? = scalars.next()

        while let ch = pending {
            pending = scalars.next()
            if inQuotes {
                if ch == "\"" {
                    if pending == "\"" { field.unicodeScalars.append("\""); pending = scalars.next() }
                    else { inQuotes = false }
                } else {
                    field.unicodeScalars.append(ch)
                }
                continue
            }
            switch ch {
            case "\"": inQuotes = true
            case ",": row.append(field); field = ""
            case "\r": break
            case "\n":
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            default: field.unicodeScalars.append(ch)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
}

/// Kindle "My Clippings.txt" (on the Kindle over USB, documents folder): books + highlights.
/// Entry: "Title (Author)\n- Your Highlight on page 12 | Location 180-182 | Added on …\n\nText\n==========".
nonisolated enum KindleClippings {
    static func parse(_ text: String) throws -> [ImportedBook] {
        var books: [String: ImportedBook] = [:]
        var order: [String] = []
        for entry in text.components(separatedBy: "==========") {
            let lines = entry.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard lines.count >= 2 else { continue }
            var head = lines[0].replacingOccurrences(of: "\u{FEFF}", with: "")
            var author = ""
            if head.hasSuffix(")"), let open = head.range(of: " (", options: .backwards) {
                author = String(head[open.upperBound..<head.index(before: head.endIndex)])
                head = String(head[..<open.lowerBound])
            }
            // "Lastname, Firstname" → "Firstname Lastname"
            let parts = author.components(separatedBy: ", ")
            if parts.count == 2, !parts[1].contains(" ") || parts[1].count < 20 { author = parts[1] + " " + parts[0] }
            let meta = lines[1].lowercased()
            let isHighlight = meta.contains("highlight") || meta.contains("zakreślenie") || meta.contains("markierung")
            var page: Int?
            if let r = meta.range(of: #"page (\d+)"#, options: .regularExpression) {
                page = Int(meta[r].filter(\.isNumber))
            }
            let key = head.lowercased()
            if books[key] == nil {
                books[key] = ImportedBook(title: head, author: author, isbn: nil, pageCount: nil, status: .reading,
                                          dateFinished: nil, rating: nil, source: .kindle, format: .ebook)
                order.append(key)
            }
            if isHighlight, lines.count >= 3 {
                let body = lines.dropFirst(2).joined(separator: " ")
                if !body.isEmpty, !(books[key]!.highlights.contains { $0.text == body }) {
                    books[key]!.highlights.append(.init(text: body, page: page))
                }
            }
        }
        let out = order.compactMap { books[$0] }.filter { !$0.title.isEmpty }
        guard !out.isEmpty else { throw LibraryCSVError.empty }
        return out
    }
}
