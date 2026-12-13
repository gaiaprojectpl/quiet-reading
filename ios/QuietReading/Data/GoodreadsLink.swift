import Foundation

/// Import from a Goodreads profile link ("paste your profile link", Functionalities P1.6).
/// Reads the public shelf feeds (read, currently-reading, to-read; Goodreads shows the latest 100 per shelf).
/// One-way, no password, public profiles only.
nonisolated enum GoodreadsLink {
    /// Hidden for now (Kaja, 13 Dec 2026): Goodreads may have switched off the public shelf feeds in Nov 2026
    /// and it isn't tested since. CSV import is the way in. Turn back on once a real profile imports again.
    static let isOffered = false

    enum Failure: Error, Equatable { case notALink, privateProfile, offline, empty }

    /// "https://www.goodreads.com/user/show/12345-ola" or ".../review/list/12345?…" → "12345".
    static func userID(from link: String) -> String? {
        let l = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard l.lowercased().contains("goodreads.com") else { return l.allSatisfy(\.isNumber) && !l.isEmpty ? l : nil }
        for marker in ["/user/show/", "/review/list/", "/review/list_rss/", "/user/"] {
            if let r = l.range(of: marker) {
                let digits = l[r.upperBound...].prefix { $0.isNumber }
                if !digits.isEmpty { return String(digits) }
            }
        }
        return nil
    }

    static func fetch(_ link: String) async throws -> [ImportedBook] {
        guard let id = userID(from: link) else { throw Failure.notALink }
        var books: [ImportedBook] = []
        var anyFeed = false
        for (shelf, status) in [("currently-reading", ReadingStatus.reading), ("read", .read), ("to-read", .toRead)] {
            guard let url = URL(string: "https://www.goodreads.com/review/list_rss/\(id)?shelf=\(shelf)") else { continue }
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("QuietReading/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
            let data: Data
            let response: URLResponse
            do { (data, response) = try await URLSession.shared.data(for: request) }
            catch { throw Failure.offline }
            guard let http = response as? HTTPURLResponse else { continue }
            if http.statusCode == 403 || http.statusCode == 401 { throw Failure.privateProfile }
            guard http.statusCode == 200, String(decoding: data.prefix(400), as: UTF8.self).contains("<rss") else { continue }
            anyFeed = true
            books += FeedParser(status: status).parse(data)
        }
        if !anyFeed { throw Failure.privateProfile }
        guard !books.isEmpty else { throw Failure.empty }
        return books
    }

    /// RSS items: title, author_name, isbn, user_rating, user_read_at, num_pages.
    private final class FeedParser: NSObject, XMLParserDelegate {
        let status: ReadingStatus
        private var items: [ImportedBook] = []
        private var fields: [String: String] = [:]
        private var current = ""
        private var inItem = false

        init(status: ReadingStatus) { self.status = status }

        func parse(_ data: Data) -> [ImportedBook] {
            let p = XMLParser(data: data)
            p.delegate = self
            p.parse()
            return items
        }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "item" { inItem = true; fields = [:] }
            current = ""
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { current += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { current += String(decoding: block, as: UTF8.self) }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            guard inItem else { return }
            if name == "item" {
                inItem = false
                let title = (fields["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return }
                let isbn = (fields["isbn13"] ?? fields["isbn"] ?? "").filter { $0.isNumber || $0 == "X" }
                let rating = Int(fields["user_rating"] ?? "").flatMap { $0 > 0 ? $0 : nil }
                let readAt = fields["user_read_at"].flatMap { Self.date($0) }
                items.append(ImportedBook(title: title, author: (fields["author_name"] ?? "").trimmingCharacters(in: .whitespaces),
                                          isbn: isbn.count >= 10 ? isbn : nil,
                                          pageCount: Int(fields["num_pages"] ?? "").flatMap { $0 > 0 ? $0 : nil },
                                          status: status, dateFinished: status == .read ? (readAt ?? .now) : nil,
                                          rating: rating, source: .goodreads))
            } else {
                fields[name] = current.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        /// "Sat, 14 Mar 2026 00:00:00 -0700"
        static func date(_ s: String) -> Date? {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
            return f.date(from: s.trimmingCharacters(in: .whitespaces))
        }
    }
}
