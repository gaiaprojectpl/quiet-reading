import SwiftUI
import SwiftData

/// A series, in order (Kaja, 30 Nov): tap "Book 2 of The Expanse" under a title, or Series on a book's page.
/// Every book is a row with its cover; tap it for the book page (yours if it's on your shelf).
/// Order and titles come from Wikidata, covers and details from Open Library.
struct SeriesView: View {
    let series: WorkIndex.Series
    /// Who wrote it (to find the right books in the catalogue).
    let author: String
    var backTitle: String = String(localized: "Back")
    @Environment(\.theme) private var theme
    @Query private var shelf: [Book]
    @State private var members: [WorkIndex.Member] = []
    @State private var found: [Double: ExploreBook] = [:]
    @State private var loaded = false
    @State private var openBook: ExploreBook?
    @State private var openShelfBook: Book?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s4) {
                    Text(series.name)
                        .font(theme.headline(28, relativeTo: .title)).foregroundStyle(theme.palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(loaded && !members.isEmpty ? (members.count == 1 ? String(localized: "1 book · \(author)") : String(localized: "\(members.count) books · \(author)")) : author)
                        .font(.subheadline).foregroundStyle(theme.palette.ink2)
                }
                if !loaded {
                    VStack(spacing: Space.s12) { ForEach(0..<4, id: \.self) { _ in RowSkeleton() } }
                        .accessibilityElement().accessibilityLabel("Loading the series")
                } else if members.isEmpty {
                    EmptyStateView(icon: "qs.library", title: "No book list yet",
                                   message: "Wikidata doesn’t list the books in this series yet. It’s a shared catalogue, so it may fill in over time.")
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(members, id: \.self) { m in
                            Button { Task { await open(m) } } label: { row(m) }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s40)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack { QsBackButton(title: LocalizedStringKey(backTitle)); Spacer() }
                .padding(.horizontal, Space.s12)
                .background(theme.palette.bg)
        }
        .background(theme.palette.bg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task { await load() }
        .navigationDestination(item: $openBook) { ExploreBookView(book: $0, backTitle: series.name) }
        .navigationDestination(item: $openShelfBook) { BookDetailView(book: $0) }
        .gentleAnimation(loaded)
    }

    private func label(_ n: Double) -> String {
        String(localized: "Book \(n.formatted(.number.precision(.fractionLength(0...1))))")
    }

    @ViewBuilder private func row(_ m: WorkIndex.Member) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(label(m.number)).font(.caption.weight(.medium)).foregroundStyle(theme.palette.ink2)
                .padding(.top, Space.s12)
            if let b = found[m.number] {
                ResultRow(book: b, shelfLabel: mine(m.title).map(shelfLabel))
            } else {
                HStack {
                    Text(m.title).font(theme.headline(17, relativeTo: .body)).foregroundStyle(theme.palette.ink)
                    Spacer()
                    Image("qs.chevron").resizable().frame(width: Size.iconS, height: Size.iconS)
                        .foregroundStyle(theme.palette.ink2).accessibilityHidden(true)
                }
                .frame(minHeight: Size.touchIos)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the book")
    }

    private func mine(_ title: String) -> Book? {
        let key = ExploreAdder.key(title: title, author: author)
        return shelf.first { ExploreAdder.key(title: $0.title, author: $0.author) == key }
    }

    private func shelfLabel(_ b: Book) -> String {
        b.status == .read ? String(localized: "Read") : b.status.bookLabel
    }

    private func open(_ m: WorkIndex.Member) async {
        if let b = mine(m.title) { openShelfBook = b; return }
        if let b = found[m.number] { openBook = b; return }
        if let b = await ExploreCatalog.find(title: m.title, author: author) { found[m.number] = b; openBook = b }
    }

    private func load() async {
        guard !loaded else { return }
        if let cached = SeriesCache.members(series.id), !cached.isEmpty { members = cached }
        else { members = await WorkIndex.members(of: series.id) }
        loaded = true
        // Covers and details, a few at a time (Open Library is slow when busy).
        let list = members, who = author
        await withTaskGroup(of: (Double, ExploreBook?).self) { group in
            for (i, m) in list.enumerated() {
                group.addTask {
                    try? await Task.sleep(for: .milliseconds(200 * i))
                    return (m.number, await ExploreCatalog.find(title: m.title, author: who))
                }
            }
            for await (n, b) in group { if let b { found[n] = b } }
        }
    }
}
