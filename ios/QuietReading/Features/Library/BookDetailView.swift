import SwiftUI
import SwiftData
import PhotosUI

/// Flow 7 › Step 2 · Book details: header with the shelf chip, progress, notes, Started / Moods / Source.
struct BookDetailView: View {
    let book: Book
    /// False on the open Duo, where details sit on the right page next to the Library.
    var showsBack = true
    var onRemoved: () -> Void = {}

    @Environment(\.theme) private var theme
    @Environment(\.duoLayout) private var duo
    @Environment(PlusAccess.self) private var plus
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @Environment(WidgetRouter.self) private var router

    @State private var updating: Book?
    @State private var finishing: Book?
    @State private var finishAfterSheet: Book?
    @State private var showMove = false
    @State private var finishAfterMove = false
    @State private var editing = false
    @State private var editingNote: ReadingSession?
    /// Minutes from the reading timer, filled into the page update.
    @State private var timerMinutes: Int?
    @State private var editingQuote: Quote?
    @State private var deletingNote: ReadingSession?
    @State private var deletingQuote: Quote?
    /// Series (Wikidata): the next unread book, once the series is loaded.
    @Query private var library: [Book]
    @State private var seriesNext: SeriesGuide.Next?
    @State private var openSeries: WorkIndex.Series?
    @State private var openNext: Book?
    @State private var removeAfterSheet = false
    @State private var confirmRemove = false
    @State private var editingMoods = false
    @State private var editingShelves = false
    @State private var tab: DetailTab = .progress
    @State private var addingQuote = false
    @State private var addingNote = false
    @State private var marginNotes = false
    @State private var quoteSource: QuoteSource?
    @State private var pendingQuoteSource: QuoteSource?
    /// iPhone Duo open: typing or writing a quote / note opens on its own page, the book on the other (Kaja, 30 Nov).
    @State private var duoEditor: DuoEditor?
    @State private var coverMenu = false
    @State private var takingCover = false
    @State private var pickingCover = false
    @State private var pickedCover: PhotosPickerItem?
    @State private var savingCover = false

    enum DetailTab: Hashable { case progress, quotes, notes }

    private var notes: [ReadingSession] {
        book.sessions.filter { !($0.note ?? "").isEmpty }.sorted { $0.date > $1.date }
    }
    private var quotes: [Quote] { book.quotes.sorted { $0.date > $1.date } }

    /// On the Duo (no bottom tab bar) actions are pinned to the bottom; on iPhone they stay in the card.
    private var pinActions: Bool { duo.mode != .phone }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                header
                QsSegmented(options: [(DetailTab.progress, String(localized: "Progress")),
                                      (.quotes, String(localized: "Quotes · \(book.quotes.count)")),
                                      (.notes, String(localized: "Notes"))],
                            selection: $tab)
                Group {
                    switch tab {
                    case .progress:
                        progressCard
                        notesCard
                        infoCard
                    case .quotes: quotesTab
                    case .notes: notesTab
                    }
                }
                .transition(.opacity)
                .gentleAnimation(tab)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
            .padding(.bottom, Space.s40)
        }
        // Back, share and more stay pinned at the top while the page scrolls.
        .safeAreaInset(edge: .top, spacing: 0) {
            topBar.padding(.horizontal, Space.s12).background(theme.palette.bg)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinActions, tab == .quotes {
                addQuoteButton
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s12)
                    .padding(.bottom, QsLayout.actionsAboveBottomLine)
                    .background(theme.palette.bgEnd)
            } else if pinActions, tab == .notes {
                addNoteButton
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s12)
                    .padding(.bottom, QsLayout.actionsAboveBottomLine)
                    .background(theme.palette.bgEnd)
            } else if pinActions, hasActions {
                actions
                    .padding(.horizontal, Space.s20)
                    .padding(.top, Space.s12)
                    .padding(.bottom, QsLayout.actionsAboveBottomLine)
                    .background(theme.palette.bgEnd)
            }
        }
        .background(theme.backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $updating, onDismiss: {
            if let b = finishAfterSheet { finishAfterSheet = nil; finishing = b }
        }) { b in
            UpdatePageSheet(book: b, timerMinutes: timerMinutes, onFinish: { finishAfterSheet = b })
        }
        .onChange(of: finishing) { _, b in
                // The Finished moment opens from the root (RootView), so it stays even if this screen goes away.
                if let b { finishing = nil; router.finishBook = b }
            }
        .sheet(isPresented: $showMove, onDismiss: {
            if removeAfterSheet { removeAfterSheet = false; confirmRemove = true }
            // Moving to Finished opens the Finished moment (rating, feelings), same as the Finished button.
            if finishAfterMove { finishAfterMove = false; finishing = book }
        }) {
            MoveToShelfSheet(book: book, onRemove: { removeAfterSheet = true }, onFinish: { finishAfterMove = true })
        }
        .sheet(isPresented: $editingMoods) { MoodsSheet(book: book) }
        .sheet(isPresented: $editingShelves) { ShelfPickerSheet(book: book) }
        .sheet(isPresented: $editing) { EditBookView(book: book).modifier(QsNotificationHost()) }
        .onChange(of: ReadingTimer.shared.finished?.bookKey) { _, key in
            guard let key, key == book.matchKey, let done = ReadingTimer.shared.finished else { return }
            ReadingTimer.shared.finished = nil
            timerMinutes = done.minutes
            updating = book
        }
        .sheet(item: $editingNote) { NoteComposer(book: book, editing: $0) }
        .sheet(item: $editingQuote) { q in
            QuoteEditor(book: book, draft: QuoteFlow.QuoteDraft(text: q.text, page: q.page, fromPhoto: q.fromPhoto), editing: q,
                        onDone: { editingQuote = nil })
                .modifier(QsNotificationHost())
                .presentationDetents([.large])
        }
        .confirmationDialog("Delete this note?", isPresented: Binding(get: { deletingNote != nil }, set: { if !$0 { deletingNote = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let n = deletingNote {
                    if n.fromPage == n.toPage { context.delete(n) } else { n.note = nil; n.noteDrawing = nil }
                    try? context.save()
                }
                deletingNote = nil
            }
            Button("Keep it", role: .cancel) { deletingNote = nil }
        } message: { Text("This can’t be undone.") }
        .confirmationDialog("Delete this quote?", isPresented: Binding(get: { deletingQuote != nil }, set: { if !$0 { deletingQuote = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let q = deletingQuote { context.delete(q); try? context.save() }
                deletingQuote = nil
            }
            Button("Keep it", role: .cancel) { deletingQuote = nil }
        } message: { Text("This can’t be undone.") }
        .navigationDestination(item: $openSeries) { SeriesView(series: $0, author: book.author.components(separatedBy: ", ").first ?? book.author, backTitle: book.title) }
        .navigationDestination(item: $openNext) { BookDetailView(book: $0) }
        .sheet(isPresented: $addingQuote, onDismiss: {
            if let s = pendingQuoteSource {
                pendingQuoteSource = nil
                if s == .typed && duo.mode == .book { duoEditor = .quote } else { quoteSource = s }
            }
        }) {
            AddQuoteSheet(onChoose: { pendingQuoteSource = $0 })
        }
        .fullScreenCover(item: Binding(get: { quoteSource == .photo ? quoteSource : nil }, set: { quoteSource = $0 })) {
            QuoteFlow(book: book, source: $0).duoCover()
        }
        // Type or write: a modal like Add a note.
        .sheet(item: Binding(get: { quoteSource == .typed ? quoteSource : nil }, set: { quoteSource = $0 })) {
            QuoteFlow(book: book, source: $0)
                .padding(.top, Space.s16)
                .presentationDetents([.large])
                .presentationCornerRadius(theme.radii.sheet)
        }
        .sheet(isPresented: Binding(get: { addingNote && duo.mode != .book }, set: { addingNote = $0 })) { NoteComposer(book: book) }
        .onChange(of: addingNote) { _, on in if on && duo.mode == .book { addingNote = false; duoEditor = .note } }
        .fullScreenCover(item: $duoEditor) { DuoEditorSplit(book: book, editor: $0).duoCover().modifier(QsNotificationHost()) }
        .fullScreenCover(isPresented: $marginNotes) { MarginNotesView(book: book).duoCover().modifier(QsNotificationHost()) }
        // Cover photo: take one of the book in your hands, or pick one from Photos.
        .confirmationDialog(book.coverData == nil ? "Add a cover" : "Change the cover", isPresented: $coverMenu, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Take a photo") { takingCover = true } }
            Button("Choose from Photos") { pickingCover = true }
        } message: {
            Text("Hold the book flat and fill the frame. The cover is trimmed for you.")
        }
        .fullScreenCover(isPresented: $takingCover) {
            CameraCapture(front: false) { image in setCover(image) }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $pickingCover, selection: $pickedCover, matching: .images)
        .onChange(of: pickedCover) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { setCover(image) }
                pickedCover = nil
            }
        }
        #if DEBUG
        .task {
            switch UserDefaults.standard.string(forKey: "qsLibrary") {
            case "move": showMove = true
            case "edit": editing = true
            case "timer": ReadingTimer.shared.start(book, accentHex: theme.accentHex)
            case "editquote", "editnote", "notes":
                // Test builds: a sample note and quote (marked as test text) so the menus can be checked.
                if quotes.isEmpty { let q = Quote(text: "Test quote for checking Edit and Delete.", page: 12, mood: "Hopeful", showOnWidget: false, fromPhoto: false); q.book = book; context.insert(q) }
                if notes.isEmpty { let n = ReadingSession(fromPage: 12, toPage: 12, note: "Test note for checking Edit and Delete."); n.book = book; context.insert(n) }
                try? context.save()
                let which = UserDefaults.standard.string(forKey: "qsLibrary")
                if which == "editquote" { tab = .quotes; editingQuote = quotes.first }
                if which == "editnote" { tab = .notes; editingNote = notes.first }
                if which == "notes" { tab = .notes }
            case "duonote": if duo.mode == .book { duoEditor = .note } else { addingNote = true }
            case "duoquote": tab = .quotes; if duo.mode == .book { duoEditor = .quote } else { quoteSource = .typed }
            case "moods": editingMoods = true
            case "shelves": editingShelves = true
            case "margin": marginNotes = true
            case "quotes": tab = .quotes
            case "quoteselect", "quotetype": tab = .quotes; quoteSource = UserDefaults.standard.string(forKey: "qsLibrary") == "quotetype" ? .typed : .photo
            default: break
            }
        }
        #endif
        // Flow 7 › Remove a book
        .alert("Remove “\(book.title)”?", isPresented: $confirmRemove) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive, action: remove)
        } message: {
            Text("Your progress, notes and quotes for this book will be deleted. This can’t be undone.")
        }
    }

    // MARK: Parts

    private var topBar: some View {
        HStack(spacing: 0) {
            if showsBack { QsBackButton(title: "Library") }
            Spacer()
            ShareLink(item: String(localized: "I’m reading \(book.title) by \(book.author)")) {
                topIcon("qs.share")
            }
            .accessibilityLabel("Share")
            Menu {
                Button("Edit details") { editing = true }
                Button("Move to shelf") { showMove = true }
                Button("Remove from library", role: .destructive) { confirmRemove = true }
            } label: {
                topIcon("qs.more")
            }
            .accessibilityLabel("More")
        }
    }

    private func topIcon(_ name: String) -> some View {
        Image(name)
            .resizable()
            .frame(width: Size.iconL, height: Size.iconL)
            .foregroundStyle(theme.palette.ink)
            .frame(width: Size.touchIos, height: Size.touchIos)
            .contentShape(Rectangle())
    }

    /// Saves the reader's own cover photo (trimmed to the book). Saving is silent.
    private func setCover(_ image: UIImage) {
        savingCover = true
        Task {
            let cover = await CoverCropper.crop(image)
            book.coverData = cover.coverJPEG()
            savingCover = false
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: Space.s16) {
            VStack(spacing: Space.s4) {
                Button { coverMenu = true } label: {
                    BookCover(source: .data(book.coverData), title: book.title, width: 112)
                        .overlay { if savingCover { ProgressView().tint(theme.palette.ink) } }
                }
                .buttonStyle(QsPressStyle())
                .accessibilityLabel(book.coverData == nil ? "Add a cover photo" : "Change the cover")
                Button(book.coverData == nil ? "Add cover" : "Change cover") { coverMenu = true }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(theme.palette.accentInk)
                    .frame(minHeight: Size.touchIos)
                    .accessibilityHidden(true)   // same action as the cover above
            }
            .gentleAnimation(book.coverData)
            VStack(alignment: .leading, spacing: Space.s8) {
                Text(book.title)
                    .font(theme.headline(24, relativeTo: .title2))
                    .foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline).foregroundStyle(theme.palette.ink2)
                }
                if let pages = book.pageCount {
                    Text(book.isAudio ? ReadingTime.duration(pages) : String(localized: "\(pages) pages")).font(.footnote).foregroundStyle(theme.palette.ink2)
                }
                QsChip(title: book.status.bookLabel, isSelected: true, icon: book.status.icon) { showMove = true }
                    .accessibilityHint("Move to another shelf")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var progressCard: some View {
        if book.status == .reading {
            card(spacing: Space.s12) {
                if let progress = book.progress, let pages = book.pageCount {
                    QsProgressBar(value: progress)
                    Text(progressLine(pages: pages, progress: progress))
                        .font(.footnote)
                        .foregroundStyle(theme.palette.ink2)
                }
                timerRow
                if !pinActions { actions }
            }
        } else if book.status == .toRead || book.status == .unsorted, !pinActions {
            actions
        }
    }

    /// "p. 142 of 310 · 46% · about 3 h 20 min left"
    private func progressLine(pages: Int, progress: Double) -> String {
        var line = book.currentPage == 0
            ? String(localized: "Not started")
            : "\(book.position(withTotal: pages > 0)) · \(progress.formatted(.percent.precision(.fractionLength(0))))"
        if let left = book.minutesLeft(), left > 0 { line += " · " + ReadingTime.left(left).lowercased() }
        return line
    }

    /// Calm reading timer: "Start reading" or, while it runs, the time so far and Stop (Live Activity too).
    @ViewBuilder private var timerRow: some View {
        let timer = ReadingTimer.shared
        if timer.isRunning(for: book), let started = timer.started {
            HStack(spacing: Space.s12) {
                Image("qs.book").resizable().frame(width: Size.iconM, height: Size.iconM)
                    .foregroundStyle(theme.palette.accentInk).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.s2) {
                    Text("Reading now").font(.footnote.weight(.semibold)).foregroundStyle(theme.palette.ink)
                    Text(timerInterval: started...Date.distantFuture, countsDown: false)
                        .font(.footnote.monospacedDigit()).foregroundStyle(theme.palette.ink2)
                }
                Spacer()
                Button("Stop") { timer.stop() }
                    .buttonStyle(QsButtonStyle(priority: .secondary, size: .small)).fixedSize()
                    .accessibilityHint("Stops the timer and opens the page update")
            }
            .padding(Space.s12)
            .background(theme.palette.soft2, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
        } else {
            Button {
                timer.start(book, accentHex: theme.accentHex)
            } label: {
                Label { Text("Start the reading timer") } icon: { Image("qs.calendar").resizable().frame(width: Size.iconM, height: Size.iconM) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.palette.accentInk)
                    .frame(maxWidth: .infinity, minHeight: Size.touchIos)
            }
            .buttonStyle(QsPressStyle())
            .accessibilityHint("A reading timer. It shows on the Lock Screen and fills in your reading time when you stop.")
        }
    }

    private var hasActions: Bool { book.status == .reading || book.status == .toRead || book.status == .unsorted || book.status == .read }

    /// Tandem (Figma › 5.3): invite a friend to read this book at the same time, or open the tandem.
    @State private var invitingTandem = false
    @State private var showTandem = false

    @ViewBuilder private var actions: some View {
        VStack(spacing: Space.s12) {
            statusActions
            if let t = SocialStore.shared.tandem(for: book) {
                Button { showTandem = true } label: { TandemCard(book: book, tandem: t) }.buttonStyle(.plain)
            } else if book.status == .toRead {
                // While reading, Invite to tandem is the second button under Update (statusActions).
                Button("Invite to tandem") { invitingTandem = true }
                    .buttonStyle(QsButtonStyle(priority: .text, size: .small))
            }
        }
        .sheet(isPresented: $invitingTandem) { TandemInviteSheet(book: book) }
        .navigationDestination(isPresented: $showTandem) { TandemView(book: book) }
    }

    @ViewBuilder private var statusActions: some View {
        if book.status == .reading {
            // Primary on top, secondary below (Kaja, 12 Dec 2026). Finished and Did not finish live in the
            // Update sheet; the second button invites a friend (Kaja, 15 Dec 2026).
            VStack(spacing: Space.s12) {
                Button("Update") { updating = book }
                    .buttonStyle(QsButtonStyle(priority: .primary))
                if SocialStore.shared.tandem(for: book) == nil {
                    Button("Invite to tandem") { invitingTandem = true }
                        .buttonStyle(QsButtonStyle(priority: .secondary))
                }
            }
        } else if book.status == .toRead {
            Button("Start reading") { move(to: .reading) }
                .buttonStyle(QsButtonStyle(priority: .primary))
        } else if book.status == .unsorted {
            // From a bookshelf scan: the one thing to do is say where it belongs.
            Button("Move to shelf") { showMove = true }
                .buttonStyle(QsButtonStyle(priority: .primary))
        } else if book.status == .read {
            // Rereads (Kaja, 13 Dec 2026): the finish is kept as an earlier read.
            Button("Read it again") { readAgain() }
                .buttonStyle(QsButtonStyle(priority: .secondary))
        }
    }

    private func readAgain() {
        let undo = book.readAgain()
        try? context.save()
        notifications.show(String(localized: "Reading again"),
                           message: String(localized: "Your earlier read of “\(book.title)” is kept."),
                           kind: .info, actionTitle: String(localized: "Undo")) { [context] in
            undo()
            try? context.save()
        }
    }

    @ViewBuilder private var notesCard: some View {
        if let quote = quotes.first {
            card(spacing: Space.s8) {
                cardHeader(count: quotes.count + notes.count)
                Text("“\(quote.text)”")
                    .font(theme.headline(17, relativeTo: .body))
                    .foregroundStyle(theme.palette.ink)
                    .lineLimit(4)
                Text(quoteMeta(quote)).font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            .onTapGesture { tab = .quotes }
        } else if let latest = notes.first, let text = latest.note {
            card(spacing: Space.s8) {
                HStack(spacing: Space.s8) {
                    Image("qs.quote")
                        .resizable()
                        .frame(width: Size.iconM, height: Size.iconM)
                        .foregroundStyle(theme.palette.accentInk)
                        .accessibilityHidden(true)
                    Text("Notes & quotes · \(notes.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.palette.ink)
                }
                Text("“\(text)”")
                    .font(theme.headline(17, relativeTo: .body))
                    .foregroundStyle(theme.palette.ink)
                Text("p. \(latest.toPage) · \(latest.date.formatted(.dateTime.day().month(.wide)))")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.ink2)
            }
        }
    }

    private func cardHeader(count: Int) -> some View {
        HStack(spacing: Space.s8) {
            Image("qs.quote").resizable().frame(width: Size.iconM, height: Size.iconM)
                .foregroundStyle(theme.palette.accentInk).accessibilityHidden(true)
            Text("Notes & quotes · \(count)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.palette.ink)
        }
    }

    /// "p. 98 · Cozy" (+ "from a page photo")
    private func quoteMeta(_ q: Quote) -> String {
        var parts: [String] = []
        if let page = q.page { parts.append(String(localized: "p. \(page)")) }
        if let mood = q.mood { parts.append(String(localized: String.LocalizationValue(mood))) }
        if q.fromPhoto { parts.append(String(localized: "from a page photo")) }
        return parts.joined(separator: " · ")
    }

    // MARK: Quotes tab (Flow 9 › Step 1)

    @ViewBuilder private var quotesTab: some View {
        if quotes.isEmpty {
            // Flow 10 › A3 · Quotes · none yet
            EmptyStateView(icon: "qs.quote", title: "No quotes yet",
                           message: "When a line stays with you, save it here with a photo of the page.")
        } else {
            ForEach(quotes) { q in
                let isNew = q.date.timeIntervalSinceNow > -15
                VStack(alignment: .leading, spacing: Space.s8) {
                    HStack(alignment: .top, spacing: Space.s8) {
                        Image("qs.quote").resizable().frame(width: Size.iconS, height: Size.iconS)
                            .foregroundStyle(theme.palette.accentInk).padding(.top, Space.s2).accessibilityHidden(true)
                        if let ink = q.drawing {
                            HandwrittenNoteView(data: ink, label: String(localized: "Handwritten quote: \(q.text)"))
                        } else {
                            Text("“\(q.text)”")
                                .font(theme.headline(15, relativeTo: .body))
                                .foregroundStyle(theme.palette.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        itemMenu(edit: { editingQuote = q }, delete: { deletingQuote = q }, kind: String(localized: "quote"))
                    }
                    Text([quoteMeta(q), isNew ? String(localized: "new") : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(theme.palette.ink2)
                }
                .padding(Space.s16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(isNew ? theme.palette.soft2 : theme.palette.surface,
                            in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous)
                    .strokeBorder(theme.palette.line, lineWidth: Size.stroke))
                .accessibilityElement(children: .contain)
                .contextMenu {
                    Button("Edit quote") { editingQuote = q }
                    Button("Delete quote", role: .destructive) { deletingQuote = q }
                }
                .gentleAppear()
            }
        }
        if !pinActions { addQuoteButton }
    }

    /// ••• on a note or quote: Edit · Delete (always visible, not only on touch and hold).
    private func itemMenu(edit: @escaping () -> Void, delete: @escaping () -> Void, kind: String) -> some View {
        Menu {
            Button(action: edit) { Label("Edit", image: "qs.pencil") }
            Button(role: .destructive, action: delete) { Label("Delete", image: "qs.trash") }
        } label: {
            Image("qs.more").resizable().frame(width: Size.iconM, height: Size.iconM)
                .foregroundStyle(theme.palette.ink2)
                .frame(width: Size.touchIos, height: Size.touchIos)
                .contentShape(Rectangle())
        }
        .padding(.top, -Space.s12).padding(.trailing, -Space.s12)
        .accessibilityLabel(Text("More for this \(kind)"))
    }

    private var addQuoteButton: some View {
        Button { addingQuote = true } label: {
            Label { Text("Add a quote") } icon: { Image("qs.quote").resizable().frame(width: Size.iconM, height: Size.iconM) }
        }
        .buttonStyle(QsButtonStyle(priority: .primary))
    }

    // MARK: Notes tab

    @ViewBuilder private var notesTab: some View {
        // Flow 6 › Margin notes: Pencil on a photo of the page, plus a margin to write in (iPhone Duo).
        if duo.mode != .phone {
            // Plus (7 Dec 2026): margin notes come with Plus and the free week; typed and handwritten notes stay free.
            Button { if plus.isUnlocked { marginNotes = true } else { plus.showPaywall = true } } label: {
                Label { Text("Margin notes with Pencil") } icon: { Image("qs.pencil").resizable().frame(width: Size.iconM, height: Size.iconM) }
            }
            .buttonStyle(QsButtonStyle(priority: .secondary))
            .accessibilityHint(plus.isUnlocked ? "" : "Part of Plus")
        }
        if notes.isEmpty {
            EmptyStateView(icon: "qs.quote", title: "No notes yet",
                           message: duo.mode != .phone
                               ? "Write a thought with Pencil or type it. Notes stay with this book."
                               : "Jot down a thought about this book. Notes stay with it.")
        } else {
            ForEach(notes) { n in
                VStack(alignment: .leading, spacing: Space.s8) {
                    HStack(alignment: .top, spacing: Space.s8) {
                        if let ink = n.noteDrawing {
                            HandwrittenNoteView(data: ink)
                        } else {
                            Text(n.note ?? "").font(.body).foregroundStyle(theme.palette.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        itemMenu(edit: { editingNote = n }, delete: { deletingNote = n }, kind: String(localized: "note"))
                    }
                    Text("p. \(n.toPage) · \(n.date.formatted(.dateTime.day().month(.wide)))" + (n.noteDrawing != nil ? " · " + String(localized: "handwritten") : ""))
                        .font(.footnote).foregroundStyle(theme.palette.ink2)
                }
                .padding(Space.s16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous)
                    .strokeBorder(theme.palette.line, lineWidth: Size.stroke))
                .accessibilityElement(children: .contain)
                .accessibilityValue(Text("Page \(n.toPage)"))
                .contextMenu {
                    Button("Edit note") { editingNote = n }
                    Button("Delete note", role: .destructive) { deletingNote = n }
                }
                .gentleAppear()
            }
        }
        if !pinActions { addNoteButton }
    }

    private var addNoteButton: some View {
        Button { addingNote = true } label: {
            Label { Text("Add a note") } icon: { Image("qs.pencil").resizable().frame(width: Size.iconM, height: Size.iconM) }
        }
        .buttonStyle(QsButtonStyle(priority: .primary))
    }

    private var infoCard: some View {
        QsListCard {
            if let started = book.startedDateIfKnown {
                QsListRow(icon: "qs.calendar", title: "Started",
                          subtitle: LocalizedStringKey(started.formatted(.dateTime.day().month(.wide))))
            }
            if book.status == .read, let finished = book.dateFinished {
                QsListRow(icon: "qs.check", title: "Finished", subtitle: LocalizedStringKey(finishedLine(finished)))
            }
            if !book.previousReads.isEmpty {
                QsListRow(icon: "qs.refresh", title: "Read before", subtitle: LocalizedStringKey(Self.readBeforeLine(book.previousReads)))
            }
            QsListRow(icon: "qs.tag", title: "Moods",
                      subtitle: LocalizedStringKey(book.moods.isEmpty ? String(localized: "Add how it felt") : book.moods.joined(separator: " · "))) {
                editingMoods = true
            }
            // The reader's own shelves (Favourites, Book club…), next to the status shelf.
            QsListRow(icon: "qs.bookmark", title: "Shelves",
                      subtitle: LocalizedStringKey(book.shelves.isEmpty ? String(localized: "Add to a shelf") : book.shelves.joined(separator: " · "))) {
                editingShelves = true
            }
            if let series = SeriesGuide.label(book) {
                // Tap for every book in the series, in order.
                QsListRow(icon: "qs.library", title: "Series", subtitle: LocalizedStringKey(series)) {
                    if let id = book.seriesID, let name = book.seriesName {
                        openSeries = WorkIndex.Series(id: id, name: name, number: book.seriesNumber)
                    }
                }
            }
            if let next = seriesNext, book.status != .toRead {
                QsListRow(icon: "qs.bookmark", title: "Next in the series",
                          subtitle: LocalizedStringKey("\(next.title) · " + String(localized: "Book \(next.number.formatted())")),
                          value: next.onShelf != nil ? String(localized: "On Want to read") : String(localized: "Add")) {
                    if let mine = next.onShelf { openNext = mine } else { addNext(next) }
                }
            }
            QsListRow(icon: "qs.link", title: "Source", subtitle: LocalizedStringKey(book.sourceLabel))
        }
        .task(id: "\(book.seriesID ?? "")-\(library.count)") {
            guard let id = book.seriesID else { return }
            await SeriesCache.ensure([id])
            seriesNext = SeriesGuide.next(after: book, in: library)
        }
    }

    /// "Next in the series" → Want to read (never started for the reader), with its cover and details.
    private func addNext(_ next: SeriesGuide.Next) {
        Task {
            let match = await BookSearch.search("\(next.title) \(next.author)").first { WorkIndex.key($0.title).hasPrefix(WorkIndex.key(next.title).prefix(10)) }
            BookAdder.add(title: next.title, author: next.author, isbn: match?.isbn, pageCount: match?.pageCount, status: .toRead,
                          photo: nil, coverURL: match?.coverURL, context: context, notifications: notifications)
        }
    }

    /// "1 time · March 2025" / "2 times · 2023, March 2025" (unknown dates are left out).
    static func readBeforeLine(_ reads: [Date]) -> String {
        let known = reads.filter { $0.timeIntervalSince1970 > 0 }.map { $0.formatted(.dateTime.month(.wide).year()) }
        let count = reads.count == 1 ? String(localized: "1 time") : String(localized: "\(reads.count) times")
        return known.isEmpty ? count : count + " · " + known.joined(separator: ", ")
    }

    private func finishedLine(_ date: Date) -> String {
        var line = date.formatted(.dateTime.day().month(.wide).year())
        if let stars = book.stars ?? book.rating.map(Double.init) { line += " · ★ \(stars.formatted())" }
        return line
    }

    private func card<C: View>(spacing: CGFloat, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: spacing) { content() }
            .padding(Space.s16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous)
                .strokeBorder(theme.palette.line, lineWidth: Size.stroke))
    }

    // MARK: Actions

    private func move(to status: ReadingStatus) {
        let undo = book.move(to: status)
        try? context.save()
        notifications.show(String(localized: "Moved to \(status.shelfName)"),
                           message: String(localized: "You can move it back any time."),
                           kind: .info, actionTitle: String(localized: "Undo")) { [context] in
            undo()
            try? context.save()
        }
    }

    private func remove() {
        context.delete(book)
        try? context.save()
        onRemoved()
        if showsBack { dismiss() }
    }
}

// MARK: - Move to shelf (Flow 7 › Step 3)

struct MoveToShelfSheet: View {
    let book: Book
    let onRemove: () -> Void
    /// "Finished" chosen: the caller opens the Finished moment instead of moving silently.
    var onFinish: (() -> Void)? = nil
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @State private var height: CGFloat = 420

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s12) {
            Text("Move to shelf")
                .font(theme.headline(22, relativeTo: .title2))
                .foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            group {
                ForEach(Array(ReadingStatus.shelves.enumerated()), id: \.element) { index, status in
                    if index > 0 { theme.palette.line.frame(height: 0.75) }
                    row(icon: status.icon, title: status.bookLabel, tint: theme.palette.ink,
                        tile: theme.palette.soft2, iconTint: theme.palette.accentInk,
                        selected: book.status == status) { choose(status) }
                }
            }
            group {
                row(icon: "qs.trash", title: String(localized: "Remove from library"), tint: theme.palette.error,
                    tile: theme.palette.errorSoft, iconTint: theme.palette.error, selected: false) {
                    dismiss()
                    onRemove()
                }
            }
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s24)
        .padding(.bottom, QsLayout.actionsAboveBottomLine)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(theme.palette.surface.ignoresSafeArea())
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(theme.radii.sheet)
    }

    private func group<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.card - 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radii.card - 4, style: .continuous)
                .strokeBorder(theme.palette.line, lineWidth: 0.75))
    }

    private func row(icon: String, title: String, tint: Color, tile: Color, iconTint: Color,
                     selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                Image(icon)
                    .resizable()
                    .frame(width: Size.iconM, height: Size.iconM)
                    .foregroundStyle(iconTint)
                    .frame(width: Space.s32, height: Space.s32)
                    .background(tile, in: RoundedRectangle(cornerRadius: theme.radii.inner + 2, style: .continuous))
                    .accessibilityHidden(true)
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(tint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image("qs.check")
                        .resizable()
                        .frame(width: Size.iconM + 2, height: Size.iconM + 2)
                        .foregroundStyle(theme.palette.accentInk)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Space.s16)
            .padding(.vertical, Space.s12)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func choose(_ status: ReadingStatus) {
        guard status != book.status else { dismiss(); return }
        if status == .read, let onFinish { onFinish(); dismiss(); return }
        let undo = book.move(to: status)
        try? context.save()
        dismiss()
        // Flow 7 › Step 4 · Moved
        notifications.show(String(localized: "Moved to \(status.shelfName)"),
                           message: String(localized: "You can move it back any time."),
                           kind: .info, actionTitle: String(localized: "Undo")) { [context] in
            undo()
            try? context.save()
        }
    }
}

// MARK: - Moods

private struct MoodsSheet: View {
    let book: Book
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var moods: Set<String> = []
    @State private var stars: Double?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s20) {
                Text(book.title)
                    .font(theme.headline(22, relativeTo: .title2))
                    .foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                FeelingsEditor(stars: $stars, moods: $moods, extra: book.moods, showsRating: book.status == .read)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s24)
            .padding(.bottom, Space.s16)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Save") {
                book.moods = (Feelings.suggested + Feelings.custom + book.moods).filter(moods.contains).uniqued()
                if book.status == .read { book.stars = stars; book.rating = stars.map { Int($0.rounded()) } }
                try? context.save()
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
        .onAppear { moods = Set(book.moods); stars = book.stars }
    }
}

// MARK: - Shelf moves

extension Book {
    /// Moves the book to a shelf and returns a closure that puts everything back (for Undo).
    func move(to newStatus: ReadingStatus) -> () -> Void {
        let previous = (status, dateFinished, currentPage, lastUpdated)
        let wasUnsorted = status == .unsorted
        status = newStatus
        lastUpdated = .now
        switch newStatus {
        case .read:
            // A scanned book read long ago: no made-up "Finished today".
            if !wasUnsorted { dateFinished = dateFinished ?? .now }
            if let pageCount { currentPage = pageCount }
        case .reading, .toRead, .stopped, .unsorted:
            break
        }
        return { [weak self] in
            guard let self else { return }
            (self.status, self.dateFinished, self.currentPage, self.lastUpdated) = previous
        }
    }
}

/// What opens on its own page when the Duo is open like a book.
enum DuoEditor: Identifiable { case note, quote; var id: Self { self } }

/// iPhone Duo open like a book: the writing field on one page, the book's page on the other, so the
/// reader can look at their notes and quotes while writing. Right-handed: field on the left page, book
/// on the right; Reading hand › Left swaps them (Profile & Settings).
struct DuoEditorSplit: View {
    let book: Book
    let editor: DuoEditor
    @Environment(\.theme) private var theme
    @Environment(\.duoLayout) private var duo
    @AppStorage(ProfileKeys.leftHanded) private var leftHanded = false

    var body: some View {
        HStack(spacing: duo.fold.width) {
            if leftHanded {
                bookPage.frame(width: duo.fold.minX)
                field
            } else {
                field.frame(width: duo.fold.minX)
                bookPage
            }
        }
        .background(theme.backdrop.ignoresSafeArea())
    }

    private var field: some View {
        Group {
            switch editor {
            case .note: NoteComposer(book: book)
            case .quote: QuoteFlow(book: book, source: .typed).padding(.top, Space.s16)
            }
        }
        .background(theme.palette.surface)
        .clipShape(RoundedRectangle(cornerRadius: Space.s20, style: .continuous))
        .shadow(color: theme.palette.scrim.opacity(0.08), radius: 12, x: leftHanded ? -2 : 2, y: 0)
        .transition(.move(edge: leftHanded ? .trailing : .leading))
    }

    private var bookPage: some View {
        NavigationStack { BookDetailView(book: book, showsBack: false) }
            .allowsHitTesting(true)
    }
}
