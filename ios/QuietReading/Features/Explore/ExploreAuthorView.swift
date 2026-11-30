import SwiftUI
import SwiftData

/// Flow 12 · Author: tap an author (Authors to discover, or on a book's page) to see who they are and their books.
/// Photo, years and a short bio from Open Library; their books sorted by how many readers want to read them.
struct ExploreAuthorView: View {
    let author: ExploreAuthor
    @Environment(\.theme) private var theme
    @Query private var shelf: [Book]
    @State private var info: ExploreAuthorInfo?
    @State private var books: [ExploreBook] = []
    @State private var state: LoadState = .loading
    @State private var expanded = false
    @State private var openBook: ExploreBook?

    enum LoadState { case loading, slow, loaded, offline, failed }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                bio
                Text("Books by \(author.name)")
                    .font(theme.headline(20, relativeTo: .title3)).foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, Space.s8)
                list
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s40)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack { QsBackButton(); Spacer() }
                .padding(.horizontal, Space.s12)
                .background(theme.palette.bg)
        }
        .background(theme.palette.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .navigationDestination(item: $openBook) { ExploreBookView(book: $0, backTitle: author.name) }
        .gentleAnimation(state == .loaded)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: Space.s16) {
            RemoteImage(url: info?.photoURL) { initialsCircle }
                .frame(width: Space.s80, height: Space.s80)
                .clipShape(Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(author.name)
                    .font(theme.headline(28, relativeTo: .title)).foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if let years = info?.years {
                    Text(years).font(.subheadline).foregroundStyle(theme.palette.ink2)
                }
                if state == .loaded, !books.isEmpty {
                    Text(books.count == 1 ? String(localized: "1 book in the catalogue") : String(localized: "\(books.count) books in the catalogue"))
                        .font(.footnote).foregroundStyle(theme.palette.ink2)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var initialsCircle: some View {
        let words = author.name.split(separator: " ").filter { $0.first?.isLetter == true }
        let initials = [words.first?.first, words.count > 1 ? words.last?.first : nil].compactMap { $0 }.map(String.init).joined()
        return Text(initials)
            .font(theme.headline(26, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(theme.palette.soft)
    }

    @ViewBuilder private var bio: some View {
        if let text = info?.bio {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(text)
                    .font(.subheadline).foregroundStyle(theme.palette.ink)
                    .lineLimit(expanded ? nil : 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !expanded && text.count > 220 {
                    Button("More") { withAnimation(.easeOut(duration: Motion.base)) { expanded = true } }
                        .font(.subheadline.weight(.medium)).foregroundStyle(theme.palette.accentInk)
                        .frame(minHeight: Size.touchIos)
                }
            }
        }
    }

    // MARK: Books

    @ViewBuilder private var list: some View {
        switch state {
        case .loading, .slow:
            VStack(alignment: .leading, spacing: Space.s12) {
                if state == .slow {
                    InfoBanner(message: "This is taking longer than usual. Open Library can be slow at busy times.")
                }
                ForEach(0..<5, id: \.self) { _ in RowSkeleton() }
            }
            .accessibilityLabel("Loading their books")
        case .offline:
            EmptyStateView(icon: "qs.cloudoff", title: "Explore needs a connection",
                           message: "Your own books are all here. Try again when you’re back online.")
            retryButton
        case .failed:
            EmptyStateView(icon: "qs.alert", title: "The catalogue isn’t answering",
                           message: "Open Library is busy right now. Nothing is lost. Try again in a moment.")
            retryButton
        case .loaded where books.isEmpty:
            EmptyStateView(icon: "qs.book", title: "No books found yet",
                           message: "Open Library is a shared catalogue, so their books may fill in over time.")
        case .loaded:
            LazyVStack(spacing: 0) {
                ForEach(books) { b in
                    Button { openBook = b } label: { ResultRow(book: b, shelfLabel: shelfLabel(b)) }
                        .buttonStyle(.plain)
                        .exploreAddMenu(b)
                }
            }
        }
    }

    private var retryButton: some View {
        Button("Try again") { Task { await load() } }
            .buttonStyle(QsButtonStyle(priority: .outline, size: .small))
            .fixedSize()
            .frame(maxWidth: .infinity)
    }

    private func load() async {
        state = .loading
        async let details = ExploreCatalog.authorInfo(author)
        let slow = Task { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled, state == .loading { state = .slow } }
        defer { slow.cancel() }
        do {
            let page = try await ExploreCatalog.books(by: author)
            books = Self.dedupe(page.books)
            state = .loaded
        } catch ExploreError.offline {
            state = .offline
        } catch {
            state = .failed
        }
        info = await details
    }

    /// One row per book: Open Library sometimes lists the same title twice (editions recorded as works).
    private static func dedupe(_ books: [ExploreBook]) -> [ExploreBook] {
        var seen = Set<String>()
        return books.filter { seen.insert(ExploreAdder.key(title: $0.title, author: $0.author)).inserted }
    }

    private func shelfLabel(_ b: ExploreBook) -> String? {
        let key = ExploreAdder.key(title: b.title, author: b.author)
        guard let mine = shelf.first(where: { ExploreAdder.key(title: $0.title, author: $0.author) == key }) else { return nil }
        return mine.status == .read ? String(localized: "Read") : mine.status.bookLabel
    }
}
