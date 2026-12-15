import SwiftUI
import SwiftData
import CoreImage.CIFilterBuiltins

/// Figma › Mockups › 5.3 Friends & tandem reading · step 2 "Friends".
/// Invite link / QR code first (private by default), Find people (exact @name), requests, friends.
struct FriendsView: View {
    @Environment(\.theme) private var theme
    @Environment(NotificationCenterModel.self) private var notifications
    @Environment(\.modelContext) private var context
    @Query private var books: [Book]
    @AppStorage(ProfileKeys.handle) private var handle = ""
    @State private var showQR = false
    @State private var debugTandem: Book?
    @State private var debugFind = false
    private var social: SocialStore { .shared }

    private var currentBook: Book? { books.filter { $0.status == .reading }.max { $0.lastUpdated < $1.lastUpdated } }

    var body: some View {
        SocialPage(backTitle: "Profile") {
            VStack(alignment: .leading, spacing: Space.s16) {
                ScreenTitle(title: "Friends")
                inviteCard
                QsListCard {
                    NavigationLink(value: FriendsPage.find) {
                        QsListRowLabel(icon: "qs.search", title: "Find people", subtitle: "By their exact @name")
                    }
                    .buttonStyle(.plain)
                }
                if !social.incoming.isEmpty { invites }
                if !social.requests.isEmpty {
                    SocialSectionLabel(text: String(localized: "Requests · \(social.requests.count)"))
                    ForEach(social.requests) { f in
                        PersonRow(friend: f, line: f.inCommon > 0 ? String(localized: "@\(f.handle) · \(f.inCommon) in common") : "@\(f.handle)") {
                            HStack(spacing: Space.s8) {
                                Button("Accept") { social.accept(f); notifications.show(String(localized: "You and \(f.name) are friends"), message: String(localized: "You can see what each other is reading.")) }
                                    .buttonStyle(QsButtonStyle(priority: .primary, size: .small)).fixedSize()
                                Button("Ignore") { social.ignore(f) }
                                    .buttonStyle(QsButtonStyle(priority: .text, size: .small)).fixedSize()
                                    .accessibilityHint("\(f.name) isn’t told.")
                            }
                        }
                    }
                }
                if social.friends.isEmpty {
                    emptyState
                } else {
                    SocialSectionLabel(text: String(localized: "Friends · \(social.friends.count)"))
                    ForEach(social.friends) { f in
                        NavigationLink(value: FriendsPage.profile(f.id)) {
                            PersonRow(friend: f, line: line(for: f)) {
                                Image("qs.chevron").resizable().frame(width: Size.iconS, height: Size.iconS)
                                    .foregroundStyle(theme.palette.ink2).accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                if social.isSample {
                    Button("Remove sample friends") { social.clearSample() }
                        .buttonStyle(QsButtonStyle(priority: .text, size: .small))
                }
            }
        }
        .navigationDestination(for: FriendsPage.self) { page in
            switch page {
            case .find: FindPeopleView()
            case .profile(let id): FriendProfileView(friendID: id)
            }
        }
        .sheet(isPresented: $showQR) { QRCodeSheet(handle: handle) }
        .onAppear { Handle.ensure() }
        #if DEBUG
        // Test builds only: `-qsSocialDemo YES` starts with the sample friends.
        .task {
            if UserDefaults.standard.bool(forKey: "qsSocialDemo"), social.friends.isEmpty { social.useSample(currentBook: currentBook) }
            if UserDefaults.standard.string(forKey: "qsSocialOpen") == "tandem" { debugTandem = currentBook }
            if UserDefaults.standard.string(forKey: "qsSocialOpen") == "find" { debugFind = true }
        }
        .navigationDestination(item: $debugTandem) { TandemView(book: $0) }
        .navigationDestination(isPresented: $debugFind) { FindPeopleView() }
        #endif
    }

    private func line(for f: Friend) -> String {
        if let t = social.tandems.first(where: { $0.friendID == f.id && $0.status == .active }) { return String(localized: "In tandem: \(t.bookTitle)") }
        if let title = f.readingTitle { return String(localized: "Reading \(title)") }
        return "@\(f.handle)"
    }

    private var inviteCard: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Read with people you know").font(.body.weight(.semibold)).foregroundStyle(theme.palette.ink)
            Text("Send your link or show your code. Nobody can add you without one, unless your profile is public.")
                .font(.subheadline).foregroundStyle(theme.palette.ink2).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: Space.s12) {
                ShareLink(item: SocialStore.inviteLink(handle: handle),
                          message: Text("Read with me on Quiet Reading. I’m @\(handle).")) {
                    Text("Share my link")
                }
                .buttonStyle(QsButtonStyle(priority: .primary))
                Button("Show my QR code") { showQR = true }
                    .buttonStyle(QsButtonStyle(priority: .secondary))
            }
        }
        .padding(Space.s16)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
    }

    private var invites: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            SocialSectionLabel(text: String(localized: "Tandem invites"))
            ForEach(social.incoming) { t in
                if let f = social.friend(t.friendID) {
                    VStack(alignment: .leading, spacing: Space.s12) {
                        Text("\(f.name) wants to read *\(t.bookTitle)* with you")
                            .font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                        Text("\(t.bookAuthor) · \(f.name) is on page \(t.friendPage). The book goes to your Reading now.")
                            .font(.footnote).foregroundStyle(theme.palette.ink2)
                        VStack(spacing: Space.s12) {
                            Button("Start the tandem") { accept(t, from: f) }
                                .buttonStyle(QsButtonStyle(priority: .primary))
                            Button("Not now") { social.decline(t) }
                                .buttonStyle(QsButtonStyle(priority: .secondary))
                        }
                    }
                    .padding(Space.s16)
                    .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
                }
            }
        }
    }

    /// The invited book joins Reading now (found in the library by title + author, or added).
    private func accept(_ t: Tandem, from f: Friend) {
        let key = "t:\(t.bookTitle.lowercased())|\(t.bookAuthor.lowercased())"
        let book = books.first { $0.matchKey == key || ($0.title.lowercased() == t.bookTitle.lowercased() && $0.author.lowercased() == t.bookAuthor.lowercased()) }
            ?? { let b = Book(title: t.bookTitle, author: t.bookAuthor, pageCount: t.pageCount, status: .reading); context.insert(b); return b }()
        if book.status != .reading { book.status = .reading; book.lastUpdated = .now }
        try? context.save()
        social.start(t, bookKey: book.matchKey)
        notifications.show(String(localized: "Reading in tandem with \(f.name)"), message: String(localized: "\(t.bookTitle) is in your Reading now."))
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("No friends here yet").font(theme.headline(22, relativeTo: .title3)).foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Friends need an account, which comes with sync. Until then you can try it all with sample friends. Nothing leaves your phone.")
                .font(.subheadline).foregroundStyle(theme.palette.ink2).fixedSize(horizontal: false, vertical: true)
            Button("Try with sample friends") { social.useSample(currentBook: currentBook) }
                .buttonStyle(QsButtonStyle(priority: .secondary))
        }
        .padding(.top, Space.s8)
    }
}

enum FriendsPage: Hashable { case find, profile(String) }

/// Small caps section label, like Settings.
struct SocialSectionLabel: View {
    let text: String
    @Environment(\.theme) private var theme
    var body: some View {
        Text(text).textCase(.uppercase).font(.caption.weight(.semibold)).tracking(0.72)
            .foregroundStyle(theme.palette.ink2).accessibilityAddTraits(.isHeader)
            .padding(.top, Space.s8)
    }
}

/// Avatar (initials), name, one line, and something at the end.
struct PersonRow<Trailing: View>: View {
    let friend: Friend
    let line: String
    @ViewBuilder var trailing: Trailing
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .body) private var avatar = Space.s40 + Space.s4

    var body: some View {
        HStack(spacing: Space.s12) {
            AvatarView(image: nil, name: friend.name, size: avatar)
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(friend.name).font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                Text(line).font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            trailing
        }
        .padding(.vertical, Space.s4)
        .frame(minHeight: Size.touchIos)
        .contentShape(Rectangle())
    }
}

/// Step 3 · Find people: exact @name only, so nobody can browse users.
struct FindPeopleView: View {
    @Environment(\.theme) private var theme
    @State private var query = ""
    @FocusState private var focused: Bool
    private var social: SocialStore { .shared }

    var body: some View {
        SocialPage(backTitle: "Friends") {
            VStack(alignment: .leading, spacing: Space.s16) {
                ScreenTitle(title: "Find people")
                QsSearchField(prompt: "Their exact @name", text: $query, focus: $focused)
                if let f = social.search(query) {
                    NavigationLink(value: FriendsPage.profile(f.id)) {
                        PersonRow(friend: f, line: f.inCommon > 0 ? String(localized: "@\(f.handle) · \(f.inCommon) in common") : "@\(f.handle)") {
                            addButton(f)
                        }
                    }
                    .buttonStyle(.plain)
                } else if Handle.clean(query).count >= Handle.minLength {
                    Text("No one with that @name can be found. Check the spelling, or send them your link instead.")
                        .font(.subheadline).foregroundStyle(theme.palette.ink2)
                }
                Text("Only an exact @name finds someone, and only if their profile is public. Their shelves stay hidden until you’re friends.")
                    .font(.footnote).foregroundStyle(theme.palette.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { focused = true }
    }

    @ViewBuilder private func addButton(_ f: Friend) -> some View {
        if social.isFriend(f.id) {
            Text("Friends").font(.footnote.weight(.semibold)).foregroundStyle(theme.palette.accentInk)
        } else if social.isRequested(f.id) {
            Text("Requested").font(.footnote.weight(.semibold)).foregroundStyle(theme.palette.ink2)
        } else {
            Button("Add friend") { social.sendRequest(to: f) }
                .buttonStyle(QsButtonStyle(priority: .primary, size: .small)).fixedSize()
        }
    }
}

/// Step 4 / 5 · Someone's public profile (Kaja, 15 Dec 2026): who they are, what they read, what you share.
/// Friends see everything they share. A public profile you aren't friends with shows the basics (about, books
/// this year, favourite genres); a private one only their name until you're friends.
struct FriendProfileView: View {
    let friendID: String
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(NotificationCenterModel.self) private var notifications
    @Query private var books: [Book]
    @State private var pickingBook = false
    @State private var confirmBlock = false
    @State private var tandemBook: Book?
    @State private var openTandem: Book?
    private var social: SocialStore { .shared }

    /// The saved friend, with public details from the sample directory filled in for sample friends
    /// saved before profiles had them.
    private var person: Friend? {
        let sample = SocialStore.sampleDirectory.first { $0.id == friendID }
        guard var f = social.friend(friendID) ?? sample else { return nil }
        if let sample {
            f.about = f.about ?? sample.about
            f.booksThisYear = f.booksThisYear ?? sample.booksThisYear
            f.recentlyFinished = f.recentlyFinished ?? sample.recentlyFinished
            f.favouriteGenres = f.favouriteGenres ?? sample.favouriteGenres
        }
        return f
    }

    var body: some View {
        SocialPage(backTitle: "Back") {
            if let f = person {
                let friends = social.isFriend(f.id)
                VStack(alignment: .leading, spacing: Space.s24) {
                    header(f, friends: friends)
                    if friends || f.isPublic { statsRow(f, friends: friends) }
                    if friends { friendContent(f) } else { strangerContent(f) }
                }
            }
        }
        .sheet(isPresented: $pickingBook) {
            if let f = person { BookPickerSheet(friend: f) { tandemBook = $0 } }
        }
        .sheet(item: $tandemBook) { b in if let f = person { TandemInviteSheet(book: b, preselected: f) } }
        .navigationDestination(item: $openTandem) { TandemView(book: $0, backTitle: "Back") }
        .confirmationDialog("Block \(person?.name ?? "")?", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { if let f = person { social.block(f); dismiss() } }
        } message: {
            Text("You won’t be friends, any tandem ends, and they can’t find or add you. They aren’t told.")
        }
    }

    // MARK: Parts

    private func header(_ f: Friend, friends: Bool) -> some View {
        VStack(spacing: Space.s8) {
            AvatarView(image: nil, name: f.name, size: Space.s80)
            Text(f.name).font(theme.headline(28, relativeTo: .title)).foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text(friends ? String(localized: "@\(f.handle) · friends since \(f.since.formatted(.dateTime.month(.wide).year()))") : "@\(f.handle)")
                .font(.subheadline).foregroundStyle(theme.palette.ink2)
            if (friends || f.isPublic), let about = f.about, !about.isEmpty {
                Text(about).font(.body).foregroundStyle(theme.palette.ink)
                    .multilineTextAlignment(.center)
                    .padding(.top, Space.s4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// Three numbers: books this year, books you both have, tandems together (friends) or favourite genre count.
    private func statsRow(_ f: Friend, friends: Bool) -> some View {
        let together = social.tandems.filter { $0.friendID == f.id && $0.status != .incoming }.count
        return HStack(spacing: Space.s12) {
            stat(f.booksThisYear.map(String.init) ?? "–", String(localized: "books this year"))
            stat("\(f.inCommon)", String(localized: "books in common"))
            if friends { stat("\(together)", together == 1 ? String(localized: "tandem together") : String(localized: "tandems together")) }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: Space.s2) {
            Text(value).font(theme.headline(24, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
            Text(label).font(.caption).foregroundStyle(theme.palette.ink2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: Size.touchIos)
        .padding(.vertical, Space.s12)
        .padding(.horizontal, Space.s4)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Your own copy of a book (same title), for its cover.
    private func localCover(_ title: String) -> Data? {
        let key = title.lowercased()
        return books.first { $0.title.lowercased() == key && $0.coverData != nil }?.coverData
    }

    private func bookRow(title: String, line: String, coverTitle: String, author: String = "") -> some View {
        HStack(spacing: Space.s12) {
            if let data = localCover(coverTitle) {
                BookCover(source: .data(data), title: coverTitle, width: Size.coverS)
            } else {
                WebCover(title: coverTitle, author: author, width: Size.coverS)
            }
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                Text(line).font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func genres(_ list: [String]) -> some View {
        FlowLayout {
            ForEach(list, id: \.self) { g in
                Text(g).font(.subheadline.weight(.medium)).foregroundStyle(theme.palette.ink)
                    .padding(.horizontal, Space.s12).padding(.vertical, Space.s8)
                    .background(theme.palette.soft2, in: Capsule())
            }
        }
    }

    private func starsLine(_ b: SharedBook) -> String {
        guard let s = b.stars else { return b.author }
        return String(localized: "\(b.author) · \(s.formatted(.number.precision(.fractionLength(0...1)))) stars")
    }

    @ViewBuilder private func friendContent(_ f: Friend) -> some View {
        if let title = f.readingTitle {
            VStack(alignment: .leading, spacing: Space.s12) {
                SocialSectionLabel(text: String(localized: "Reading now"))
                bookRow(title: title,
                        line: [f.readingAuthor, f.readingPercent.map { "\($0)%" }].compactMap { $0 }.joined(separator: " · "),
                        coverTitle: title, author: f.readingAuthor ?? "")
            }
        }
        Button("Invite to tandem") { pickingBook = true }
            .buttonStyle(QsButtonStyle(priority: .primary))
        let together = social.tandems.filter { $0.friendID == f.id && $0.status != .incoming }
        if !together.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                SocialSectionLabel(text: String(localized: "Reading together"))
                ForEach(together) { t in
                    let mine = books.first { $0.matchKey == t.bookKey }
                    Button { openTandem = mine } label: {
                        bookRow(title: t.bookTitle, line: String(localized: "\(f.name) is on page \(t.friendPage)"), coverTitle: t.bookTitle, author: t.bookAuthor)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(QsPressStyle())
                    .disabled(mine == nil)
                    .accessibilityHint("Opens the tandem")
                }
            }
        }
        if let finished = f.recentlyFinished, !finished.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                SocialSectionLabel(text: String(localized: "Recently finished"))
                ForEach(finished, id: \.self) { b in bookRow(title: b.title, line: starsLine(b), coverTitle: b.title, author: b.author) }
            }
        }
        if let g = f.favouriteGenres, !g.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                SocialSectionLabel(text: String(localized: "Likes to read"))
                genres(g)
            }
        }
        if !f.sharedShelves.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                SocialSectionLabel(text: String(localized: "Shelves \(f.name) shares"))
                QsListCard {
                    ForEach(f.sharedShelves.sorted { $0.key < $1.key }, id: \.key) { name, count in
                        QsListRow(icon: "qs.bookmark", title: LocalizedStringKey(name), subtitle: LocalizedStringKey(String(localized: "\(count) books")))
                    }
                }
            }
        }
        Menu {
            Button("Remove friend") { social.remove(f); dismiss(); notifications.show(String(localized: "\(f.name) removed"), message: String(localized: "They aren’t told."), kind: .info) }
            Button("Block", role: .destructive) { confirmBlock = true }
            Button("Report") { notifications.show(String(localized: "Thanks for telling us"), message: String(localized: "We’ll look at it. \(f.name) isn’t told."), kind: .info) }
        } label: {
            Text("Remove friend, block or report").font(.subheadline.weight(.semibold)).foregroundStyle(theme.palette.accentInk)
                .frame(maxWidth: .infinity, minHeight: Size.touchIos)
        }
    }

    @ViewBuilder private func strangerContent(_ f: Friend) -> some View {
        if f.isPublic, let g = f.favouriteGenres, !g.isEmpty {
            VStack(alignment: .leading, spacing: Space.s12) {
                SocialSectionLabel(text: String(localized: "Likes to read"))
                genres(g)
            }
        }
        VStack(alignment: .leading, spacing: Space.s4) {
            Text(f.isPublic ? String(localized: "Become friends to see more") : String(localized: "\(f.name) keeps their shelves to themselves"))
                .font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
            Text("Once you’re friends, you’ll see what they’re reading and the shelves they share.")
                .font(.footnote).foregroundStyle(theme.palette.ink2)
        }
        .padding(Space.s16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
        if social.isRequested(f.id) {
            Text("Request sent. You’ll be friends when \(f.name) says yes.").font(.subheadline).foregroundStyle(theme.palette.ink2)
        } else {
            Button("Add friend") { social.sendRequest(to: f) }.buttonStyle(QsButtonStyle(priority: .primary))
        }
    }
}

/// A cover found online by title and author (books on someone else's profile), with the title placeholder until then.
struct WebCover: View {
    let title: String
    let author: String
    var width: CGFloat = Size.coverS
    @Environment(\.theme) private var theme
    @State private var url: URL?

    var body: some View {
        RemoteImage(url: url) {
            ZStack {
                theme.palette.disabledBg
                Text(title).font(.caption2).foregroundStyle(theme.palette.ink2)
                    .multilineTextAlignment(.center).padding(Space.s4)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(RoundedRectangle(cornerRadius: theme.radii.cover, style: .continuous))
        .shadow(color: .black.opacity(0.16), radius: 4, x: 0, y: 3)
        .accessibilityHidden(true)
        .task(id: title) { url = await BookSearch.coverURL(title: title, author: author) }
    }
}

/// From a friend's profile: which of your books to read in tandem.
struct BookPickerSheet: View {
    let friend: Friend
    let onPick: (Book) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Query(sort: \Book.lastUpdated, order: .reverse) private var books: [Book]

    @State private var query = ""
    private var choices: [Book] { books.filter { $0.status == .reading || $0.status == .toRead } }
    private var shown: [Book] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return choices }
        let opts: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        return choices.filter { $0.title.range(of: q, options: opts) != nil || $0.author.range(of: q, options: opts) != nil }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("Which book with \(friend.name)?").font(theme.headline(24, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                    if choices.isEmpty {
                        Text("Add a book to Reading or Want to read first.").font(.subheadline).foregroundStyle(theme.palette.ink2)
                    }
                    if choices.count > 1 {
                        QsSearchField(prompt: "Search your books", text: $query)
                    }
                    if !choices.isEmpty && shown.isEmpty {
                        Text("Nothing on Reading or Want to read matches “\(query)”.").font(.subheadline).foregroundStyle(theme.palette.ink2)
                    }
                    ForEach(shown) { b in
                        Button { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + Motion.base) { onPick(b) } } label: {
                            HStack(spacing: Space.s12) {
                                BookCover(source: .data(b.coverData), title: b.title, width: Size.coverS)
                                VStack(alignment: .leading, spacing: Space.s2) {
                                    Text(b.title).font(.body.weight(.medium)).foregroundStyle(theme.palette.ink)
                                    Text(b.author).font(.footnote).foregroundStyle(theme.palette.ink2)
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(Space.s20)
            }
            .background(theme.palette.bg.ignoresSafeArea())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Profile › Your @name. Change it once every 30 days.
struct HandleEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @AppStorage(ProfileKeys.handle) private var handle = ""
    @AppStorage(SocialKeys.handleChanged) private var changedAt = 0.0
    @State private var draft = ""

    private var waitDays: Int { Handle.daysUntilChange(lastChanged: changedAt) }
    private var problem: String? { Handle.problem(Handle.clean(draft)) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("Your @name").font(theme.headline(24, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                QsTextField(label: "@name", text: $draft, capitalization: .never)
                    .disabled(waitDays > 0)
                Text(waitDays > 0 ? String(localized: "You can change it again in \(waitDays) days.")
                     : (problem ?? String(localized: "Friends find you by it. You can change it once a month.")))
                    .font(.footnote)
                    .foregroundStyle(problem != nil && waitDays == 0 && !draft.isEmpty ? theme.palette.error : theme.palette.ink2)
                Spacer()
                Button("Save") {
                    handle = Handle.clean(draft); changedAt = Date.now.timeIntervalSince1970; dismiss()
                }
                .buttonStyle(QsButtonStyle(priority: .primary))
                .disabled(waitDays > 0 || problem != nil || Handle.clean(draft) == handle)
                .padding(.bottom, Space.s24)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s16)
            .background(theme.palette.bg.ignoresSafeArea())
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .presentationDetents([.medium])
        .onAppear { Handle.ensure(); draft = handle }
    }
}

/// "Show my QR code": a friend scans it with their camera to add you.
struct QRCodeSheet: View {
    let handle: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: Space.s16) {
            Text("Scan to add me").font(theme.headline(24, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                .padding(.top, Space.s32)
            if let img = Self.qr(SocialStore.inviteLink(handle: handle).absoluteString) {
                Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 220, height: 220)
                    .padding(Space.s16)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
                    .accessibilityLabel("QR code that adds @\(handle) as a friend")
            }
            Text("@\(handle)").font(.body.weight(.semibold)).foregroundStyle(theme.palette.ink)
            Text("Your friend points their phone camera at it.").font(.footnote).foregroundStyle(theme.palette.ink2)
            Spacer()
            Button("Done") { dismiss() }.buttonStyle(QsButtonStyle(priority: .primary))
                .padding(.horizontal, Space.s20).padding(.bottom, Space.s24)
        }
        .frame(maxWidth: .infinity)
        .background(theme.palette.bg.ignoresSafeArea())
        .presentationDetents([.large])
    }

    static func qr(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8); f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// A pushed friends / tandem page: pinned "‹ Back", 20 pt sides, the theme backdrop, no system bar (like Settings pages).
struct SocialPage<Content: View>: View {
    let backTitle: LocalizedStringKey
    @ViewBuilder var content: Content
    @Environment(\.theme) private var theme

    init(backTitle: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.backTitle = backTitle
        self.content = content()
    }

    var body: some View {
        PinnedBackScroll(backTitle: backTitle) {
            content
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, Space.s40)
        }
        .background(theme.backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}
