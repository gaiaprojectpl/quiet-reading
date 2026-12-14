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
                    ForEach(social.friends) { f in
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

/// Figma › 5.3 · Tandem step 4 "Tandem page": both progress bars, notes and quotes from both,
/// the friend's notes past your page stay hidden.
struct TandemView: View {
    let book: Book
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var updating: Book?
    @State private var confirmLeave = false
    private var social: SocialStore { .shared }

    private var tandem: Tandem? { social.tandem(for: book) }

    var body: some View {
        SocialPage(backTitle: "Book") {
            if let t = tandem, let f = social.friend(t.friendID) {
                VStack(alignment: .leading, spacing: Space.s16) {
                    ScreenTitle(title: "In tandem")
                    HStack(spacing: Space.s12) {
                        BookCover(source: .data(book.coverData), title: book.title, width: Size.coverS)
                        VStack(alignment: .leading, spacing: Space.s2) {
                            Text(book.title).font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                            Text(subtitle(t, f)).font(.footnote).foregroundStyle(theme.palette.ink2)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    VStack(alignment: .leading, spacing: Space.s16) {
                        SocialSectionLabel(text: String(localized: "Progress"))
                        progressRow(name: String(localized: "You"), page: book.currentPage)
                        progressRow(name: f.name, page: t.friendPage)
                    }
                    .padding(Space.s16)
                    .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
                    let items = notes(t)
                    SocialSectionLabel(text: String(localized: "Notes & quotes · \(items.count)"))
                    if items.isEmpty {
                        Text("Notes and quotes you both save on this book show up here.").font(.subheadline).foregroundStyle(theme.palette.ink2)
                    }
                    ForEach(items) { n in noteCard(n, friend: f) }
                    Button("Leave tandem") { confirmLeave = true }
                        .buttonStyle(QsButtonStyle(priority: .text, size: .small))
                        .frame(maxWidth: .infinity)
                }
            } else {
                Text("This tandem has ended. Your progress stays in your library.").font(.subheadline).foregroundStyle(theme.palette.ink2)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if tandem != nil {
                Button("Update my page") { updating = book }
                    .buttonStyle(QsButtonStyle(priority: .primary))
                    .padding(.horizontal, Space.s20)
                    .padding(.bottom, QsLayout.actionsAboveBottomLine)
            }
        }
        .sheet(item: $updating) { UpdatePageSheet(book: $0, onFinish: {}) }
        .confirmationDialog("Leave this tandem?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave tandem", role: .destructive) { if let t = tandem { social.leave(t); dismiss() } }
        } message: {
            Text("Your progress, notes and quotes stay in your library.")
        }
    }

    private func subtitle(_ t: Tandem, _ f: Friend) -> String {
        var parts = [String(localized: "You and \(f.name)"), String(localized: "since \(t.started.formatted(.dateTime.day().month(.wide)))")]
        if let d = t.finishBy { parts.append(String(localized: "finish by \(d.formatted(.dateTime.day().month(.wide)))")) }
        else { parts.append(String(localized: "your own pace")) }
        return parts.joined(separator: " · ")
    }

    private func progressRow(name: String, page: Int) -> some View {
        let share = book.pageCount.map { $0 > 0 ? min(1, Double(page) / Double($0)) : 0 } ?? 0
        return VStack(alignment: .leading, spacing: Space.s8) {
            HStack {
                Text(name).font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                Spacer()
                Text(book.pageCount == nil ? book.position(page, withTotal: false) : "\(book.position(page)) · \(Int((share * 100).rounded()))%")
                    .font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            QsProgressBar(value: share, size: .m)
        }
        .accessibilityElement(children: .combine)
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
            Text("\(n.mine ? String(localized: "You") : f.name) · \(n.kind == .quote ? String(localized: "quote") : String(localized: "note")) · \(book.position(n.page, withTotal: false))")
                .font(.footnote).foregroundStyle(theme.palette.ink2)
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
        .accessibilityElement(children: .combine)
    }
}
