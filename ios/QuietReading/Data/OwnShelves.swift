import Foundation

/// The reader's own shelves ("Favourites", "2024 reads"), shown as extra chips after the four status shelves
/// in the Library (Kaja, 12 Dec 2026). A book keeps its status and can be on several own shelves (`Book.shelves`).
/// The order, and shelves that are still empty, are kept here as one string in UserDefaults
/// (`@AppStorage(OwnShelves.key)`), one name per line, so views update when it changes.
nonisolated enum OwnShelves {
    static let key = "ownShelves"

    static func names(_ stored: String) -> [String] {
        stored.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
    }

    static func stored() -> [String] { names(UserDefaults.standard.string(forKey: key) ?? "") }

    static func save(_ names: [String]) { UserDefaults.standard.set(names.joined(separator: "\n"), forKey: key) }

    /// Every shelf: the saved order first, then any name found only on books.
    @MainActor static func all(stored: String, books: [Book]) -> [String] {
        var list = names(stored)
        for name in books.flatMap(\.shelves) where !list.contains(where: { same($0, name) }) { list.append(name) }
        return list
    }

    /// Adds a shelf by name. Returns the name used (an existing one when it only differs in case), or nil when empty.
    @discardableResult
    static func add(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
        guard !name.isEmpty else { return nil }
        var list = stored()
        if let existing = list.first(where: { same($0, name) }) { return existing }
        list.append(name)
        save(list)
        return name
    }

    @MainActor static func rename(_ old: String, to raw: String, books: [Book]) {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != old else { return }
        save(stored().map { $0 == old ? name : $0 })
        for book in books where book.shelves.contains(old) {
            book.shelves = book.shelves.map { $0 == old ? name : $0 }.uniquedIgnoringCase()
        }
    }

    /// Removes the shelf. The books stay in the Library.
    @MainActor static func delete(_ name: String, books: [Book]) {
        save(stored().filter { $0 != name })
        for book in books where book.shelves.contains(name) { book.shelves.removeAll { $0 == name } }
    }

    static func same(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }

    /// Goodreads writes shelf names like "2024-reads" or "book_club": make them read like words ("2024 reads").
    static func displayName(_ raw: String) -> String {
        let spaced = raw.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            .split(separator: " ").joined(separator: " ")
        guard let first = spaced.first else { return spaced }
        return first.uppercased() + spaced.dropFirst()
    }
}

nonisolated extension Array where Element == String {
    /// Keeps the first of each name (ignoring case), in order.
    func uniquedIgnoringCase() -> [String] {
        var out: [String] = []
        for s in self where !out.contains(where: { OwnShelves.same($0, s) }) { out.append(s) }
        return out
    }
}
