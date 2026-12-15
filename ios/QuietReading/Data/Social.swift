import Foundation
import Observation

/// Friends, public profile and tandem reading (Figma › Mockups › 5.3, plan + research on Functionalities, 14 Dec 2026).
///
/// Decisions: private by default; friends are mutual (request → Accept / Ignore, the other person isn't told);
/// people find you by your invite link / QR code, or by your exact @name when your profile is public; search shows
/// name, @name and friends in common only. Tandem = two friends read the same book at the same time and see each
/// other's progress, notes and quotes; a note stays hidden until you reach its page.
///
/// Real friends need accounts and a small backend (Supabase, not built yet). Until then everything here lives on this
/// phone, and the reader can try the whole feature with sample friends ("Try with sample friends").
nonisolated enum SocialKeys {
    /// On = people can find you by your exact @name. Off (default) = only your link or QR code adds you.
    static let publicProfile = "socialPublicProfile"
    /// When the @name last changed (it can change once every 30 days).
    static let handleChanged = "socialHandleChanged"
    static let store = "social.v1"
}

/// Your @name: made for you from your first name + 4 digits ("ola4821"), never from your email
/// (Apple's Hide My Email gives a relay address). 3–20 letters, numbers, dots or underscores.
nonisolated enum Handle {
    static let minLength = 3, maxLength = 20
    static let changeEvery: TimeInterval = 30 * 24 * 3600

    static func make(from name: String) -> String {
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        let folded = first.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en"))
            .lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        let base = folded.count >= 2 ? String(folded.prefix(14)) : "reader"
        return base + String(format: "%04d", Int.random(in: 0...9999))
    }

    /// nil = fine, otherwise what to fix (shown under the field).
    static func problem(_ h: String) -> String? {
        if h.count < minLength { return String(localized: "Use at least 3 characters.") }
        if h.count > maxLength { return String(localized: "Use 20 characters or fewer.") }
        if !h.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "_") }) {
            return String(localized: "Use letters, numbers, dots and underscores only.")
        }
        if CompanionSafety.crossesLine(h) { return String(localized: "Please choose a different @name.") }
        return nil
    }

    static func clean(_ h: String) -> String {
        h.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "@", with: "")
    }

    /// Days until the @name can change again (0 = now).
    static func daysUntilChange(lastChanged: Double) -> Int {
        guard lastChanged > 0 else { return 0 }
        let left = lastChanged + changeEvery - Date.now.timeIntervalSince1970
        return left <= 0 ? 0 : Int((left / 86_400).rounded(.up))
    }

    /// Gives the reader an @name if they don't have one yet.
    @MainActor static func ensure() {
        let d = UserDefaults.standard
        if (d.string(forKey: ProfileKeys.handle) ?? "").isEmpty {
            d.set(make(from: d.string(forKey: ProfileKeys.name) ?? ""), forKey: ProfileKeys.handle)
        }
    }
}

nonisolated struct Friend: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var handle: String
    var readingTitle: String?
    var readingAuthor: String?
    var readingPercent: Int?
    var inCommon: Int = 0
    var sharedShelves: [String: Int] = [:]
    var isPublic: Bool = false
    var since: Date = .now
    // Public profile (Kaja, 15 Dec 2026). Optional, so profiles saved before still load.
    /// "About me" from their profile.
    var about: String?
    var booksThisYear: Int?
    /// Their last finished books, newest first.
    var recentlyFinished: [SharedBook]?
    var favouriteGenres: [String]?
}

nonisolated extension Friend {
    /// Search by name or @name, ignoring case and accents ("zosia", "@zos", "Zośka" all find Zosia's friends).
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "@", with: "")
        guard !q.isEmpty else { return true }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return name.range(of: q, options: opts) != nil || handle.range(of: q, options: opts) != nil
    }
}

/// A book on someone else's profile (title, author, their rating).
nonisolated struct SharedBook: Codable, Hashable, Sendable {
    var title: String
    var author: String
    var stars: Double?
}

nonisolated struct TandemNote: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case quote, note }
    var id = UUID()
    var mine: Bool
    var kind: Kind
    var page: Int
    var text: String
}

nonisolated struct Tandem: Codable, Identifiable, Hashable, Sendable {
    enum Status: String, Codable, Sendable { case invited, active, incoming }
    var id = UUID()
    var friendID: String
    var bookTitle: String
    var bookAuthor: String
    /// `Book.matchKey` of the reader's own copy.
    var bookKey: String
    var pageCount: Int?
    var finishBy: Date?
    var status: Status
    var started: Date = .now
    var friendPage: Int = 0
    var friendNotes: [TandemNote] = []
}

@MainActor @Observable
final class SocialStore {
    static let shared = SocialStore()

    private(set) var friends: [Friend] = []
    private(set) var requests: [Friend] = []
    private(set) var sent: [String] = []
    private(set) var blocked: [String] = []
    private(set) var tandems: [Tandem] = []
    /// Sample friends are on (the only way to try friends until accounts exist).
    private(set) var isSample = false

    private struct Saved: Codable {
        var friends: [Friend]; var requests: [Friend]; var sent: [String]; var blocked: [String]; var tandems: [Tandem]; var isSample: Bool
    }

    private init() { load() }

    // MARK: Reading

    func friend(_ id: String) -> Friend? { friends.first { $0.id == id } }
    func tandem(for book: Book) -> Tandem? { tandems.first { $0.bookKey == book.matchKey && $0.status != .incoming } }
    var incoming: [Tandem] { tandems.filter { $0.status == .incoming } }

    /// Exact @name only, and only people with a public profile (or someone already a friend).
    func search(_ query: String) -> Friend? {
        let h = Handle.clean(query)
        guard h.count >= Handle.minLength else { return nil }
        let everyone = friends + (isSample ? Self.sampleDirectory : [])
        return everyone.first { $0.handle == h && ($0.isPublic || friends.contains($0)) && !blocked.contains($0.id) }
    }

    func isFriend(_ id: String) -> Bool { friends.contains { $0.id == id } }
    func isRequested(_ id: String) -> Bool { sent.contains(id) }

    // MARK: Friends

    func sendRequest(to f: Friend) {
        guard !sent.contains(f.id), !isFriend(f.id) else { return }
        sent.append(f.id); save()
        // Sample friends say yes after a moment, so the whole flow can be tried.
        if isSample {
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard let self, self.sent.contains(f.id) else { return }
                self.sent.removeAll { $0 == f.id }
                self.friends.append(f); self.save()
            }
        }
    }

    func accept(_ f: Friend) { requests.removeAll { $0.id == f.id }; friends.append(f); save() }
    func ignore(_ f: Friend) { requests.removeAll { $0.id == f.id }; save() }

    func remove(_ f: Friend) {
        friends.removeAll { $0.id == f.id }
        tandems.removeAll { $0.friendID == f.id }
        save()
    }

    /// Silent: ends the friendship and any tandem, and they can't find or add you.
    func block(_ f: Friend) { remove(f); requests.removeAll { $0.id == f.id }; blocked.append(f.id); save() }

    // MARK: Tandem

    func invite(_ f: Friend, to book: Book, finishBy: Date?) {
        var t = Tandem(friendID: f.id, bookTitle: book.title, bookAuthor: book.author, bookKey: book.matchKey,
                       pageCount: book.pageCount, finishBy: finishBy, status: .invited)
        tandems.removeAll { $0.bookKey == t.bookKey }
        tandems.append(t); save()
        if isSample {
            let id = t.id
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard let self, let i = self.tandems.firstIndex(where: { $0.id == id }) else { return }
                t = self.tandems[i]
                t.status = .active
                t.friendPage = min(t.pageCount ?? 40, 12)
                self.tandems[i] = t; self.save()
            }
        }
    }

    /// Accepting an invite: the book joins Reading now (the caller adds it to the library).
    func start(_ t: Tandem, bookKey: String) {
        guard let i = tandems.firstIndex(where: { $0.id == t.id }) else { return }
        tandems[i].status = .active; tandems[i].bookKey = bookKey; tandems[i].started = .now; save()
    }

    func decline(_ t: Tandem) { tandems.removeAll { $0.id == t.id }; save() }
    func leave(_ t: Tandem) { tandems.removeAll { $0.id == t.id }; save() }

    // MARK: Sample friends

    func useSample(currentBook: Book?) {
        isSample = true
        friends = Array(Self.sampleDirectory.prefix(3))
        requests = [Self.sampleDirectory[3]]
        sent = []; blocked = []
        tandems = []
        if let b = currentBook, let zosia = friends.first(where: { $0.id == "s-zosia" }) {
            var t = Tandem(friendID: zosia.id, bookTitle: b.title, bookAuthor: b.author, bookKey: b.matchKey,
                           pageCount: b.pageCount, status: .active)
            let total = b.pageCount ?? 300
            let ahead = min(total, max(b.currentPage + total / 16, total / 5))
            t.friendPage = ahead
            t.started = Calendar.current.date(byAdding: .day, value: -12, to: .now) ?? .now
            t.friendNotes = [
                TandemNote(mine: false, kind: .note, page: max(1, b.currentPage - total / 20), text: String(localized: "I did not see that coming. Talk tomorrow?")),
                TandemNote(mine: false, kind: .note, page: ahead, text: String(localized: "Okay, this chapter. Tell me when you get here.")),
            ]
            tandems.append(t)
        }
        // An invite to try accepting: Ania wants to read Threshing Day together.
        tandems.append(Tandem(friendID: "s-ania", bookTitle: "Threshing Day", bookAuthor: "Rebecca Yarros",
                              bookKey: "t:threshing day|rebecca yarros", pageCount: 254, status: .incoming, friendPage: 9))
        save()
    }

    func clearSample() {
        isSample = false
        friends = []; requests = []; sent = []; blocked = []; tandems = []
        save()
    }

    /// Public profiles that sample search can find (only exact @names).
    static let sampleDirectory: [Friend] = [
        Friend(id: "s-zosia", name: "Zosia", handle: "zosia.reads", readingTitle: "Burn of the Everflame", readingAuthor: "Penn Cole", readingPercent: 52,
               inCommon: 1, sharedShelves: ["Favourites": 14, "Book club": 6], isPublic: true,
               about: String(localized: "Fantasy and slow-burn romance. Book club on Thursdays."), booksThisYear: 31,
               recentlyFinished: [SharedBook(title: "Fourth Wing", author: "Rebecca Yarros", stars: 5),
                                  SharedBook(title: "The Last Wish", author: "Andrzej Sapkowski", stars: 4.5),
                                  SharedBook(title: "Heat of the Everflame", author: "Penn Cole", stars: 4)],
               favouriteGenres: [String(localized: "Romantasy"), String(localized: "Fantasy")]),
        Friend(id: "s-ania", name: "Ania", handle: "ania2207", readingTitle: "Threshing Day", readingAuthor: "Rebecca Yarros", readingPercent: 4,
               inCommon: 2, sharedShelves: ["Romantasy": 22], isPublic: false,
               about: String(localized: "Mostly romantasy, sometimes a thriller."), booksThisYear: 18,
               recentlyFinished: [SharedBook(title: "Onyx Storm", author: "Rebecca Yarros", stars: 4.5),
                                  SharedBook(title: "A Court of Thorns and Roses", author: "Sarah J. Maas", stars: 4)],
               favouriteGenres: [String(localized: "Romantasy"), String(localized: "Thriller")]),
        Friend(id: "s-kasia", name: "Kasia", handle: "kasia.k", readingTitle: "Whistler", readingAuthor: "Ann Patchett", readingPercent: 61,
               inCommon: 0, sharedShelves: [:], isPublic: false, booksThisYear: 12,
               recentlyFinished: [SharedBook(title: "Tom Lake", author: "Ann Patchett", stars: 5),
                                  SharedBook(title: "Lessons in Chemistry", author: "Bonnie Garmus", stars: 4)],
               favouriteGenres: [String(localized: "Literary fiction")]),
        Friend(id: "s-maja", name: "Maja", handle: "maja.reads", readingTitle: "Godsgrave", readingAuthor: "Jay Kristoff", readingPercent: 38,
               inCommon: 1, sharedShelves: ["Favourites": 9], isPublic: true,
               about: String(localized: "Dark fantasy, long series, big maps."), booksThisYear: 24,
               recentlyFinished: [SharedBook(title: "Nevernight", author: "Jay Kristoff", stars: 5),
                                  SharedBook(title: "The Name of the Wind", author: "Patrick Rothfuss", stars: 4.5)],
               favouriteGenres: [String(localized: "Dark fantasy"), String(localized: "Fantasy")]),
        Friend(id: "s-ewa", name: "Ewa", handle: "ewa.reads", readingTitle: "The Nightingale", readingAuthor: "Kristin Hannah", readingPercent: 20,
               inCommon: 1, sharedShelves: ["Book club": 6], isPublic: true,
               about: String(localized: "Historical fiction, with tissues nearby."), booksThisYear: 20,
               recentlyFinished: [SharedBook(title: "The Four Winds", author: "Kristin Hannah", stars: 4.5),
                                  SharedBook(title: "All the Light We Cannot See", author: "Anthony Doerr", stars: 5)],
               favouriteGenres: [String(localized: "Historical fiction")]),
    ]

    // MARK: Storage

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: SocialKeys.store),
              let s = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        friends = s.friends; requests = s.requests; sent = s.sent; blocked = s.blocked; tandems = s.tandems; isSample = s.isSample
    }

    private func save() {
        let s = Saved(friends: friends, requests: requests, sent: sent, blocked: blocked, tandems: tandems, isSample: isSample)
        if let data = try? JSONEncoder().encode(s) { UserDefaults.standard.set(data, forKey: SocialKeys.store) }
    }

    /// "Delete everything on this phone".
    func eraseAll() { clearSample(); UserDefaults.standard.removeObject(forKey: SocialKeys.store) }

    /// Link that adds you as a friend (and can carry a book for a tandem). Opens the app once links are live.
    static func inviteLink(handle: String, book: String? = nil) -> URL {
        var c = URLComponents(string: "https://quietreading.app/add/\(handle)")!
        if let book { c.queryItems = [URLQueryItem(name: "book", value: book)] }
        return c.url!
    }
}
