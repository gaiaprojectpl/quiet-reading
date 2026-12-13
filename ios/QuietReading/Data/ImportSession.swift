import Foundation
import Observation
import SwiftData

/// Runs one import: reads the file, saves the books, then looks up covers in the background.
/// Lives at app level so "Continue in the background" keeps it running.
@Observable
final class ImportSession {
    enum Phase: Equatable {
        case idle, matching, finished, failed
    }

    private(set) var phase: Phase = .idle
    private(set) var total = 0
    private(set) var done = 0
    private(set) var missingCovers = 0
    /// The last few covers found, shown as thumbnails while matching.
    private(set) var recentCovers: [Data] = []
    /// "Goodreads" / "StoryGraph", for "214 books from Goodreads".
    private(set) var sourceName = ""
    private var startedMatching = Date.now
    /// Own shelves found in the file that Quiet Reading doesn't have yet ("Bring your own shelves too?").
    struct ShelfOffer: Identifiable, Equatable { let name: String; let count: Int; var id: String { name } }
    private(set) var shelfOffers: [ShelfOffer] = []
    /// True while the shelf question is showing (Import and onboarding present it as a sheet).
    var asksAboutShelves = false
    /// Which books go on each offered shelf, by the offer's name.
    private var pendingShelves: [String: [Book]] = [:]
    private var task: Task<Void, Never>?

    /// Rough time left, from the pace so far ("about a minute left").
    var timeLeftText: String? {
        guard phase == .matching, done > 3 else { return nil }
        let perBook = Date.now.timeIntervalSince(startedMatching) / Double(done)
        let seconds = perBook * Double(total - done)
        if seconds < 45 { return String(localized: "less than a minute left") }
        if seconds < 90 { return String(localized: "about a minute left") }
        return String(localized: "about \(Int((seconds / 60).rounded())) minutes left")
    }

    func start(fileURL: URL, context: ModelContext) {
        task?.cancel()
        total = 0; done = 0; missingCovers = 0; recentCovers = []

        let access = fileURL.startAccessingSecurityScopedResource()
        defer { if access { fileURL.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: fileURL),
              let imported = try? LibraryCSV.parse(data) else {
            phase = .failed
            return
        }
        start(imported: imported, context: context)
    }

    /// Saves imported books (file or Goodreads profile link), then looks up covers.
    func start(imported: [ImportedBook], context: ModelContext) {
        task?.cancel()
        total = 0; done = 0; missingCovers = 0; recentCovers = []

        let existing = (try? context.fetch(FetchDescriptor<Book>())) ?? []
        var known = Set(existing.map(\.matchKey))
        var added: [Book] = []
        // Own shelves from the file: name as shown in Quiet Reading → the books on it.
        var shelfBooks: [String: [Book]] = [:]
        var shelfOrder: [String] = []
        let ownBefore = OwnShelves.all(stored: UserDefaults.standard.string(forKey: OwnShelves.key) ?? "", books: existing)
        for item in imported {
            let book = Book(
                title: item.title, author: item.author, isbn: item.isbn, pageCount: item.pageCount,
                currentPage: item.status == .read ? (item.pageCount ?? 0) : 0,
                status: item.status, source: item.source, rating: item.rating, dateFinished: item.dateFinished
            )
            book.format = item.format
            book.previousReads = item.previousReads
            if item.format == .audio { book.pageCount = nil; book.currentPage = 0 }   // page counts don't fit audiobooks
            // Kindle highlights become quotes (also for books already on the shelf).
            let target: Book
            if known.insert(book.matchKey).inserted {
                context.insert(book)
                added.append(book)
                target = book
            } else if let mine = existing.first(where: { $0.matchKey == book.matchKey }) {
                target = mine
            } else { continue }
            for raw in item.shelves {
                let name = ownBefore.first { OwnShelves.same($0, OwnShelves.displayName(raw)) } ?? OwnShelves.displayName(raw)
                if shelfBooks[name] == nil { shelfOrder.append(name) }
                shelfBooks[name, default: []].append(target)
            }
            for h in item.highlights where !target.quotes.contains(where: { $0.text == h.text }) {
                let q = Quote(text: h.text, page: h.page, mood: nil, showOnWidget: false, fromPhoto: false)
                q.book = target
                context.insert(q)
            }
        }
        // Shelves the reader already has: just add the books. New ones: ask first.
        for name in shelfOrder where ownBefore.contains(name) {
            for book in shelfBooks[name] ?? [] where !book.shelves.contains(name) { book.shelves.append(name) }
        }
        try? context.save()
        let newShelves = shelfOrder.filter { !ownBefore.contains($0) }
        pendingShelves = shelfBooks.filter { newShelves.contains($0.key) }
        shelfOffers = newShelves.map { ShelfOffer(name: $0, count: Set((shelfBooks[$0] ?? []).map(\.persistentModelID)).count) }
        asksAboutShelves = !shelfOffers.isEmpty

        total = added.count
        sourceName = imported.first.map { $0.source == .storyGraph ? "StoryGraph" : $0.source == .kindle ? "Kindle" : "Goodreads" } ?? ""
        startedMatching = .now
        phase = added.isEmpty ? .finished : .matching
        guard !added.isEmpty else { return }
        task = Task { await matchCovers(added, context: context) }
    }

    /// "Make these shelves": creates the chosen shelves and puts their books on them.
    func makeShelves(_ names: Set<String>, context: ModelContext) {
        for offer in shelfOffers where names.contains(offer.name) {
            guard let name = OwnShelves.add(offer.name) else { continue }
            for book in pendingShelves[offer.name] ?? [] where !book.shelves.contains(name) { book.shelves.append(name) }
        }
        try? context.save()
        skipShelves()
    }

    /// "Not now": the books stay on their status shelves only.
    func skipShelves() {
        asksAboutShelves = false
        pendingShelves = [:]
    }

    private func matchCovers(_ books: [Book], context: ModelContext) async {
        // Four at a time keeps Open Library happy and the import quick.
        for start in stride(from: 0, to: books.count, by: 4) {
            if Task.isCancelled { return }
            let chunk = Array(books[start..<min(start + 4, books.count)])
            let isbns = chunk.map(\.isbn)
            let results = await withTaskGroup(of: (Int, Data?).self) { group in
                for (i, isbn) in isbns.enumerated() {
                    // Open Library first, Google Books when it has nothing.
                    group.addTask { (i, await BookSearch.coverData(isbn: isbn)) }
                }
                var out = [Data?](repeating: nil, count: isbns.count)
                for await (i, data) in group { out[i] = data }
                return out
            }
            for (book, data) in zip(chunk, results) {
                if let data {
                    book.coverData = data
                    recentCovers = Array((recentCovers + [data]).suffix(4))
                } else {
                    missingCovers += 1
                }
                done += 1
            }
            try? context.save()
        }
        phase = .finished
    }
}

/// Looks up a cover on Open Library by ISBN. Returns nil when there is none or the phone is offline.
nonisolated enum CoverFetcher {
    static func cover(isbn: String?) async -> Data? {
        guard let isbn, let url = URL(string: "https://covers.openlibrary.org/b/isbn/\(isbn)-M.jpg?default=false") else {
            return nil
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count > 1_000 else {
            return nil
        }
        return data
    }
}
