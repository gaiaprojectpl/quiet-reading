import SwiftUI
import SwiftData

/// Flow 8 / 8b · Stats. Gentle and free: goal ring, weekly rhythm, pages, reading days,
/// books per month, the shelf of spines and stamps. Patterns (moods, pace…) are Plus.
/// Goals are optional and never shame; rest days are part of reading.
struct StatsView: View {
    var onAddBook: () -> Void = {}

    @Environment(\.theme) private var theme
    @Environment(NotificationCenterModel.self) private var notifications
    @Environment(PlusAccess.self) private var plus
    @Environment(WidgetRouter.self) private var router
    @Query private var books: [Book]
    @AppStorage(ProfileKeys.goal) private var goal = 0
    @AppStorage("weeklyDaysGoal") private var weeklyDays = 4
    @AppStorage("stampsSeen") private var stampsSeen = ""
    @AppStorage(SeasonalChallenge.joinedKey) private var joined = false

    @State private var period: Period = .year
    @State private var year = Calendar.current.component(.year, from: .now)
    @State private var month = Calendar.current.dateInterval(of: .month, for: .now)!.start
    @State private var path: [Page] = []
    @State private var editingGoal = false
    @State private var showJoin = false
    @State private var updating: Book?
    @State private var finishAfterSheet: Book?
    @State private var finishing: Book?
    @State private var shareImage: SharedImage?
    @AppStorage(ProfileKeys.name) private var name = ""
    @Environment(\.displayScale) private var displayScale

    enum Period: Hashable { case week, month, year }
    /// Stats tabs (Kaja, 30 Nov): what the year adds up to, the reading rhythm, what you've collected, and your patterns.
    enum Tab: Hashable { case overview, rhythm, collection, patterns }
    @State private var tab: Tab = .overview
    enum Page: Hashable { case stamps, year(Int), patterns, book(Book) }

    private var stats: ReadingStats { ReadingStats(books: books) }
    private var stamps: [Stamp] {
        let challenge = SeasonalChallenge(stats: stats)
        return Stamp.all(stats, autumnDone: joined && (challenge?.done ?? false))
    }
    private var currentBook: Book? { books.filter { $0.status == .reading }.max { $0.lastUpdated < $1.lastUpdated } }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    ScreenHeader(title: "Stats") {
                        if stats.hasAnyData { ShareImageButton(image: shareImage, caption: shareTitle) }
                        QsProfileButton()
                    }
                    if stats.hasAnyData { content } else { empty }
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s16)
                .padding(.bottom, Space.s40)
                .gentleAnimation(tab)
                .onChange(of: tab) { _, t in period = t == .rhythm ? .week : .year }
            }
            .background(theme.backdrop.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .stamps: StampsView(stats: stats)
                case .year(let y): YearInBooksView(stats: stats, year: y, onOpen: { path.append(.book($0)) })
                case .patterns: PatternsView(stats: stats)
                case .book(let b): BookDetailView(book: b)
                }
            }
            .sheet(isPresented: $editingGoal) { GoalSheet(goal: $goal, finishedThisYear: stats.finished(in: stats.currentYear).count) }
            .sheet(isPresented: $showJoin) {
                if let c = SeasonalChallenge(stats: stats) { JoinChallengeSheet(challenge: c, joined: $joined) }
            }
            .sheet(item: $updating, onDismiss: {
                if let book = finishAfterSheet { finishAfterSheet = nil; finishing = book }
            }) { book in
                UpdatePageSheet(book: book, onFinish: { finishAfterSheet = book })
            }
            .fullScreenCover(item: $finishing) { FinishFlow(book: $0).duoCover() }
            .task(id: stamps.filter(\.earned).map(\.id)) { announceNewStamps() }
            // Monthly recap notification → Year in books.
            .onChange(of: router.openYear, initial: true) { _, on in
                guard on else { return }
                router.openYear = false
                path = [.year(Calendar.current.component(.year, from: .now))]
            }
            // The share icon shares what's on screen (week, month or year) as a ready-made image.
            .task(id: "\(period)-\(year)-\(month)-\(books.count)-\(theme.rawValue)") { renderShare() }
            #if DEBUG
            // Test builds only: `-qsStats stamps | year | patterns | month | week`.
            .task {
                if UserDefaults.standard.bool(forKey: "qsSeedStats") { StatsSeed.run(books: books) }
                switch UserDefaults.standard.string(forKey: "qsStats") {
                case "weekview": period = .week; tab = .rhythm
                case "rhythm": tab = .rhythm
                case "collection": tab = .collection
                case "patternstab": tab = .patterns
                case "stamps": path = [.stamps]
                case "year": path = [.year(year)]
                case "patterns": path = [.patterns]
                case "month": period = .month
                case "week": period = .week
                default: break
                }
            }
            #endif
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        QsSegmented(options: [(Tab.overview, String(localized: "Overview")),
                              (.rhythm, String(localized: "Rhythm")),
                              (.collection, String(localized: "Collection")),
                              (.patterns, String(localized: "Patterns"))], selection: $tab)
        let s = stats
        switch tab {
        case .overview:
            // What the year adds up to.
            GoalCard(goal: s.goal(goal, year: year), year: year, selectedYear: $year, years: s.years) { editingGoal = true }
            monthTiles(s)
            BooksPerMonthCard(counts: s.booksPerMonth(year: year), year: year, selectedYear: $year, years: s.years)
            ShelfCard(books: s.finished(in: year), year: year) { path.append(.book($0)) }
            QsListCard {
                QsListRow(icon: "qs.calendar", title: "Your \(String(year)) in books",
                          subtitle: "Covers, numbers and a card to share") { path.append(.year(year)) }
            }
        case .rhythm:
            // When and how often you read: a gentle beat, never a streak.
            RhythmCard(week: s.thisWeek, goalDays: $weeklyDays)
            PagesWeekCard(week: s.thisWeek)
            ReadingDaysCard(stats: s, month: $month)
        case .collection:
            // Collect, don't compete.
            stampsCard
            if let c = SeasonalChallenge(stats: s) { ChallengeCard(challenge: c, joined: joined) { showJoin = true } }
            BookNookCard(finished: s.finished.count)
        case .patterns:
            PatternsView(stats: s, embedded: true)
        }
    }

    private func monthTiles(_ s: ReadingStats) -> some View {
        let finished = s.booksFinished(inMonthOf: month).count
        let pages = s.days(inMonthOf: month).map(\.pages).reduce(0, +)
        return HStack(spacing: Space.s12) {
            tile(value: "\(finished)", label: String(localized: "books finished"))
            tile(value: pages.formatted(), label: String(localized: "pages read"))
        }
    }

    private func tile(value: String, label: String) -> some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(value).font(theme.headline(28, relativeTo: .title)).foregroundStyle(theme.palette.ink)
                .contentTransition(.numericText())
            Text(label).font(.footnote).foregroundStyle(theme.palette.ink2)
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous).strokeBorder(theme.palette.line))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func gamification(_ s: ReadingStats) -> some View {
        stampsCard
        BookNookCard(finished: s.finished.count)
        if let c = SeasonalChallenge(stats: s) { ChallengeCard(challenge: c, joined: joined) { showJoin = true } }
    }

    /// Reading stamps: the latest collected ones, plus the next one to collect with a gentle progress bar.
    private var stampsCard: some View {
        let all = stamps
        let firstRow = Array((all.filter(\.earned) + all.filter { !$0.earned }).prefix(4))
        let next = Stamp.next(all)
        return Button { path.append(.stamps) } label: {
            StatsCard(title: "Reading stamps") {
                Text("\(all.filter(\.earned).count) of \(all.count)").font(.caption).foregroundStyle(theme.palette.ink2)
            } content: {
                HStack(spacing: Space.s8) { ForEach(firstRow) { StampBadge(stamp: $0) } }
                if let next, let p = next.progress {
                    HStack(spacing: Space.s12) {
                        Image(next.icon).resizable().frame(width: Size.iconS, height: Size.iconS)
                            .foregroundStyle(theme.palette.accentInk)
                            .frame(width: Space.s32, height: Space.s32)
                            .background(theme.palette.soft2, in: Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Space.s4) {
                            HStack {
                                Text("Next: \(next.name)").font(.footnote.weight(.semibold)).foregroundStyle(theme.palette.ink)
                                Spacer()
                                Text("\(p.current.formatted()) of \(p.target.formatted())").font(.footnote).foregroundStyle(theme.palette.ink2)
                                    .contentTransition(.numericText())
                            }
                            QsProgressBar(value: Double(p.current) / Double(p.target), size: .s)
                            Text(next.how).font(.caption).foregroundStyle(theme.palette.ink2)
                        }
                    }
                    .padding(Space.s12)
                    .background(theme.palette.bg, in: RoundedRectangle(cornerRadius: theme.radii.inner, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QsPressStyle())
        .accessibilityHint("See all stamps")
    }

    // MARK: Share

    private var who: String { name.isEmpty ? String(localized: "I") : name }

    private var shareTitle: String {
        let s = stats
        switch period {
        case .week:
            let pages = s.thisWeek.map(\.pages).reduce(0, +)
            return String(localized: "\(who) read \(pages) pages this week")
        case .month:
            let n = s.booksFinished(inMonthOf: month).count
            return String(localized: "\(who) finished \(n) books in \(month.formatted(.dateTime.month(.wide)))")
        case .year:
            return String(localized: "\(who) read \(s.finished(in: year).count) books in \(String(year))")
        }
    }

    private func renderShare() {
        let s = stats
        let books: [Book]
        let detail: String
        switch period {
        case .week:
            books = currentBook.map { [$0] } ?? []
            detail = String(localized: "Read on \(s.thisWeek.filter(\.didRead).count) of 7 days")
        case .month:
            let finished = s.booksFinished(inMonthOf: month)
            books = finished.isEmpty ? (currentBook.map { [$0] } ?? []) : Array(finished.suffix(3))
            detail = String(localized: "\(s.days(inMonthOf: month).map(\.pages).reduce(0, +).formatted()) pages · \(s.days(inMonthOf: month).filter(\.didRead).count) reading days")
        case .year:
            books = Array(s.finished(in: year).suffix(3))
            detail = String(localized: "\(s.pages(in: year).formatted()) pages · \(s.newAuthors(in: year)) new authors")
        }
        shareImage = StatsShareCard.file(books: books, title: shareTitle, detail: detail, theme: theme, scale: displayScale)
    }

    // MARK: Empty (Flow 8 › No data yet)

    private var empty: some View {
        VStack(spacing: Space.s16) {
            EmptyStateView(icon: "qs.stats", title: "Your stats will grow with you",
                           message: "Update a page or finish a book and this space fills in. Nothing to catch up on.")
            // iPhone tab screens keep empty-state buttons inline (Kaja's exception).
            if let currentBook {
                Button("Update my book") { updating = currentBook }
                    .buttonStyle(QsButtonStyle(priority: .primary, size: .small)).fixedSize()
            } else {
                Button("Add a book", action: onAddBook)
                    .buttonStyle(QsButtonStyle(priority: .primary, size: .small)).fixedSize()
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.s48)
    }

    // MARK: Stamp earned (quiet notification)

    private func announceNewStamps() {
        let earned = stamps.filter(\.earned)
        let seen = Set(stampsSeen.split(separator: ",").map(String.init))
        let isFirstVisit = stampsSeen.isEmpty
        stampsSeen = earned.isEmpty ? "-" : earned.map(\.id).joined(separator: ",")
        // First visit: remember what's already collected without a flurry of notifications.
        guard !isFirstVisit, let new = earned.first(where: { !seen.contains($0.id) }) else { return }
        notifications.show(String(localized: "New stamp: \(new.name)"), message: String(localized: "It’s in your stamps, kept for good."),
                           actionTitle: String(localized: "See")) { path = [.stamps] }
    }
}

#if DEBUG
/// Test builds only (`-qsSeedStats YES`): spreads reading activity over the real test books
/// so every chart has something to show. Never runs in release builds.
@MainActor
enum StatsSeed {
    static func run(books: [Book]) {
        let cal = Calendar.current
        let now = Date.now
        guard !books.contains(where: { $0.sessions.contains { cal.isDate($0.date, equalTo: now, toGranularity: .year) } }) else { return }
        let moods = ["Cozy", "Hopeful", "Slow", "Funny", "Dark"]
        let finished = books.filter { $0.status == .read }
        for (i, book) in finished.enumerated() {
            let yearBack = i % 3 == 2 ? 1 : 0
            let month = (i * 5) % (yearBack == 0 ? cal.component(.month, from: now) : 12) + 1
            book.dateFinished = cal.date(from: DateComponents(year: cal.component(.year, from: now) - yearBack, month: month, day: 3 + (i * 7) % 24, hour: 21))
            if book.moods.isEmpty { book.moods = [moods[i % moods.count], moods[(i * 3 + 1) % moods.count]] }
            if book.stars == nil { book.stars = [4, 4.5, 3.5, 5, 4, 3][i % 6] }
        }
        guard let reading = books.first(where: { $0.status == .reading }) ?? books.first else { return }
        var page = 1
        for back in stride(from: 80, through: 0, by: -1) where (back * 7) % 10 < 6 {
            guard let day = cal.date(byAdding: .day, value: -back, to: cal.startOfDay(for: now)) else { continue }
            let hour = [21, 22, 8, 13, 20, 23][back % 6]
            let pages = 8 + (back * 13) % 40
            let s = ReadingSession(date: cal.date(byAdding: .hour, value: hour, to: day)!, fromPage: page, toPage: page + pages)
            s.book = reading
            page += pages
        }
    }
}
#endif

/// Figma › Gamification/Book nook (Plus): a decoration for your book nook widget every 5 books.
/// Purely cosmetic, nothing to lose. Collected ones are filled; the next ones are dashed outlines.
struct BookNookCard: View {
    let finished: Int
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            HStack(spacing: Space.s8) {
                Text("Book nook decorations").font(.subheadline.weight(.semibold)).foregroundStyle(theme.palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Space.s4) {
                    Image("qs.crown").resizable().frame(width: Space.s12, height: Space.s12).accessibilityHidden(true)
                    Text("Plus").font(.caption2.weight(.semibold))
                }
                .foregroundStyle(theme.palette.ink)
                .padding(.horizontal, Space.s8).padding(.vertical, Space.s4)
                .background(theme.palette.soft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            HStack(alignment: .top, spacing: Space.s12) {
                ForEach(BookNook.decorations) { d in
                    let has = finished >= d.at
                    VStack(spacing: Space.s8) {
                        Image(d.icon).resizable().frame(width: 26, height: 26)
                            .foregroundStyle(has ? theme.palette.ink : theme.palette.ink2)
                            .frame(width: 60, height: 60)
                            .background(has ? theme.palette.soft : .clear, in: Circle())
                            .overlay(Circle().strokeBorder(has ? theme.palette.accent : theme.palette.line,
                                                           style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
                        Text(d.name).font(.caption2.weight(.medium))
                            .foregroundStyle(has ? theme.palette.ink : theme.palette.ink2)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(d.name))
                    .accessibilityValue(has ? Text("Collected") : Text("At \(d.at) books"))
                }
            }
            Text("Unlock a decoration for your book nook widget every 5 books. Purely cosmetic, nothing to lose.")
                .font(.footnote).foregroundStyle(theme.palette.ink2)
        }
        .padding(Space.s16)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous).strokeBorder(theme.palette.line, lineWidth: Size.stroke))
    }
}
