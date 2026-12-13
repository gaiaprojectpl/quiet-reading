import Foundation
import SwiftData

/// Where a book is on the reader's shelf.
nonisolated enum ReadingStatus: String, Codable, CaseIterable, Sendable {
    case reading, toRead, read, stopped
    /// Owned, but the reader hasn't said where it belongs yet (Add › Scan a bookshelf, Kaja 30 Nov).
    /// Only in Library › All; stats, goals, widgets and Astrid's suggestions leave these books alone.
    case unsorted
}

nonisolated extension ReadingStatus {
    /// Shelf order in the Library.
    static let shelves: [ReadingStatus] = [.reading, .toRead, .read, .stopped]

    var shelfName: String {
        switch self {
        case .reading: String(localized: "Reading")
        case .toRead: String(localized: "Want to read")
        case .read: String(localized: "Finished")
        case .stopped: String(localized: "Didn’t finish")
        case .unsorted: String(localized: "Not sorted yet")
        }
    }

    /// Name used on a single book ("Reading now").
    var bookLabel: String {
        self == .reading ? String(localized: "Reading now") : shelfName
    }

    var icon: String {
        switch self {
        case .reading: "qs.bookmark"
        case .toRead: "qs.heart"
        case .read: "qs.check"
        case .stopped: "qs.moon"
        case .unsorted: "qs.library"
        }
    }
}

/// How the reader reads it. Audiobooks keep length and progress in minutes (`pageCount` / `currentPage`).
nonisolated enum BookFormat: String, CaseIterable, Codable, Sendable {
    case paper, ebook, audio
    var name: String {
        switch self {
        case .paper: String(localized: "Paper")
        case .ebook: String(localized: "E-book")
        case .audio: String(localized: "Audiobook")
        }
    }
}

/// Where a book came from. Kept so a later re-import can skip duplicates.
nonisolated enum BookSource: String, Codable, Sendable {
    case goodreads, storyGraph, kindle, manual
}

/// One book on the reader's shelf. Stored on this phone with SwiftData.
/// (Moves into the App Group container when the widgets are built.)
@Model
final class Book {
    var title: String
    var author: String
    var isbn: String?
    var pageCount: Int?
    var currentPage: Int
    var statusRaw: String
    var sourceRaw: String
    var rating: Int?
    var dateAdded: Date
    var dateFinished: Date?
    var lastUpdated: Date
    @Attribute(.externalStorage) var coverData: Data?
    /// 0.5–5 in half stars, set at the Finished moment.
    var stars: Double?
    /// "How did it feel?" chips chosen at the Finished moment.
    var moods: [String] = []
    /// The reader's own shelves this book is on ("Favourites", "Book club"), next to its status shelf.
    /// Names only; their order and empty shelves are kept by `OwnShelves`.
    var shelves: [String] = []
    /// Earlier finishes of this book, oldest first (rereads, Kaja 13 Dec 2026). A date of 1 Jan 1970 means
    /// "finished before, date unknown" (an imported read count). The current read's finish stays in `dateFinished`.
    var previousReads: [Date] = []
    /// When the current reread started (nil = the first read). Start date and pace count only this read.
    var rereadStarted: Date?
    /// Language of this edition, e.g. "English" (set when adding by hand or editing details).
    var language: String?
    /// Paper (nil), e-book or audiobook. Audiobooks: `pageCount` = total minutes, `currentPage` = minutes listened.
    var formatRaw: String?
    /// Open Library work key ("OL66554W"): the same for every edition and translation (WorkIndex).
    var workKey: String?
    /// Series from Wikidata: id ("Q…"), name and this book's number in it.
    var seriesID: String?
    var seriesName: String?
    var seriesNumber: Double?
    /// When the work and series were last looked up (nil = not yet).
    var identityChecked: Date?
    @Relationship(deleteRule: .cascade, inverse: \ReadingSession.book)
    var sessions: [ReadingSession] = []
    @Relationship(deleteRule: .cascade, inverse: \Quote.book)
    var quotes: [Quote] = []

    init(
        title: String, author: String, isbn: String? = nil, pageCount: Int? = nil,
        currentPage: Int = 0, status: ReadingStatus = .toRead, source: BookSource = .manual,
        rating: Int? = nil, dateFinished: Date? = nil
    ) {
        self.title = title
        self.author = author
        self.isbn = isbn
        self.pageCount = pageCount
        self.currentPage = currentPage
        self.statusRaw = status.rawValue
        self.sourceRaw = source.rawValue
        self.rating = rating
        self.dateAdded = .now
        self.dateFinished = dateFinished
        self.lastUpdated = .now
        self.coverData = nil
    }

    var status: ReadingStatus {
        get { ReadingStatus(rawValue: statusRaw) ?? .toRead }
        set { statusRaw = newValue.rawValue }
    }

    var format: BookFormat {
        get { formatRaw.flatMap(BookFormat.init(rawValue:)) ?? .paper }
        set { formatRaw = newValue == .paper ? nil : newValue.rawValue }
    }
    var isAudio: Bool { format == .audio }

    /// "p. 120 of 340" or, for audiobooks, "2 h 10 min of 10 h 30 min".
    func position(_ value: Int? = nil, withTotal: Bool = true) -> String {
        let v = value ?? currentPage
        if isAudio {
            let now = ReadingTime.duration(v)
            guard withTotal, let total = pageCount else { return now }
            return String(localized: "\(now) of \(ReadingTime.duration(total))")
        }
        guard withTotal, let total = pageCount else { return String(localized: "p. \(v)") }
        return String(localized: "p. \(v) of \(total)")
    }

    /// 0…1, or nil when the page count is unknown.
    var progress: Double? {
        guard let pageCount, pageCount > 0 else { return nil }
        return min(1, Double(currentPage) / Double(pageCount))
    }

    /// Average minutes per page: from timed sessions when there are any, otherwise a typical adult pace.
    var minutesPerPage: Double {
        let timed = sessions.filter { ($0.minutes ?? 0) > 0 && $0.toPage > $0.fromPage }
        let pages = timed.reduce(0) { $0 + ($1.toPage - $1.fromPage) }
        let minutes = timed.reduce(0) { $0 + ($1.minutes ?? 0) }
        return pages > 0 ? Double(minutes) / Double(pages) : 1.2
    }

    /// Estimated minutes left, nil when the page count is unknown.
    func minutesLeft(fromPage page: Int? = nil) -> Int? {
        guard let pageCount else { return nil }
        if isAudio { return max(0, pageCount - (page ?? currentPage)) }   // what's left of the recording
        let left = max(0, pageCount - (page ?? currentPage))
        return Int((Double(left) * minutesPerPage).rounded())
    }

    /// When reading started: the first progress update, otherwise when it was added.
    var startedDate: Date {
        if let r = rereadStarted { return sessions.map(\.date).filter { $0 >= r }.min() ?? r }
        return sessions.map(\.date).min() ?? dateAdded
    }

    /// Finished reads, the current one included: "Read 2 times".
    var timesRead: Int { previousReads.count + (status == .read ? 1 : 0) }

    /// "Read it again": the finish so far becomes an earlier read, and a new read starts at the beginning.
    /// Returns a closure that puts everything back (for Undo).
    func readAgain() -> () -> Void {
        let previous = (status, dateFinished, currentPage, lastUpdated, previousReads, rereadStarted)
        previousReads.append(dateFinished ?? Date(timeIntervalSince1970: 0))
        status = .reading
        dateFinished = nil
        currentPage = 0
        rereadStarted = .now
        lastUpdated = .now
        return { [weak self] in
            guard let self else { return }
            (self.status, self.dateFinished, self.currentPage, self.lastUpdated, self.previousReads, self.rereadStarted) = previous
        }
    }

    /// Switching paper / e-book / audiobook keeps the reader's place: same share of the book, in the new unit.
    func switchFormat(to newFormat: BookFormat, length newLength: Int?) {
        let share = progress
        format = newFormat
        pageCount = newLength
        if let share, let newLength { currentPage = Int((share * Double(newLength)).rounded()) }
        else if newFormat == .audio || newLength == nil { currentPage = min(currentPage, newLength ?? currentPage) }
    }

    /// The start date only when it makes sense: an imported book is added long after it was finished,
    /// so "Started 28 November" next to "Finished 2 October" is hidden instead of shown wrong.
    var startedDateIfKnown: Date? {
        guard let finished = dateFinished else { return startedDate }
        return startedDate <= finished ? startedDate : nil
    }

    var sourceLabel: String {
        switch BookSource(rawValue: sourceRaw) ?? .manual {
        case .goodreads: String(localized: "Goodreads")
        case .storyGraph: String(localized: "StoryGraph")
        case .kindle: String(localized: "Kindle")
        case .manual: String(localized: "Added on this phone")
        }
    }

    /// Used to skip books that are already on the shelf.
    var matchKey: String {
        if let isbn, !isbn.isEmpty { return "isbn:\(isbn)" }
        return "t:\(title.lowercased())|\(author.lowercased())"
    }
}

/// One progress update: from page → to page, optionally how long and a note.
@Model
final class ReadingSession {
    var date: Date
    var fromPage: Int
    var toPage: Int
    var minutes: Int?
    var note: String?
    /// Handwritten note (PencilKit drawing). `note` keeps the recognised text for search, Astrid and VoiceOver.
    @Attribute(.externalStorage) var noteDrawing: Data?
    var book: Book?

    init(date: Date = .now, fromPage: Int, toPage: Int, minutes: Int? = nil, note: String? = nil) {
        self.date = date
        self.fromPage = fromPage
        self.toPage = toPage
        self.minutes = minutes
        self.note = note
    }
}

/// "About 3 h 20 min left"
nonisolated enum ReadingTime {
    /// "2 h 10 min", "45 min", "3 h".
    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m) min"
    }

    static func left(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        let text = h > 0 ? (m > 0 ? "\(h) h \(m) min" : "\(h) h") : "\(max(m, 1)) min"
        return String(localized: "About \(text) left")
    }
}

/// A line worth keeping (Flow 9). Read from a page photo on the phone, or typed.
@Model
final class Quote {
    var text: String
    var page: Int?
    var mood: String?
    var showOnWidget: Bool
    var fromPhoto: Bool
    var date: Date
    /// Handwritten quote (PencilKit drawing); `text` keeps what was read from it.
    @Attribute(.externalStorage) var drawing: Data?
    var book: Book?

    init(text: String, page: Int?, mood: String?, showOnWidget: Bool, fromPhoto: Bool) {
        self.text = text
        self.page = page
        self.mood = mood
        self.showOnWidget = showOnWidget
        self.fromPhoto = fromPhoto
        self.date = .now
    }
}
