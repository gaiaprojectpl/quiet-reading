import SwiftUI
import SwiftData

/// Flow 7 › Step 1 · Library: shelves with counts, a 3-column grid, search, sort & filter.
/// On the open iPhone Duo the selected book's details sit on the right page.
struct LibraryView: View {
    var onAddBook: () -> Void = {}
    var onImport: () -> Void = {}
    /// Opens a specific shelf (e.g. Home › Up next › See all → Want to read). `.unsorted` opens All.
    var requestedShelf: Binding<ReadingStatus?> = .constant(nil)

    @Environment(\.theme) private var theme
    @Environment(\.duoLayout) private var duo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @Query private var books: [Book]

    @State private var shelf: ReadingStatus = .reading
    @State private var searching = false
    @State private var query = ""
    @State private var filter = LibraryFilter()
    @State private var showFilter = false
    @State private var path: [Book] = []
    @State private var selected: Book?
    @State private var pickedInitialShelf = false
    /// One of the reader's own shelves, when its chip is chosen (then `shelf` is ignored).
    @State private var ownShelf: String?
    @AppStorage(OwnShelves.key) private var storedShelves = ""
    @State private var naming: ShelfNaming?
    @State private var shelfName = ""
    @State private var deletingShelf: String?

    /// "New shelf" or "Rename" for an own shelf.
    private struct ShelfNaming: Identifiable { var renaming: String?; var id: String { renaming ?? "+" } }

    var body: some View {
        if books.isEmpty {
            emptyLibrary
        } else if duo.mode == .book {
            HStack(spacing: duo.fold.width) {
                NavigationStack { shelves }
                    .frame(width: duo.fold.minX)
                Group {
                    if let selected, books.contains(selected) {
                        NavigationStack {
                            BookDetailView(book: selected, showsBack: false, onRemoved: { self.selected = nil })
                        }
                        .id(selected.persistentModelID)
                    } else {
                        DuoIllustrationPage()
                    }
                }
            }
            .background(theme.backdrop.ignoresSafeArea())
        } else {
            NavigationStack(path: $path) {
                shelves
                    .navigationDestination(for: Book.self) { BookDetailView(book: $0) }
            }
        }
    }

    // MARK: Library with books

    private var shelves: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                ScreenHeader(title: "Library") { topIcons; QsProfileButton() }
                if searching { searchField } else { InlineAddBook(books: books, onAddByPhoto: onAddBook) }
                shelfChips
                content
                    .gentleAnimation(shelf)
                    .gentleAnimation(ownShelf)
                    .gentleAnimation(filter)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .padding(.bottom, Space.s40)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(theme.backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showFilter) {
            SortFilterSheet(filter: $filter, books: shelfBooks)
        }
        .alert(naming?.renaming == nil ? "New shelf" : "Rename shelf", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Shelf name", text: $shelfName)
            Button("Cancel", role: .cancel) {}
            Button(naming?.renaming == nil ? "Make shelf" : "Save") { saveShelfName() }
        } message: {
            Text(naming?.renaming == nil ? "For example Favourites or Book club." : "The books on it stay where they are.")
        }
        .alert("Delete the shelf “\(deletingShelf ?? "")”?", isPresented: Binding(get: { deletingShelf != nil }, set: { if !$0 { deletingShelf = nil } })) {
            Button("Cancel", role: .cancel) {}
            Button("Delete shelf", role: .destructive) {
                if let name = deletingShelf {
                    OwnShelves.delete(name, books: books)
                    try? context.save()
                    if ownShelf == name { ownShelf = nil; shelf = .unsorted }
                }
            }
        } message: {
            Text("Its books stay in your Library.")
        }
        .onAppear(perform: pickInitialShelf)
        .onChange(of: requestedShelf.wrappedValue, initial: true) { _, wanted in
            guard let wanted else { return }
            pickedInitialShelf = true
            shelf = wanted
            ownShelf = nil
            path = []
            requestedShelf.wrappedValue = nil
        }
        #if DEBUG
        // Test builds only: `-qsLibrary detail | move | sort | empty | search`.
        .task {
            switch UserDefaults.standard.string(forKey: "qsLibrary") {
            case "detail", "move", "quotes", "quoteselect", "quotetype", "margin", "edit", "moods", "editquote", "editnote", "notes", "timer", "duonote", "duoquote", "shelves": if let b = books.first(where: { $0.status == .reading }) { open(b) }
            case "sort": showFilter = true
            case "empty": shelf = .stopped
            case "own": ownShelf = ownShelves.first
            case "search": searching = true; query = "tolkien"
            default: break
            }
        }
        #endif
    }

    private var topIcons: some View {
        HStack(spacing: 0) {
            iconButton("qs.search", label: searching ? "Close search" : "Search") {
                searching.toggle()
                if !searching { query = "" }
            }
            iconButton("qs.sort", label: "Sort and filter") { showFilter = true }
        }
    }

    private func iconButton(_ icon: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon)
                .resizable()
                .frame(width: Size.iconL, height: Size.iconL)
                .foregroundStyle(theme.palette.ink)
                .frame(width: Size.touchIos, height: Size.touchIos)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var searchField: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text("Search")
                .font(.footnote.weight(.medium))
                .foregroundStyle(theme.palette.ink2)
            HStack(spacing: Space.s8) {
                Image("qs.search")
                    .resizable()
                    .frame(width: Size.iconM, height: Size.iconM)
                    .foregroundStyle(theme.palette.ink2)
                    .accessibilityHidden(true)
                TextField("Title or author", text: $query)
                    .font(.body)
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
            }
            .padding(.horizontal, Space.s16)
            .frame(minHeight: Size.field)
            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous)
                .strokeBorder(theme.palette.lineStrong, lineWidth: Size.stroke))
        }
    }

    private var shelfChips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s8) {
                    // All: every book you own, including ones not sorted onto a shelf yet (Kaja, 30 Nov).
                    QsChip(title: "\(String(localized: "All")) \(books.count)", isSelected: ownShelf == nil && shelf == .unsorted) { pick(.unsorted) }
                        .id(ReadingStatus.unsorted.rawValue)
                    ForEach(ReadingStatus.shelves, id: \.self) { s in
                        QsChip(title: "\(s.shelfName) \(count(s))", isSelected: ownShelf == nil && shelf == s) { pick(s) }
                            .id(s.rawValue)
                    }
                    // The reader's own shelves, after a thin divider (Kaja, 12 Dec 2026).
                    Rectangle().fill(theme.palette.line).frame(width: Size.stroke, height: Space.s20)
                        .accessibilityHidden(true)
                    ForEach(ownShelves, id: \.self) { name in
                        QsChip(title: "\(name) \(books.filter { $0.shelves.contains(name) }.count)", isSelected: ownShelf == name) { ownShelf = name }
                            .id("own:" + name)
                            .contextMenu {
                                Button { shelfName = name; naming = ShelfNaming(renaming: name) } label: { Label("Rename", image: "qs.pencil") }
                                Button(role: .destructive) { deletingShelf = name } label: { Label("Delete shelf", image: "qs.trash") }
                            }
                            .accessibilityHint("Touch and hold to rename or delete")
                    }
                    QsChip(title: String(localized: "New shelf"), icon: "qs.plus") { shelfName = ""; naming = ShelfNaming() }
                }
            }
            // Scroll edge to edge of the app's area, but never into the Duo's clock / Wi-Fi column.
            .contentMargins(.horizontal, Space.s20, for: .scrollContent)
            .padding(.horizontal, -Space.s20)
            // Scroll views draw into safe areas by default; stop at the app's edge.
            .clipped()
            // Keep the selected shelf in view, gliding to it.
            .onChange(of: ownShelf.map { "own:" + $0 } ?? shelf.rawValue, initial: true) { _, id in
                withAnimation(reduceMotion ? nil : .easeOut(duration: Motion.base)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    @ViewBuilder private var content: some View {
        let visible = visibleBooks
        if visible.isEmpty {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                noResults
            } else if let ownShelf {
                EmptyShelf(shelf: .unsorted, ownShelf: ownShelf)
            } else {
                EmptyShelf(shelf: shelf)
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s12, alignment: .top), count: 3),
                      alignment: .leading, spacing: Space.s16) {
                ForEach(visible) { book in
                    Button { open(book) } label: { LibraryTile(book: book, showsShelf: ownShelf == nil && shelf == .unsorted) }
                        .buttonStyle(QsPressStyle())
                        // Long press: move it to another shelf, open it, or delete it.
                        .bookMenu(book) { open(book) }
                }
            }
            .transition(.opacity)
        }
    }

    /// Flow 7 › No search results.
    private var noResults: some View {
        VStack(spacing: Space.s12) {
            Image("qs.search")
                .resizable()
                .frame(width: Space.s40, height: Space.s40)
                .foregroundStyle(theme.palette.ink)
                .accessibilityHidden(true)
            Text("No books match “\(query)”")
                .font(theme.headline(22, relativeTo: .title2))
                .foregroundStyle(theme.palette.ink)
                .multilineTextAlignment(.center)
            Text("Check the spelling, or add the book by photographing its cover.")
                .font(.subheadline)
                .foregroundStyle(theme.palette.ink2)
                .multilineTextAlignment(.center)
            Button(action: onAddBook) {
                Label { Text("Add by photo") } icon: { Image("qs.camera").resizable().frame(width: Size.iconM, height: Size.iconM) }
            }
            .buttonStyle(QsButtonStyle(priority: .primary))
            .padding(.top, Space.s4)
        }
        .padding(.top, Space.s40)
        .frame(maxWidth: .infinity)
    }

    // MARK: Empty library (no books at all) – Flow 10 › Library · empty

    private var emptyLibrary: some View {
        ScreenScaffold(title: "Library", showsProfile: true) {
            EmptyStateView(
                icon: "qs.library",
                title: "Your library starts here",
                message: "Add books by photo, title or barcode, or bring them over from Goodreads."
            )
        } actions: {
            Button("Add a book", action: onAddBook)
                .buttonStyle(QsButtonStyle(priority: .primary))
            Button("Import a library", action: onImport)
                .buttonStyle(QsButtonStyle(priority: .outline))
        }
    }

    // MARK: Data

    private func count(_ s: ReadingStatus) -> Int { s == .unsorted ? books.count : books.filter { $0.status == s }.count }

    private func move(_ book: Book, to s: ReadingStatus) {
        let undo = book.move(to: s)
        try? context.save()
        notifications.show(String(localized: "Moved to \(s.shelfName)"), message: String(localized: "“\(book.title)” is on its new shelf."),
                           kind: .info, actionTitle: String(localized: "Undo")) { [context] in
            undo()
            try? context.save()
        }
    }

    private var visibleBooks: [Book] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return filter.apply(to: shelfBooks)
            .filter { q.isEmpty || $0.title.lowercased().contains(q) || $0.author.lowercased().contains(q) }
    }

    /// The books on the chosen chip, before sort, filter and search.
    private var shelfBooks: [Book] {
        if let ownShelf { return books.filter { $0.shelves.contains(ownShelf) } }
        return shelf == .unsorted ? books : books.filter { $0.status == shelf }
    }

    private var ownShelves: [String] { OwnShelves.all(stored: storedShelves, books: books) }

    private func pick(_ s: ReadingStatus) {
        ownShelf = nil
        shelf = s
    }

    private func saveShelfName() {
        if let old = naming?.renaming {
            OwnShelves.rename(old, to: shelfName, books: books)
            try? context.save()
            if ownShelf == old { ownShelf = shelfName.trimmingCharacters(in: .whitespacesAndNewlines) }
        } else if let name = OwnShelves.add(shelfName) {
            ownShelf = name
        }
        naming = nil
    }

    private func open(_ book: Book) {
        if duo.mode == .book { selected = book } else { path.append(book) }
    }

    /// Start on the first shelf that has books.
    private func pickInitialShelf() {
        guard !pickedInitialShelf else { return }
        pickedInitialShelf = true
        if count(shelf) == 0, let first = ReadingStatus.shelves.first(where: { count($0) > 0 }) { shelf = first }
    }
}

// MARK: - Tile

/// Figma: Books › Book grid cell. Cover, title, then progress (reading) or ★ rating.
private struct LibraryTile: View {
    let book: Book
    /// In All: books not sorted onto a shelf yet get a small "Not sorted yet" tag.
    var showsShelf = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            BookCover(source: .data(book.coverData), title: book.title, width: nil)
            Text(book.title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(theme.palette.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if showsShelf && book.status == .unsorted {
                Text("Not sorted yet")
                    .font(.caption2.weight(.medium)).foregroundStyle(theme.palette.accentInk)
                    .padding(.horizontal, Space.s8).padding(.vertical, Space.s2)
                    .background(theme.palette.soft, in: Capsule())
            } else if book.status == .reading, let progress = book.progress, book.currentPage > 0 {
                QsProgressBar(value: progress, size: .s)
            } else if let stars = book.stars ?? book.rating.map(Double.init) {
                Text("★ \(stars.formatted())")
                    .font(.caption)
                    .foregroundStyle(theme.palette.ink2)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(showsShelf && book.status == .unsorted ? "\(book.title), \(book.author), not sorted yet" : "\(book.title), \(book.author)"))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Touch and hold to move it to a shelf")
    }
}

// MARK: - Empty shelf (Flow 7 › Empty shelf)

private struct EmptyShelf: View {
    let shelf: ReadingStatus
    var ownShelf: String? = nil
    @Environment(\.theme) private var theme

    private var message: LocalizedStringKey {
        if ownShelf != nil { return "Add books to this shelf from a book’s page, or touch and hold a book." }
        return switch shelf {
        case .reading: "Books you’re reading show up here. Pick one from Want to read when you’re ready."
        case .toRead: "Books you’d like to read one day land here."
        case .read: "Finished books gather here, one by one."
        case .stopped: "Books you stop reading land here. No judgement."
        case .unsorted: "Every book you own shows up here."
        }
    }

    var body: some View {
        VStack(spacing: Space.s12) {
            // Three soft book spines.
            HStack(alignment: .bottom, spacing: 0) {
                RoundedRectangle(cornerRadius: theme.radii.cover).fill(theme.palette.soft)
                    .frame(width: 64, height: 96).rotationEffect(.degrees(-7))
                RoundedRectangle(cornerRadius: theme.radii.cover).fill(theme.palette.soft2)
                    .frame(width: 64, height: 96)
                RoundedRectangle(cornerRadius: theme.radii.cover).fill(theme.palette.soft)
                    .frame(width: 64, height: 96).rotationEffect(.degrees(7))
            }
            .padding(.vertical, Space.s8)
            .accessibilityHidden(true)
            Text("Nothing here, and that’s fine")
                .font(theme.headline(22, relativeTo: .title2))
                .foregroundStyle(theme.palette.ink)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(theme.palette.ink2)
                .multilineTextAlignment(.center)
        }
        .padding(.top, Space.s40)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .gentleAppear()
    }
}

// MARK: - Sort & filter

enum LibrarySort: CaseIterable {
    case recent, title, author, rating

    var label: String {
        switch self {
        case .recent: String(localized: "Recently updated")
        case .title: String(localized: "Title")
        case .author: String(localized: "Author")
        case .rating: String(localized: "My rating")
        }
    }
}

enum FinishedIn: CaseIterable, Hashable {
    case thisYear, lastYear, earlier

    var label: String {
        let year = Calendar.current.component(.year, from: .now)
        switch self {
        case .thisYear: return String(year)
        case .lastYear: return String(year - 1)
        case .earlier: return String(localized: "Earlier")
        }
    }

    func contains(_ date: Date?) -> Bool {
        guard let date else { return false }
        let year = Calendar.current.component(.year, from: .now)
        let y = Calendar.current.component(.year, from: date)
        switch self {
        case .thisYear: return y == year
        case .lastYear: return y == year - 1
        case .earlier: return y < year - 1
        }
    }
}

struct LibraryFilter: Equatable {
    var sort: LibrarySort = .recent
    var moods: Set<String> = []
    var finishedIn: Set<FinishedIn> = []

    func apply(to books: [Book]) -> [Book] {
        books
            .filter { moods.isEmpty || !moods.isDisjoint(with: $0.moods) }
            .filter { book in finishedIn.isEmpty || finishedIn.contains { $0.contains(book.dateFinished) } }
            .sorted(by: isOrderedBefore)
    }

    private func isOrderedBefore(_ a: Book, _ b: Book) -> Bool {
        switch sort {
        case .recent: return a.lastUpdated > b.lastUpdated
        case .title: return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        case .author: return a.author.localizedCaseInsensitiveCompare(b.author) == .orderedAscending
        case .rating: return Self.rating(a) > Self.rating(b)
        }
    }

    private static func rating(_ book: Book) -> Double {
        if let stars = book.stars { return stars }
        return Double(book.rating ?? 0)
    }
}

/// Flow 7 › Sort & filter sheet. Changes apply with "Show N books".
private struct SortFilterSheet: View {
    @Binding var filter: LibraryFilter
    /// The books on the chosen shelf (for "Show N books").
    let books: [Book]
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var draft = LibraryFilter()

    private var moodOptions: [String] {
        let used = Set(books.flatMap(\.moods))
        let base = ["Cozy", "Slow", "Hopeful", "Dark", "Funny"]
        return base + used.subtracting(base).sorted()
    }

    private var resultCount: Int { draft.apply(to: books).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("Sort & filter")
                    .font(theme.headline(24, relativeTo: .title2))
                    .foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                section("Sort by") {
                    ForEach(LibrarySort.allCases, id: \.self) { s in
                        QsChip(title: s.label, isSelected: draft.sort == s) { draft.sort = s }
                    }
                }
                section("Mood") {
                    ForEach(moodOptions, id: \.self) { mood in
                        QsChip(title: String(localized: String.LocalizationValue(mood)), isSelected: draft.moods.contains(mood)) {
                            if draft.moods.contains(mood) { draft.moods.remove(mood) } else { draft.moods.insert(mood) }
                        }
                    }
                }
                section("Finished in") {
                    ForEach(FinishedIn.allCases, id: \.self) { f in
                        QsChip(title: f.label, isSelected: draft.finishedIn.contains(f)) {
                            if draft.finishedIn.contains(f) { draft.finishedIn.remove(f) } else { draft.finishedIn.insert(f) }
                        }
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(resultCount == 1 ? "Show 1 book" : "Show \(resultCount) books") {
                filter = draft
                dismiss()
            }
            .buttonStyle(QsButtonStyle(priority: .primary))
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s12)
            .padding(.bottom, QsLayout.actionsAboveBottomLine)
            .background(theme.palette.surface)
        }
        .background(theme.palette.surface.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(theme.radii.sheet)
        .onAppear { draft = filter }
    }

    private func section<C: View>(_ title: LocalizedStringKey, @ViewBuilder chips: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(title)
                .textCase(.uppercase)
                .font(.caption.weight(.semibold))
                .tracking(0.72)
                .foregroundStyle(theme.palette.ink2)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: Space.s8) { chips() }
        }
    }
}
