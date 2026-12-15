import SwiftUI
import SwiftData

/// Figma › 5.3 · Tandem step 2 "Choose a friend": pick one friend and an optional finish date.
struct TandemInviteSheet: View {
    let book: Book
    var preselected: Friend? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(NotificationCenterModel.self) private var notifications
    @State private var chosen: String?
    @State private var query = ""
    @State private var withDate = false
    @State private var finishBy = Calendar.current.date(byAdding: .month, value: 1, to: .now) ?? .now
    private var social: SocialStore { .shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s16) {
                    Text("Read it in tandem").font(theme.headline(24, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Pick a friend who wants to read *\(book.title)* now. You’ll both see each other’s progress, notes and quotes.")
                        .font(.subheadline).foregroundStyle(theme.palette.ink2).fixedSize(horizontal: false, vertical: true)
                    if social.friends.isEmpty {
                        Text("Add a friend first: Profile › Friends.").font(.subheadline).foregroundStyle(theme.palette.ink2)
                    }
                    // Search (Kaja, 15 Dec 2026): by name or @name, once there's more than one friend to choose from.
                    if social.friends.count > 1 {
                        QsSearchField(prompt: "Search friends", text: $query)
                    }
                    let shown = social.friends.filter { $0.matches(query) }
                    if !social.friends.isEmpty && shown.isEmpty {
                        Text("No friend called “\(query)”. To read with someone new, add them first in Profile › Friends.")
                            .font(.subheadline).foregroundStyle(theme.palette.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(shown) { f in
                        Button { chosen = f.id } label: {
                            PersonRow(friend: f, line: f.readingTitle.map { String(localized: "Reading \($0)") } ?? "@\(f.handle)") {
                                Image(systemName: chosen == f.id ? "largecircle.fill.circle" : "circle")
                                    .font(.title3).foregroundStyle(chosen == f.id ? theme.palette.accent : theme.palette.lineStrong)
                                    .accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(chosen == f.id ? [.isSelected, .isButton] : .isButton)
                    }
                    SocialSectionLabel(text: String(localized: "Pace (optional)"))
                    FlowLayout {
                        QsChip(title: String(localized: "Your own pace"), isSelected: !withDate) { withDate = false }
                        QsChip(title: String(localized: "Finish by a date"), isSelected: withDate) { withDate = true }
                    }
                    if withDate {
                        DatePicker("Finish by", selection: $finishBy, in: Date.now..., displayedComponents: .date)
                            .tint(theme.palette.accent).foregroundStyle(theme.palette.ink)
                    }
                    Text("A note stays hidden until the other person reaches its page, so nothing is spoiled. Missing the date sends nothing.")
                        .font(.footnote).foregroundStyle(theme.palette.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s16)
            }
            .safeAreaInset(edge: .bottom) {
                Button("Send invite") { send() }
                    .buttonStyle(QsButtonStyle(priority: .primary))
                    .disabled(chosen == nil)
                    .padding(.horizontal, Space.s20)
                    .padding(.bottom, QsLayout.actionsAboveBottomLine)
                    .background(theme.palette.bg)
            }
            .background(theme.palette.bg.ignoresSafeArea())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.large])
        .onAppear { chosen = preselected?.id ?? (social.friends.count == 1 ? social.friends.first?.id : nil) }
    }

    private func send() {
        guard let id = chosen, let f = social.friend(id) else { return }
        social.invite(f, to: book, finishBy: withDate ? finishBy : nil)
        dismiss()
        notifications.show(String(localized: "Invite sent to \(f.name)"), message: String(localized: "The tandem starts when they say yes."), kind: .info)
    }
}

/// Book details › "In tandem with Zosia": a small card that opens the tandem page.
struct TandemCard: View {
    let book: Book
    let tandem: Tandem
    @Environment(\.theme) private var theme
    private var social: SocialStore { .shared }

    var body: some View {
        let f = social.friend(tandem.friendID)
        HStack(spacing: Space.s12) {
            Image("qs.users").resizable().frame(width: Size.iconM, height: Size.iconM)
                .foregroundStyle(theme.palette.accentInk)
                .frame(width: Space.s40, height: Space.s40)
                .background(theme.palette.soft2, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(tandem.status == .invited ? String(localized: "Invite sent to \(f?.name ?? "")") : String(localized: "In tandem with \(f?.name ?? "")"))
                    .font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                Text(tandem.status == .invited ? String(localized: "It starts when they say yes")
                     : String(localized: "\(f?.name ?? "") is on \(book.position(tandem.friendPage, withTotal: false))"))
                    .font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image("qs.chevron").resizable().frame(width: Size.iconS, height: Size.iconS).foregroundStyle(theme.palette.ink2)
                .accessibilityHidden(true)
        }
        .padding(Space.s16)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Figma › 5.3 · Tandem step 4 "Tandem page": laid out like Book details (cover header, tabs, progress card,
/// notes card, info rows), with both readers' progress and both readers' notes and quotes.
/// A friend's note past your page stays hidden until you reach it.
struct TandemView: View {
    let book: Book
    var backTitle: LocalizedStringKey = "Book"
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.duoLayout) private var duo
    @Environment(WidgetRouter.self) private var router
    @State private var updating: Book?
    @State private var finishAfterSheet: Book?
    @State private var addingNote = false
    @State private var confirmLeave = false
    @State private var openFriend = false
    @State private var tab: TandemTab = .progress
    private var social: SocialStore { .shared }
    enum TandemTab: Hashable { case progress, notes }

    private var tandem: Tandem? { social.tandem(for: book) }
    /// On the Duo (no bottom tab bar) the action is pinned to the bottom; on iPhone it stays in the progress card.
    private var pinActions: Bool { duo.mode != .phone }

    var body: some View {
        ScrollView {
            if let t = tandem, let f = social.friend(t.friendID) {
                let items = notes(t)
                VStack(alignment: .leading, spacing: Space.s16) {
                    header(f)
                    QsSegmented(options: [(TandemTab.progress, String(localized: "Progress")),
                                          (.notes, String(localized: "Notes & quotes · \(items.count)"))],
                                selection: $tab)
                    Group {
                        switch tab {
                        case .progress:
                            progressCard(t, f)
                            latestCard(items, friend: f)
                            infoCard(t, f)
                        case .notes:
                            if items.isEmpty {
                                Text("Notes and quotes you both save on this book show up here.")
                                    .font(.subheadline).foregroundStyle(theme.palette.ink2)
                            }
                            ForEach(items) { n in noteCard(n, friend: f) }
                            if !pinActions { addNoteButton }
                        }
                    }
                    .transition(.opacity)
                    .gentleAnimation(tab)
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s40)
            } else {
                Text("This tandem has ended. Your progress stays in your library.")
                    .font(.subheadline).foregroundStyle(theme.palette.ink2)
                    .padding(Space.s20)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar.padding(.horizontal, Space.s12).background(theme.palette.bg)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinActions, tandem != nil {
                Group { if tab == .notes { addNoteButton } else { updateButton } }
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s12)
                    .padding(.bottom, QsLayout.actionsAboveBottomLine)
                    .background(theme.palette.bgEnd)
            }
        }
        .background(theme.backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $updating, onDismiss: {
            if let b = finishAfterSheet { finishAfterSheet = nil; router.finishBook = b }
        }) { b in UpdatePageSheet(book: b, onFinish: { finishAfterSheet = b }) }
        .sheet(isPresented: $addingNote) { NoteComposer(book: book) }
        .navigationDestination(isPresented: $openFriend) {
            if let id = tandem?.friendID { FriendProfileView(friendID: id) }
        }
        .confirmationDialog("Leave this tandem?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave tandem", role: .destructive) { if let t = tandem { social.leave(t); dismiss() } }
        } message: {
            Text("Your progress, notes and quotes stay in your library.")
        }
    }

    // MARK: Parts

    private var topBar: some View {
        HStack(spacing: 0) {
            QsBackButton(title: backTitle)
            Spacer()
            Menu {
                Button("Leave tandem", role: .destructive) { confirmLeave = true }
            } label: {
                Image("qs.more").resizable().frame(width: Size.iconL, height: Size.iconL)
                    .foregroundStyle(theme.palette.ink)
                    .frame(width: Size.touchIos, height: Size.touchIos)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("More")
        }
    }

    private func header(_ f: Friend) -> some View {
        HStack(alignment: .top, spacing: Space.s16) {
            BookCover(source: .data(book.coverData), title: book.title, width: 112)
            VStack(alignment: .leading, spacing: Space.s8) {
                Text(book.title)
                    .font(theme.headline(24, relativeTo: .title2))
                    .foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline).foregroundStyle(theme.palette.ink2)
                }
                if let pages = book.pageCount {
                    Text(book.isAudio ? ReadingTime.duration(pages) : String(localized: "\(pages) pages"))
                        .font(.footnote).foregroundStyle(theme.palette.ink2)
                }
                QsChip(title: String(localized: "In tandem with \(f.name)"), isSelected: true, icon: "qs.users") { openFriend = true }
                    .accessibilityHint("Opens \(f.name)’s profile")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func progressCard(_ t: Tandem, _ f: Friend) -> some View {
        card(spacing: Space.s16) {
            progressRow(name: String(localized: "You"), page: book.currentPage)
            progressRow(name: f.name, page: t.friendPage)
            Text(aheadLine(t, f)).font(.footnote).foregroundStyle(theme.palette.ink2)
            if !pinActions { updateButton }
        }
    }

    private var updateButton: some View {
        Button("Update my page") { updating = book }
            .buttonStyle(QsButtonStyle(priority: .primary))
    }

    private var addNoteButton: some View {
        Button("Add a note") { addingNote = true }
            .buttonStyle(QsButtonStyle(priority: .secondary))
    }

    /// "Zosia is 34 pages ahead" / "You’re 12 pages ahead" / "You’re on the same page".
    private func aheadLine(_ t: Tandem, _ f: Friend) -> String {
        let gap = t.friendPage - book.currentPage
        if gap == 0 { return String(localized: "You’re on the same page.") }
        let n = abs(gap)
        let unit = book.isAudio ? String(localized: "min") : (n == 1 ? String(localized: "page") : String(localized: "pages"))
        return gap > 0 ? String(localized: "\(f.name) is \(n) \(unit) ahead.") : String(localized: "You’re \(n) \(unit) ahead.")
    }

    private func progressRow(name: String, page: Int) -> some View {
        let share = book.pageCount.map { $0 > 0 ? min(1, Double(page) / Double($0)) : 0 } ?? 0
        return VStack(alignment: .leading, spacing: Space.s8) {
            HStack {
                Text(name).font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                Spacer()
                Text(page == 0 ? String(localized: "Not started")
                     : book.pageCount == nil ? book.position(page, withTotal: false)
                     : "\(book.position(page)) · \(Int((share * 100).rounded()))%")
                    .font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            QsProgressBar(value: share, size: .m)
        }
        .accessibilityElement(children: .combine)
    }

    /// The newest note or quote you can see, like the notes card on Book details. Tap for all of them.
    @ViewBuilder private func latestCard(_ items: [TandemNote], friend f: Friend) -> some View {
        let visible = items.filter { $0.mine || $0.page <= book.currentPage }
        let hidden = items.count - visible.count
        if !items.isEmpty {
            Button { tab = .notes } label: {
                card(spacing: Space.s8) {
                    HStack(spacing: Space.s8) {
                        Image("qs.quote").resizable().frame(width: Size.iconM, height: Size.iconM)
                            .foregroundStyle(theme.palette.accentInk).accessibilityHidden(true)
                        Text("Notes & quotes · \(items.count)")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(theme.palette.ink)
                    }
                    if let n = visible.last {
                        Text(n.kind == .quote ? "“\(n.text)”" : n.text)
                            .font(theme.headline(17, relativeTo: .body)).foregroundStyle(theme.palette.ink)
                            .lineLimit(4).multilineTextAlignment(.leading)
                        Text(meta(n, friend: f)).font(.footnote).foregroundStyle(theme.palette.ink2)
                    }
                    if hidden > 0 {
                        Label { Text(visible.isEmpty
                                     ? (hidden == 1 ? String(localized: "1 note from \(f.name) is waiting further on")
                                                    : String(localized: "\(hidden) notes from \(f.name) are waiting further on"))
                                     : (hidden == 1 ? String(localized: "1 more is hidden until you read further")
                                                    : String(localized: "\(hidden) more are hidden until you read further"))) } icon: {
                            Image("qs.lock").resizable().frame(width: Size.iconS, height: Size.iconS)
                        }
                        .font(.footnote).foregroundStyle(theme.palette.ink2)
                    }
                }
            }
            .buttonStyle(QsPressStyle())
        }
    }

    private func infoCard(_ t: Tandem, _ f: Friend) -> some View {
        QsListCard {
            QsListRow(icon: "qs.users", title: "Reading with", subtitle: LocalizedStringKey("\(f.name) · @\(f.handle)")) { openFriend = true }
            QsListRow(icon: "qs.calendar", title: "Started together",
                      subtitle: LocalizedStringKey(t.started.formatted(.dateTime.day().month(.wide))))
            QsListRow(icon: "qs.target", title: "Pace",
                      subtitle: LocalizedStringKey(t.finishBy.map { String(localized: "Finish by \($0.formatted(.dateTime.day().month(.wide)))") }
                                                   ?? String(localized: "Your own pace")))
            QsListRow(icon: "qs.lock", title: "Spoilers", subtitle: "Notes stay hidden until you reach their page")
        }
    }

    private func meta(_ n: TandemNote, friend f: Friend) -> String {
        "\(n.mine ? String(localized: "You") : f.name) · \(n.kind == .quote ? String(localized: "quote") : String(localized: "note")) · \(book.position(n.page, withTotal: false))"
    }

    /// Mine (quotes + session notes on this book) and theirs, by page.
    private func notes(_ t: Tandem) -> [TandemNote] {
        var mine: [TandemNote] = book.quotes.map { TandemNote(mine: true, kind: .quote, page: $0.page ?? 0, text: $0.text) }
        mine += book.sessions.compactMap { s in s.note.flatMap { $0.isEmpty ? nil : TandemNote(mine: true, kind: .note, page: s.toPage, text: $0) } }
        return (mine + t.friendNotes).sorted { $0.page < $1.page }
    }

    @ViewBuilder private func noteCard(_ n: TandemNote, friend f: Friend) -> some View {
        let hidden = !n.mine && n.page > book.currentPage
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(meta(n, friend: f)).font(.footnote).foregroundStyle(theme.palette.ink2)
            if hidden {
                Label { Text("Hidden until you reach \(book.position(n.page, withTotal: false))") } icon: {
                    Image("qs.lock").resizable().frame(width: Size.iconS, height: Size.iconS)
                }
                .font(.body).foregroundStyle(theme.palette.ink2)
            } else {
                Text(n.kind == .quote ? "“\(n.text)”" : n.text)
                    .font(n.kind == .quote ? theme.headline(17, relativeTo: .body) : .body)
                    .foregroundStyle(theme.palette.ink)
            }
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hidden ? theme.palette.disabledBg : theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous)
            .strokeBorder(hidden ? Color.clear : theme.palette.line, lineWidth: Size.stroke))
        .accessibilityElement(children: .combine)
    }

    private func card<C: View>(spacing: CGFloat, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: spacing) { content() }
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous)
                .strokeBorder(theme.palette.line, lineWidth: Size.stroke))
    }
}

/// Home › "Reading in tandem": one row per tandem under Reading now. Cover, title, both progress bars, with who.
struct TandemHomeSection: View {
    let books: [Book]
    /// Touch and hold › Update page: Home opens its page update sheet.
    var onUpdate: (Book) -> Void = { _ in }
    @Environment(\.theme) private var theme
    private var social: SocialStore { .shared }

    private var pairs: [(Book, Tandem)] {
        social.tandems.filter { $0.status != .incoming }.compactMap { t in books.first { $0.matchKey == t.bookKey }.map { ($0, t) } }
    }

    var body: some View {
        if !pairs.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                Text("Reading in tandem")
                    .font(theme.headline(20, relativeTo: .title3))
                    .foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                QsListCard {
                    ForEach(pairs, id: \.1.id) { book, t in
                        NavigationLink { TandemView(book: book, backTitle: "Home") } label: { row(book, t) }
                            .buttonStyle(QsPressStyle())
                            .bookMenu(book, onUpdate: { onUpdate(book) })
                    }
                }
            }
        }
    }

    private func row(_ book: Book, _ t: Tandem) -> some View {
        let name = social.friend(t.friendID)?.name ?? ""
        let total = Double(max(book.pageCount ?? 0, 1))
        return HStack(spacing: Space.s12) {
            BookCover(source: .data(book.coverData), title: book.title, width: Space.s40)
            VStack(alignment: .leading, spacing: Space.s4) {
                Text(book.title)
                    .font(theme.headline(17, relativeTo: .body))
                    .foregroundStyle(theme.palette.ink)
                    .lineLimit(2)
                if t.status == .invited {
                    Text("Invite sent to \(name) · it starts when they say yes").font(.footnote).foregroundStyle(theme.palette.ink2)
                } else {
                    bar(label: String(localized: "You"), value: book.pageCount == nil ? 0 : Double(book.currentPage) / total)
                    bar(label: name, value: book.pageCount == nil ? 0 : Double(t.friendPage) / total)
                    Text(book.currentPage == 0 ? String(localized: "With \(name) · \(name) is on \(book.position(t.friendPage, withTotal: false))")
                         : String(localized: "With \(name) · you’re on \(book.position(book.currentPage, withTotal: false)), \(name) on \(book.position(t.friendPage, withTotal: false))"))
                        .font(.footnote).foregroundStyle(theme.palette.ink2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image("qs.chevron").resizable().frame(width: Size.iconS, height: Size.iconS)
                .foregroundStyle(theme.palette.ink2).accessibilityHidden(true)
        }
        .padding(Space.s12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the tandem")
    }

    private func bar(label: String, value: Double) -> some View {
        HStack(spacing: Space.s8) {
            Text(label).font(.caption.weight(.medium)).foregroundStyle(theme.palette.ink2)
                .frame(minWidth: Space.s40, alignment: .leading)
            QsProgressBar(value: min(1, value), size: .s)
        }
    }
}
