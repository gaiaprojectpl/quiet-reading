import SwiftUI
import SwiftData

/// Flow 12 › 4 · Book preview and › 5 · Added to Want to read.
/// Adding never starts a book: it goes to Want to read unless the reader says they're reading it.
struct ExploreBookView: View {
    let book: ExploreBook
    /// Where back goes: "Explore", or the author's name when opened from their page.
    var backTitle: String = String(localized: "Explore")
    /// Opened from Astrid: why she suggested it.
    var astridReason: String? = nil
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @Environment(\.duoLayout) private var duo
    @Environment(CompanionStore.self) private var companion
    @Query private var shelf: [Book]
    @State private var about: String?
    @State private var aboutLoaded = false
    @State private var expanded = false
    @State private var openShelfBook: Book?
    @State private var openAuthor: ExploreAuthor?
    @State private var series: WorkIndex.Series?
    @State private var openSeries: WorkIndex.Series?

    /// The same book already on the reader's shelf (title + author, or ISBN).
    private var onShelf: Book? {
        let key = ExploreAdder.key(title: book.title, author: book.author)
        return shelf.first { ExploreAdder.key(title: $0.title, author: $0.author) == key || ($0.isbn != nil && $0.isbn == book.isbn) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: Space.s12) {
                ExploreCover(book: book, width: Size.coverL - Space.s16, large: true)
                    .padding(.bottom, Space.s8)
                Text(book.title)
                    .font(theme.headline(28, relativeTo: .title))
                    .foregroundStyle(theme.palette.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                // Series, quietly under the title: "Book 2 of The Expanse". Tap for every book in it.
                if let series {
                    Button { openSeries = series } label: {
                        HStack(spacing: Space.s4) {
                            Text(ExploreCatalog.seriesLine(series)).font(.subheadline).foregroundStyle(theme.palette.accentInk)
                                .multilineTextAlignment(.center)
                            Image("qs.chevron").resizable().frame(width: Size.iconS, height: Size.iconS)
                                .foregroundStyle(theme.palette.accentInk).accessibilityHidden(true)
                        }
                        .frame(minHeight: Size.touchIos)
                    }
                    .buttonStyle(QsPressStyle())
                    .accessibilityHint("Shows every book in the series")
                    .transition(.opacity)
                }
                if let author = book.firstAuthor {
                    // Tap the author to see their other books.
                    Button { openAuthor = author } label: {
                        HStack(spacing: Space.s4) {
                            Text(book.author).font(.body.weight(.medium)).foregroundStyle(theme.palette.accentInk)
                                .multilineTextAlignment(.center)
                            Image("qs.chevron").resizable().frame(width: Size.iconS, height: Size.iconS)
                                .foregroundStyle(theme.palette.accentInk).accessibilityHidden(true)
                        }
                        .frame(minHeight: Size.touchIos)
                    }
                    .buttonStyle(QsPressStyle())
                    .accessibilityHint("Shows their other books")
                } else if !book.author.isEmpty {
                    Text(book.author).font(.body).foregroundStyle(theme.palette.ink2)
                }
                if let rating = book.rating, let n = book.ratingsCount, n > 0 { ratingRow(rating, n) }
                facts
                if let astridReason, !astridReason.isEmpty { astridCard(astridReason) }
                aboutSection
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { actions }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack { QsBackButton(title: LocalizedStringKey(backTitle)); Spacer() }
                .padding(.horizontal, Space.s12)
                .background(theme.palette.bgEnd)
        }
        .background(theme.backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { companion.buttonHidden = true }
        .onDisappear { companion.buttonHidden = false }
        .task {
            about = await ExploreCatalog.description(for: book)
            aboutLoaded = true
        }
        .task {
            let s = await ExploreCatalog.series(for: book)
            withAnimation(.easeOut(duration: Motion.base)) { series = s }
        }
        .navigationDestination(item: $openSeries) { SeriesView(series: $0, author: book.author.components(separatedBy: ", ").first ?? book.author, backTitle: book.title) }
        .navigationDestination(item: $openShelfBook) { BookDetailView(book: $0) }
        .navigationDestination(item: $openAuthor) { ExploreAuthorView(author: $0) }
    }

    /// Opened from Astrid's chat: why she picked it (same card as before, now on the full book page).
    private func astridCard(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack(spacing: Space.s4) {
                Image("qs.sparkles").resizable().frame(width: 12, height: 12)
                Text("Suggested by Astrid · AI")
            }
            .font(.caption.weight(.medium)).foregroundStyle(theme.palette.aiInk)
            .padding(.horizontal, Space.s8).padding(.vertical, Space.s4)
            .background(theme.palette.aiSoft, in: Capsule())
            Text(reason).font(.subheadline).foregroundStyle(theme.palette.ink)
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.soft2, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func ratingRow(_ rating: Double, _ count: Int) -> some View {
        HStack(spacing: Space.s8) {
            HStack(spacing: Space.s2) {
                ForEach(1...5, id: \.self) { i in
                    Image(rating >= Double(i) - 0.25 ? "qs.star-fill" : rating >= Double(i) - 0.75 ? "qs.star-half" : "qs.star-empty")
                        .resizable().frame(width: Size.iconM - 2, height: Size.iconM - 2)
                        .foregroundStyle(theme.palette.accent)
                }
            }
            Text("\(rating.formatted(.number.precision(.fractionLength(1)))) · \(count.formatted(.number.notation(.compactName))) ratings on Open Library")
                .font(.footnote).foregroundStyle(theme.palette.ink2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Rated \(rating.formatted(.number.precision(.fractionLength(1)))) out of 5 by \(count) readers on Open Library"))
    }

    /// Genre · pages · year, as quiet tags: one centred row, or two when they don't fit.
    private var facts: some View {
        let tags = book.genres.map(\.title) + [book.pages.map { String(localized: "\($0) pages") }, book.year.map(String.init)].compactMap { $0 }
        let split = (tags.count + 1) / 2
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s8) { ForEach(tags, id: \.self, content: tag) }
            VStack(spacing: Space.s8) {
                HStack(spacing: Space.s8) { ForEach(Array(tags.prefix(split)), id: \.self, content: tag) }
                HStack(spacing: Space.s8) { ForEach(Array(tags.dropFirst(split)), id: \.self, content: tag) }
            }
        }
        .padding(.top, Space.s4)
    }

    private func tag(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.medium)).foregroundStyle(theme.palette.ink)
            .lineLimit(1)
            .padding(.horizontal, Space.s12).padding(.vertical, Space.s6)
            .overlay(Capsule().strokeBorder(theme.palette.line, lineWidth: Size.stroke))
    }

    @ViewBuilder private var aboutSection: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            if let about {
                Text(about)
                    .font(.subheadline).foregroundStyle(theme.palette.ink)
                    .lineLimit(expanded ? nil : 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !expanded && about.count > 220 {
                    Button("More") { withAnimation(.easeOut(duration: Motion.base)) { expanded = true } }
                        .font(.subheadline.weight(.medium)).foregroundStyle(theme.palette.accentInk)
                        .frame(minHeight: Size.touchIos)
                }
            } else if aboutLoaded {
                Text("No description yet. Open Library is a shared catalogue, so details fill in over time.")
                    .font(.subheadline).foregroundStyle(theme.palette.ink2)
            } else {
                VStack(alignment: .leading, spacing: Space.s8) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(theme.palette.disabledBg).frame(maxWidth: i == 2 ? 180 : .infinity).frame(height: Space.s12)
                    }
                }
                .accessibilityLabel("Loading the description")
            }
        }
        .padding(.top, Space.s12)
    }

    /// Pinned 24 pt above the bottom line (tab bar).
    private var actions: some View {
        VStack(spacing: Space.s12) {
            if let mine = onShelf {
                Button(mine.status == .toRead ? "In Want to read" : String(localized: "On your shelf · \(mine.status.bookLabel)")) {
                    openShelfBook = mine
                }
                .buttonStyle(QsButtonStyle(priority: .outline))
                .accessibilityHint("Opens the book on your shelf")
                if mine.status == .toRead {
                    Button("I’m reading it") { ExploreAdder.startReading(mine, context: context, notifications: notifications) }
                        .buttonStyle(QsButtonStyle(priority: .outline))
                }
            } else {
                Button("Add to Want to read") { ExploreAdder.add(book, status: .toRead, context: context, notifications: notifications) }
                    .buttonStyle(QsButtonStyle(priority: .primary))
                Button("I’m reading it") { ExploreAdder.add(book, status: .reading, context: context, notifications: notifications) }
                    .buttonStyle(QsButtonStyle(priority: .outline))
            }
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s12)
        .padding(.bottom, QsLayout.actionsAboveBottomLine)
        .background(theme.palette.bgEnd)
        .gentleAnimation(onShelf?.statusRaw)
    }
}

/// Puts an Explore book on the shelf (saved straight away; the cover downloads in the background).
enum ExploreAdder {
    nonisolated static func key(title: String, author: String) -> String {
        // "Pride & Prejudice" and "Pride and Prejudice" are the same book.
        let t = title.lowercased().replacingOccurrences(of: "&", with: "and").filter { $0.isLetter || $0.isNumber }
        let a = (author.components(separatedBy: ",").first ?? author).lowercased().filter { $0.isLetter }
        return "\(t)|\(a)"
    }

    static func add(_ b: ExploreBook, status: ReadingStatus, context: ModelContext, notifications: NotificationCenterModel) {
        let book = Book(title: b.title, author: b.author, isbn: b.isbn, pageCount: b.pages, status: status, source: .manual)
        context.insert(book)
        try? context.save()
        let title: String, where_: String
        switch status {
        case .reading: (title, where_) = (String(localized: "Added to Reading now"), String(localized: "It’s on Home now."))
        case .read: (title, where_) = (String(localized: "Added to Finished"), String(localized: "Find it in Library › Finished."))
        default: (title, where_) = (String(localized: "Added to Want to read"), String(localized: "Find it in Library › Want to read."))
        }
        notifications.show(title, message: where_, actionTitle: String(localized: "Undo")) {
            context.delete(book)
            try? context.save()
        }
        Task {
            if let data = await BookSearch.coverData(isbn: b.isbn, fallbackURL: b.largeCoverURL) {
                book.coverData = data
                try? context.save()
            }
        }
    }

    static func startReading(_ book: Book, context: ModelContext, notifications: NotificationCenterModel) {
        book.status = .reading
        book.lastUpdated = .now
        try? context.save()
        notifications.show(String(localized: "Moved to Reading now"), message: String(localized: "It’s on Home now."),
                           actionTitle: String(localized: "Undo")) {
            book.status = .toRead
            try? context.save()
        }
    }
}

/// Long press on a book in Explore (Kaja, 30 Nov): put it on a shelf without opening it.
/// Books already on the reader's shelf say so instead.
struct ExploreAddMenu: ViewModifier {
    let book: ExploreBook
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @Query private var shelf: [Book]

    func body(content: Content) -> some View {
        let key = ExploreAdder.key(title: book.title, author: book.author)
        let mine = shelf.first { ExploreAdder.key(title: $0.title, author: $0.author) == key }
        content.contextMenu {
            if let mine {
                Text("On your shelf: \(mine.status.shelfName)")
            } else {
                Section("Add to shelf") {
                    Button { ExploreAdder.add(book, status: .toRead, context: context, notifications: notifications) } label: {
                        Label("Want to read", image: ReadingStatus.toRead.icon)
                    }
                    Button { ExploreAdder.add(book, status: .reading, context: context, notifications: notifications) } label: {
                        Label("I’m reading it", image: ReadingStatus.reading.icon)
                    }
                    Button { ExploreAdder.add(book, status: .read, context: context, notifications: notifications) } label: {
                        Label("I’ve read it", image: ReadingStatus.read.icon)
                    }
                }
            }
        }
    }
}

extension View {
    func exploreAddMenu(_ book: ExploreBook) -> some View { modifier(ExploreAddMenu(book: book)) }
}
