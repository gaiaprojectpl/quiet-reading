import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Flow 1 · First launch & import: Landing → Make it yours → Bring your books → Importing → Add your widget → Home.
enum OnboardingStep: Hashable {
    case makeItYours, sources, importing, widget, notReady
}

struct OnboardingFlow: View {
    let onFinish: () -> Void
    @State private var path: [OnboardingStep] = []
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationStack(path: $path) {
            LandingView(
                onGetStarted: { path.append(.makeItYours) },
                onHaveAccount: { path.append(.notReady) }
            )
            .navigationDestination(for: OnboardingStep.self) { step in
                switch step {
                case .makeItYours:
                    MakeItYoursView(onContinue: { path.append(.sources) })
                case .sources:
                    ChooseSourceView(
                        onImportStarted: { path.append(.importing) },
                        onStartFresh: { path.append(.widget) },
                        onNotReady: { path.append(.notReady) }
                    )
                case .importing:
                    ImportProgressView(onContinue: {
                        if path.last == .importing { path.append(.widget) }
                    })
                case .widget:
                    WidgetGuideView(onDone: onFinish)
                case .notReady:
                    NotReadyView(onBack: { path.removeLast() })
                }
            }
        }
        .tint(theme.palette.accentInk)
        #if DEBUG
        .task { debugJump() }
        #endif
    }

    #if DEBUG
    @Environment(\.modelContext) private var context
    @Environment(ImportSession.self) private var session

    /// Test builds only: open a step directly, e.g. launch with `-qsStep sources`,
    /// or `-qsImport /path/to/export.csv` to run an import without the file picker.
    private func debugJump() {
        let defaults = UserDefaults.standard
        if let file = defaults.string(forKey: "qsImport") {
            session.start(fileURL: URL(fileURLWithPath: file), context: context)
            path = [.sources, .importing]
        } else if let step = defaults.string(forKey: "qsStep") {
            switch step {
            case "sources": path = [.sources]
            case "makeItYours": path = [.makeItYours]
            case "widget": path = [.sources, .widget]
            case "notReady": path = [.notReady]
            default: break
            }
        }
    }
    #endif
}

/// Shared shell for onboarding screens: bg, 20 pt sides, content scrolls with large text.
/// Buttons sit in `actions`, pinned to the bottom so they're within thumb reach.
struct OnboardingPage<Content: View, Actions: View>: View {
    var spacing: CGFloat = Space.s20
    var showsBack = true
    var hasActions = true
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions
    @Environment(\.theme) private var theme
    @Environment(\.duoLayout) private var duo

    var body: some View {
        if duo.mode == .book {
            // Duo open: a calm illustration on the left page, the screen itself on the right page.
            HStack(spacing: duo.fold.width) {
                DuoIllustrationPage()
                    .frame(width: duo.fold.minX)
                page
            }
            .background(theme.backdrop.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        } else {
            page
        }
    }

    /// Button placement rules (Figma, 27 Nov): bottom of the action group 16 pt above the safe area
    /// (50 pt from the edge on iPhone). The Duo has no home indicator area, so keep 48 pt there.
    private var actionsBottom: CGFloat { QsLayout.actionsAboveBottomLine }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) { content }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s16)
                .padding(.bottom, Space.s24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(theme.backdrop.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasActions {
                VStack(spacing: Space.s12) { actions }
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s12)
                    .padding(.bottom, actionsBottom)
                    .background(theme.palette.bgEnd)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if showsBack {
                HStack { QsBackButton(); Spacer() }
                    .padding(.horizontal, Space.s12)
                    .background(theme.palette.bg)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

extension OnboardingPage where Actions == EmptyView {
    init(spacing: CGFloat = Space.s20, showsBack: Bool = true, @ViewBuilder content: () -> Content) {
        self.init(spacing: spacing, showsBack: showsBack, hasActions: false, content: content, actions: { EmptyView() })
    }
}

/// Left page on the open Duo: the cover fan on a soft card (Figma Flow 6b › Onboarding).
struct DuoIllustrationPage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        // The fan is drawn for a 353 pt wide phone; scale it to fit the page so covers stay inside the card.
        GeometryReader { geo in
            CoverFan()
                .scaleEffect(min(1, (geo.size.width - Space.s40) / 380))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
            .background(theme.palette.soft, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
            .padding(Space.s20)
            .accessibilityHidden(true)
    }
}

/// Screen title in the heading font (30 pt in Figma).
struct OnboardingTitle: View {
    let text: LocalizedStringKey
    @Environment(\.theme) private var theme

    var body: some View {
        Text(text)
            .font(theme.headline(30, relativeTo: .title))
            .foregroundStyle(theme.palette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Step 1 · Intro (onboarding v2, Figma › Flow 0 › iOS · ONBOARDING v2, 387:14373)

/// Five short pages before the reader starts: the widget, the bookshelf scan, rating,
/// stats & stamps, and Astrid. Skip jumps to the last page; the last page starts the app.
struct LandingView: View {
    let onGetStarted: () -> Void
    let onHaveAccount: () -> Void
    @State private var index = 0
    @Environment(\.theme) private var theme
    @Environment(\.duoLayout) private var duo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Page: Identifiable {
        let id: Int
        let image: String
        let title: LocalizedStringKey
        let body: LocalizedStringKey
        /// What the illustration shows, for VoiceOver.
        let picture: LocalizedStringKey
    }

    static let pages: [Page] = [
        Page(id: 0, image: "onboarding.widget", title: "Your bookshelf, right on your home screen",
             body: "A widget shows the book you’re reading. Update your page with one tap.",
             picture: "A reading widget with A Court of Thorns and Roses, and The Way of Kings, Dungeon Crawler Carl and The Women up next."),
        Page(id: 1, image: "onboarding.shelf", title: "Photograph your shelf, add it all at once",
             body: "Point the camera at the spines, check the list, and add every book to your library in one go.",
             picture: "A photo of a bookshelf and a card saying 12 new books found, with an Add all to library button."),
        Page(id: 2, image: "onboarding.astrid", title: "Let Astrid help with your next pick",
             body: "Tell her what you’re in the mood for. She picks real books and tells you why. Her button is on every screen, and you can drag it out of the way. Astrid is an AI.",
             picture: "A chat where a reader asks for something like A Court of Thorns and Roses, and Astrid suggests Throne of Glass."),
        Page(id: 3, image: "onboarding.rate", title: "Track your books and rate them",
             body: "Reading, finished or saved for later. Half stars, moods and a note when you finish.",
             picture: "Books marked Reading, Finished and Want to read, and a rating card with four and a half stars."),
        Page(id: 4, image: "onboarding.stats", title: "Stats and stamps make it more fun",
             body: "See your reading year, keep a weekly rhythm and collect stamps. No streaks, rest days are fine.",
             picture: "A yearly goal ring at 18 of 30 books, reading stamps and a new stamp: Night owl."),
    ]

    private var isLast: Bool { index == Self.pages.count - 1 }

    private func go(to i: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: Motion.base)) { index = i }
    }

    var body: some View {
        Group {
            if duo.mode == .book { bookLayout } else { singleLayout }
        }
        .background(theme.backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: index)
        #if DEBUG
        // Test builds: open a page directly, e.g. `-qsIntroPage 4`.
        .task { if let p = UserDefaults.standard.string(forKey: "qsIntroPage").flatMap(Int.init) { index = p } }
        #endif
    }

    // MARK: iPhone

    private var singleLayout: some View {
        VStack(spacing: 0) {
            topBar.padding(.horizontal, Space.s20).padding(.top, Space.s8)
            TabView(selection: $index) {
                ForEach(Self.pages) { page in
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.s16) {
                            illustration(page)
                            words(page)
                        }
                        .padding(.horizontal, Space.s20)
                        .padding(.top, Space.s16)
                        .padding(.bottom, Space.s24)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .tag(page.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Space.s16) {
                PageDots(count: Self.pages.count, index: index)
                VStack(spacing: Space.s12) { actions }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s12)
            .padding(.bottom, QsLayout.actionsAboveBottomLine)
            .background(theme.palette.bgEnd)
        }
    }

    // MARK: iPhone Duo, open: the picture on the left page, the words and buttons on the right

    private var bookLayout: some View {
        let page = Self.pages[index]
        return HStack(spacing: duo.fold.width) {
            illustration(page)
                .padding(Space.s20)
                .frame(width: duo.fold.minX)
                .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: Space.s16) {
                topBar
                Spacer(minLength: Space.s16)
                words(page)
                PageDots(count: Self.pages.count, index: index).frame(maxWidth: .infinity)
                Spacer(minLength: Space.s16)
                VStack(spacing: Space.s12) { actions }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s20)
            .padding(.bottom, duo.actionsBottom)
        }
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            if v.translation.width < -40, !isLast { go(to: index + 1) }
            if v.translation.width > 40, index > 0 { go(to: index - 1) }
        })
    }

    // MARK: Pieces

    private var topBar: some View {
        HStack {
            QsLogo()
            Spacer()
            if !isLast {
                Button("Skip") { go(to: Self.pages.count - 1) }
                    .font(.body.weight(.medium))
                    .foregroundStyle(theme.palette.accentInk)
                    .frame(minWidth: Size.touchIos, minHeight: Size.touchIos)
            }
        }
        .frame(minHeight: Size.touchIos)
    }

    private func illustration(_ page: Page) -> some View {
        Image(page.image)
            .resizable()
            .aspectRatio(351.0 / 340.0, contentMode: .fit)
            // Transparent illustration with its own soft glow, so it blends into the page background.
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text(page.picture))
    }

    private func words(_ page: Page) -> some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text(page.title)
                .font(theme.headline(30, relativeTo: .title))
                .foregroundStyle(theme.palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(page.body)
                .font(.body)
                .foregroundStyle(theme.palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        if isLast {
            Button("Get started", action: onGetStarted)
                .buttonStyle(QsButtonStyle(priority: .primary))
            Button("I already have an account", action: onHaveAccount)
                .buttonStyle(QsButtonStyle(priority: .secondary))
        } else {
            Button("Next") { go(to: index + 1) }
                .buttonStyle(QsButtonStyle(priority: .primary))
        }
    }
}

/// Page dots (Figma › Onboarding v2): the current page is a short accent bar, the others lineStrong dots.
struct PageDots: View {
    let count: Int
    let index: Int
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: Space.s8) {
            ForEach(0..<count, id: \.self) { i in
                Capsule()
                    .fill(i == index ? theme.palette.accent : theme.palette.lineStrong)
                    .frame(width: i == index ? Space.s20 + Space.s2 : Space.s8, height: Space.s8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Page \(index + 1) of \(count)"))
    }
}

/// The four sample covers fanned over a soft circle (Figma: Landing › Covers, 353 × 300).
/// Offsets and angles are illustration geometry taken from the design.
struct CoverFan: View {
    @Environment(\.theme) private var theme
    private let covers: [(name: String, x: CGFloat, y: CGFloat, angle: Double)] = [
        ("cover.quiet-orchard", -115, 12, 8),
        ("cover.salt-pages", -18, -36, -5),
        ("cover.north-library", 52, -4, 3),
        ("cover.winter-tea", 126, -46, -9),
    ]

    var body: some View {
        ZStack {
            Circle()
                .fill(theme.palette.soft)
                .frame(width: 250, height: 250)
            ForEach(covers, id: \.name) { cover in
                BookCover(source: .asset(cover.name), width: 96)
                    .rotationEffect(.degrees(cover.angle))
                    .offset(x: cover.x, y: cover.y)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 300)
        .accessibilityHidden(true)
    }
}

// MARK: - Step 2 · Bring your books

struct ChooseSourceView: View {
    let onImportStarted: () -> Void
    let onStartFresh: () -> Void
    let onNotReady: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(ImportSession.self) private var session
    @State private var showImporter = false
    @State private var showLink = false
    @State private var showKindle = false

    var body: some View {
        OnboardingPage {
            OnboardingTitle(text: "Bring your books")
            Text("Choose where your reading lives today. You can add more later.")
                .font(.subheadline)
                .foregroundStyle(theme.palette.ink2)

            // Figma › Flow 1 › Bring your books (33:29, 7 Dec): CSV, Goodreads link, Kindle, Start fresh.
            QsListCard {
                QsListRow(icon: "qs.file", title: "Import CSV file",
                          subtitle: "From Goodreads or StoryGraph") { showImporter = true }
                if GoodreadsLink.isOffered {
                    QsListRow(icon: "qs.link", title: "Goodreads profile link",
                              subtitle: "Reads your public shelves") { showLink = true }
                }
                QsListRow(icon: "qs.book", title: "Kindle · one-time sync",
                          subtitle: "Sign in to Amazon to fetch your books and highlights") { showKindle = true }
                QsListRow(icon: "qs.plus", title: "Start fresh",
                          subtitle: "Add books by photo or search", action: onStartFresh)
            }

            InfoBanner(message: "We never ask for your Goodreads password. Amazon sign-in happens on Amazon’s own page.")
        }
        .sheet(isPresented: $showLink) { GoodreadsLinkSheet(onStarted: onImportStarted) }
        .sheet(isPresented: $showKindle) { KindleNotebookSheet(onStarted: onImportStarted) }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            guard case .success(let url) = result else { return }
            session.start(fileURL: url, context: context)
            onImportStarted()
        }
    }

}

// MARK: - Step 3 · Importing your books

struct ImportProgressView: View {
    let onContinue: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(ImportSession.self) private var session
    @State private var showImporter = false
    @State private var showError = false

    private var fraction: Double {
        session.total == 0 ? 0 : Double(session.done) / Double(session.total)
    }

    var body: some View {
        OnboardingPage {
            OnboardingTitle(text: "Importing your books")
            Text("\(session.done) of \(session.total)")
                .font(theme.headline(40, relativeTo: .largeTitle))
                .foregroundStyle(theme.palette.accentInk)
                .monospacedDigit()
                .contentTransition(.numericText())
                .accessibilityLabel("\(session.done) of \(session.total) books matched")
            QsProgressBar(value: fraction)
            Text("Matching editions and covers…")
                .font(.subheadline)
                .foregroundStyle(theme.palette.ink2)
            if !session.recentCovers.isEmpty {
                HStack(spacing: Space.s20) {
                    ForEach(Array(session.recentCovers.enumerated()), id: \.offset) { _, data in
                        BookCover(source: .data(data), width: Size.coverM)
                    }
                }
            }
            if session.missingCovers > 0 {
                InfoBanner(message: "\(session.missingCovers) books have no cover yet. You can add your own photo later.")
            }
        } actions: {
            Button("Continue in the background", action: onContinue)
                .buttonStyle(QsButtonStyle(priority: .secondary))
        }
        .onAppear { showError = session.phase == .failed }
        .onChange(of: session.phase) { _, phase in
            if phase == .finished, !session.asksAboutShelves { onContinue() }
            showError = phase == .failed
        }
        .ownShelvesPrompt(session)
        .onChange(of: session.asksAboutShelves) { _, asking in
            if !asking, session.phase == .finished { onContinue() }
        }
        .alert("We couldn’t read this file", isPresented: $showError) {
            Button("Help") {
                if let url = URL(string: "https://www.goodreads.com/review/import") { openURL(url) }
            }
            Button("Try again") { showImporter = true }
        } message: {
            Text("Make sure it’s the CSV from Goodreads › My Books › Import and export, or from StoryGraph › Manage account.")
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            guard case .success(let url) = result else { return }
            session.start(fileURL: url, context: context)
        }
    }
}

// MARK: - Step 4 · Add your reading widget

struct WidgetGuideView: View {
    let onDone: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        OnboardingPage {
            OnboardingTitle(text: "Add your reading widget")
            WidgetPreview()
                .frame(maxWidth: .infinity)
                .padding(Space.s20)
                .background(theme.palette.soft, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
            Step(number: 1, text: "Touch and hold an empty spot on your Home Screen")
            Step(number: 2, text: "Tap Edit, then Add Widget")
            Step(number: 3, text: "Search “Quiet Reading” and pick a size")
        } actions: {
            Button("Done", action: onDone)
                .buttonStyle(QsButtonStyle(priority: .primary))
            Button("Remind me later", action: onDone)
                .buttonStyle(QsButtonStyle(priority: .text))
        }
    }

    private struct Step: View {
        let number: Int
        let text: LocalizedStringKey
        @Environment(\.theme) private var theme
        @ScaledMetric(relativeTo: .subheadline) private var badge = Size.iconL + Space.s4

        var body: some View {
            HStack(spacing: Space.s12) {
                Text("\(number)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.palette.onAccent)
                    .frame(width: badge, height: badge)
                    .background(theme.palette.accent, in: Circle())
                    .accessibilityHidden(true)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(theme.palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text("Step \(number). ") + Text(text))
        }
    }
}

/// Small widget mock-up (Figma: Widget · small, 158 × 158). Illustration only.
private struct WidgetPreview: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack(spacing: Space.s8) {
                BookCover(source: .asset("cover.quiet-orchard"), width: Space.s40)
                Text("Update")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.palette.onAccent)
                    .padding(.horizontal, Space.s12)
                    .frame(height: 36)
                    .background(theme.palette.accent, in: Capsule())
            }
            Text("The Quiet Orchard")
                .font(theme.headline(13, relativeTo: .footnote))
                .foregroundStyle(theme.palette.ink)
            QsProgressBar(value: 0.46)
            Text("p. 142 · 46%")
                .font(.caption2)
                .foregroundStyle(theme.palette.ink2)
        }
        .padding(Space.s12)
        .frame(width: 158, height: 158, alignment: .topLeading)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.palette.line, lineWidth: 0.75))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example of the reading widget, showing your current book with an Update button")
    }
}

// MARK: - Not available yet

/// For sources and sign-in that come in a later build.
struct NotReadyView: View {
    let onBack: () -> Void

    var body: some View {
        OnboardingPage {
            EmptyStateView(
                icon: "qs.info",
                title: "This comes in a later update",
                message: "For now you can import a CSV file or start fresh."
            )
        } actions: {
            Button("Go back", action: onBack)
                .buttonStyle(QsButtonStyle(priority: .primary))
        }
    }
}

#Preview {
    OnboardingFlow(onFinish: {})
        .environment(ImportSession())
        .modelContainer(for: Book.self, inMemory: true)
}
