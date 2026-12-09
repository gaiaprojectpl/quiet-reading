import SwiftUI
import SwiftData
import PhotosUI
import Vision
import FoundationModels

/// Add › Scan a bookshelf (Kaja, 30 Nov): one photo of a shelf → the titles on the spines are read on the
/// phone (nothing uploaded) → each one is checked in the catalogue → the reader reviews the list (Edit,
/// Remove) → "Add all" puts them in Library › All as "Not sorted yet", ready to be moved to a shelf.
struct ShelfScanFlow: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @Environment(WidgetRouter.self) private var router
    @Query private var shelf: [Book]

    enum Step: Equatable { case start, reading, review }
    @State private var step: Step = .start
    @State private var photo: UIImage?
    @State private var found: [ShelfReader.Found] = []
    @State private var progress = (done: 0, total: 0)
    @State private var takingPhoto = false
    @State private var picking = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var editing: ShelfReader.Found?

    private var owned: Set<String> { Set(shelf.map { ExploreAdder.key(title: $0.title, author: $0.author) }) }
    private func isOwned(_ f: ShelfReader.Found) -> Bool { owned.contains(ExploreAdder.key(title: f.title, author: f.author)) }
    private var toAdd: [ShelfReader.Found] { found.filter { !isOwned($0) } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                QsBackButton(title: "Cancel") { dismiss() }
                Spacer()
            }
            .padding(.horizontal, Space.s12)
            switch step {
            case .start: start
            case .reading: reading
            case .review: review
            }
        }
        .background(theme.backdrop.ignoresSafeArea())
        .fullScreenCover(isPresented: $takingPhoto) {
            CameraCapture(front: false) { image in read(image) }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $picking, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { read(image) }
                pickedItem = nil
            }
        }
        .sheet(item: $editing) { f in
            ShelfEditSheet(found: f) { updated in
                if let i = found.firstIndex(where: { $0.id == f.id }) { found[i] = updated }
            }
        }
        .gentleAnimation(step)
        #if DEBUG
        // Test builds: `-qsShelfSample /path/to/photo.jpg` reads that photo straight away.
        .task {
            if let path = UserDefaults.standard.string(forKey: "qsShelfSample"), let image = UIImage(contentsOfFile: path) { read(image) }
        }
        #endif
    }

    // MARK: Start

    private var start: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Scan a bookshelf")
                .font(theme.headline(28, relativeTo: .title)).foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Take one photo of your shelf. The titles on the spines are read on your phone, and you check the list before anything is added.")
                .font(.body).foregroundStyle(theme.palette.ink2)
            QsListCard {
                tip("qs.sun", "Good light, no glare on the spines")
                tip("qs.library", "One shelf at a time, about 10 to 20 books")
                tip("qs.camera", "Hold the phone straight, spines filling the photo")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s8)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Space.s12) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button("Take a photo") { takingPhoto = true }.buttonStyle(QsButtonStyle(priority: .primary))
                }
                Button("Choose from Photos") { picking = true }
                    .buttonStyle(QsButtonStyle(priority: UIImagePickerController.isSourceTypeAvailable(.camera) ? .outline : .primary))
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, QsLayout.actionsAboveBottomLine)
        }
    }

    private func tip(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: Space.s12) {
            Image(icon).resizable().frame(width: Size.iconM, height: Size.iconM).foregroundStyle(theme.palette.accentInk)
                .accessibilityHidden(true)
            Text(text).font(.subheadline).foregroundStyle(theme.palette.ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.s16).padding(.vertical, Space.s12)
        .frame(minHeight: Size.touchIos)
    }

    // MARK: Reading

    private var reading: some View {
        VStack(spacing: Space.s16) {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit()
                    .frame(maxHeight: 280)
                    .clipShape(RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
                    .opacity(0.7)
                    .accessibilityHidden(true)
            }
            ProgressView().tint(theme.palette.accent)
            Text(progress.total == 0 ? String(localized: "Reading the spines…")
                 : String(localized: "Checking titles in the catalogue… \(progress.done) of \(progress.total)"))
                .font(.subheadline).foregroundStyle(theme.palette.ink2)
            if !toAdd.isEmpty {
                Text(toAdd.count == 1 ? String(localized: "1 new book found so far") : String(localized: "\(toAdd.count) new books found so far"))
                    .font(.footnote.weight(.medium)).foregroundStyle(theme.palette.accentInk)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s24)
        .accessibilityElement(children: .combine)
    }

    // MARK: Review

    @ViewBuilder private var review: some View {
        if found.isEmpty {
            VStack(spacing: Space.s16) {
                EmptyStateView(icon: "qs.library", title: "No titles found",
                               message: "The spines were hard to read. Try a closer photo with good light, or add the books with Search.")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.s20)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Try another photo") { step = .start }.buttonStyle(QsButtonStyle(priority: .primary))
                    .padding(.horizontal, Space.s20).padding(.bottom, QsLayout.actionsAboveBottomLine)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s8) {
                    Text(found.count == 1 ? String(localized: "We found 1 book") : String(localized: "We found \(found.count) books"))
                        .font(theme.headline(28, relativeTo: .title)).foregroundStyle(theme.palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Check them before adding. Edit a title that isn’t quite right, or remove one that isn’t yours.")
                        .font(.subheadline).foregroundStyle(theme.palette.ink2)
                        .padding(.bottom, Space.s8)
                    ForEach(found) { f in row(f) }
                    Text("Missing a book? Add it later with Search.")
                        .font(.footnote).foregroundStyle(theme.palette.ink2)
                        .padding(.top, Space.s8)
                }
                .padding(.horizontal, Space.s20)
                .padding(.bottom, Space.s24)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: Space.s8) {
                    Button(toAdd.count == 1 ? String(localized: "Add 1 book") : String(localized: "Add all \(toAdd.count) books")) { addAll() }
                        .buttonStyle(QsButtonStyle(priority: .primary))
                        .disabled(toAdd.isEmpty)
                    Button("Scan another shelf") { found = []; step = .start }
                        .buttonStyle(QsButtonStyle(priority: .text))
                }
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s8)
                .padding(.bottom, QsLayout.actionsAboveBottomLine)
                .background(theme.palette.bgEnd)
            }
        }
    }

    private func row(_ f: ShelfReader.Found) -> some View {
        HStack(spacing: Space.s12) {
            RemoteCover(url: f.coverURL, title: f.title, width: Space.s40)
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(f.title).font(theme.headline(17, relativeTo: .body)).foregroundStyle(theme.palette.ink).lineLimit(2)
                Text(f.author.isEmpty ? String(localized: "Author unknown") : f.author)
                    .font(.footnote).foregroundStyle(theme.palette.ink2).lineLimit(1)
                if isOwned(f) {
                    Text("Already in your library").font(.caption.weight(.medium)).foregroundStyle(theme.palette.accentInk)
                }
            }
            Spacer(minLength: 0)
            Menu {
                Button { editing = f } label: { Label("Edit", image: "qs.pencil") }
                Button(role: .destructive) { withAnimation(.easeOut(duration: Motion.base)) { found.removeAll { $0.id == f.id } } } label: {
                    Label("Remove", image: "qs.trash")
                }
            } label: {
                Image("qs.more").resizable().frame(width: Size.iconM, height: Size.iconM)
                    .foregroundStyle(theme.palette.ink2)
                    .frame(width: Size.touchIos, height: Size.touchIos)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Edit or remove \(f.title)")
        }
        .padding(.vertical, Space.s8)
        .opacity(isOwned(f) ? 0.6 : 1)
        .accessibilityElement(children: .contain)
    }

    // MARK: Actions

    private func read(_ image: UIImage) {
        photo = image
        found = []
        progress = (0, 0)
        step = .reading
        Task {
            let candidates = await ShelfReader.candidates(in: image)
            progress = (0, candidates.count)
            for await f in ShelfReader.match(candidates) {
                if let f {
                    // The same book twice: keep the plainer title ("Little Women", not "Little Women, By Louisa May Alcott").
                    if let i = found.firstIndex(where: { ShelfReader.same($0, f) }) {
                        if f.title.count < found[i].title.count && ExploreAdder.key(title: f.title, author: "") != ExploreAdder.key(title: found[i].title, author: "") { found[i] = f }
                    } else { found.append(f) }
                }
                progress.done += 1
            }
            #if DEBUG
            print("Shelf scan lines: " + candidates.map(\.text).joined(separator: " ¦ "))
            print("Shelf scan: \(candidates.count) lines → " + found.map { "\($0.title) / \($0.author)" }.joined(separator: " | "))
            if UserDefaults.standard.bool(forKey: "qsShelfAddAll") { step = .review; addAll(); return }
            #endif
            step = .review
        }
    }

    private func addAll() {
        let adding = toAdd
        var added: [Book] = []
        for f in adding {
            let book = Book(title: f.title, author: f.author, isbn: f.isbn, pageCount: f.pages, status: .unsorted, source: .manual)
            context.insert(book)
            added.append(book)
        }
        try? context.save()
        notifications.show(adding.count == 1 ? String(localized: "1 book added") : String(localized: "\(adding.count) books added"),
                           message: String(localized: "They’re in Library › All, marked Not sorted yet."),
                           actionTitle: String(localized: "Undo")) { [context] in
            for b in added { context.delete(b) }
            try? context.save()
        }
        // Covers arrive in the background: the one shown in the list (the English edition) first,
        // since the ISBN can belong to another language's edition.
        for (b, f) in zip(added, adding) {
            Task {
                var data: Data? = nil
                if let url = f.coverURL { data = await BookSearch.download(url) }
                if data == nil { data = await BookSearch.coverData(isbn: f.isbn, fallbackURL: f.coverURL) }
                if let data {
                    b.coverData = data
                    try? context.save()
                }
            }
        }
        router.openLibraryAll = true
        dismiss()
    }
}

/// Edit a title or author the scan got wrong; the catalogue is checked again for the cover.
private struct ShelfEditSheet: View {
    let found: ShelfReader.Found
    let onSave: (ShelfReader.Found) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var author = ""
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Edit book").font(theme.headline(22, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            QsLabeled("Title") { field("Title", $title) }
            QsLabeled("Author") { field("Author", $author) }
            Spacer(minLength: 0)
            Button(saving ? String(localized: "Checking…") : String(localized: "Save")) {
                saving = true
                Task {
                    let t = title.trimmingCharacters(in: .whitespaces), a = author.trimmingCharacters(in: .whitespaces)
                    if let b = await ExploreCatalog.find(title: t, author: a) {
                        onSave(.init(title: b.title, author: b.author, isbn: b.isbn, pages: b.pages, coverURL: b.largeCoverURL ?? b.coverURL))
                    } else {
                        onSave(.init(title: t, author: a, isbn: nil, pages: nil, coverURL: nil))
                    }
                    dismiss()
                }
            }
            .buttonStyle(QsButtonStyle(priority: .primary))
            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || saving)
            .padding(.bottom, QsLayout.actionsAboveBottomLine)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s24)
        .background(theme.backdrop.ignoresSafeArea())
        .presentationDetents([.medium])
        .onAppear { title = found.title; author = found.author }
    }

    private func field(_ prompt: LocalizedStringKey, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .padding(.horizontal, Space.s12)
            .frame(minHeight: Size.field)
            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous).strokeBorder(theme.palette.lineStrong, lineWidth: Size.stroke))
    }
}

/// Reads spine text on the phone (Vision) and turns it into real books (Open Library).
/// v2 (Kaja, 30 Nov: "it doesn't work well"): the photo is also read in narrower slices so small spine
/// text is bigger, words on the same spine are joined into one line, small reading slips are tolerated,
/// and on phones with Apple Intelligence the on-device model names the books the spine words belong to
/// (every name is still checked in the catalogue, so nothing is invented).
nonisolated enum ShelfReader {
    struct Found: Identifiable, Hashable, Sendable {
        var id = UUID()
        var title: String
        var author: String
        var isbn: String?
        var pages: Int?
        var coverURL: URL?
    }

    /// One thing to look up: a line of spine text, or a "Title by Author" named by the on-device model.
    struct Candidate: Hashable, Sendable {
        let text: String
        let named: (title: String, author: String)?
        static func == (a: Candidate, b: Candidate) -> Bool { a.text == b.text }
        func hash(into h: inout Hasher) { h.combine(text) }
    }

    private struct Line { let text: String; let box: CGRect }

    static func candidates(in image: UIImage) async -> [Candidate] {
        guard let cg = upright(image) else { return [] }
        var lines: [String] = []
        // Whole photo three ways (spines are usually turned sideways), then narrower slices turned sideways.
        for orientation in [CGImagePropertyOrientation.up, .left, .right] {
            lines += spines(await recognise(cg, orientation: orientation), sideways: orientation != .up)
        }
        for strip in strips(of: cg) {
            for orientation in [CGImagePropertyOrientation.left, .right] {
                lines += spines(await recognise(strip, orientation: orientation), sideways: true)
            }
        }
        let cleaned = clean(lines)
        var out: [Candidate] = []
        // Apple Intelligence first: it's good at turning broken spine words into real books.
        for guess in await guesses(from: cleaned) {
            out.append(Candidate(text: "\(guess.title) \(guess.author)", named: guess))
        }
        out += cleaned.map { Candidate(text: $0, named: nil) }
        var seen = Set<String>()
        return out.filter { seen.insert($0.text.lowercased()).inserted }.prefix(120).map { $0 }
    }

    /// Words on the same spine, joined in reading order. Sideways, a spine is a row: boxes that share
    /// most of their height belong together. Single lines are kept too.
    private static func spines(_ lines: [Line], sideways: Bool) -> [String] {
        var out = lines.map(\.text)
        guard sideways else { return out }
        var rows: [[Line]] = []
        for line in lines.sorted(by: { $0.box.midY > $1.box.midY }) {
            if let i = rows.firstIndex(where: { row in
                let r = row[0].box
                let overlap = min(r.maxY, line.box.maxY) - max(r.minY, line.box.minY)
                return overlap > 0.5 * min(r.height, line.box.height)
            }) { rows[i].append(line) } else { rows.append([line]) }
        }
        // Join only pieces that sit close together along the spine (a row across the photo can hold
        // several spines on different shelves).
        for row in rows where row.count > 1 {
            var piece: [Line] = []
            for line in row.sorted(by: { $0.box.minX < $1.box.minX }) {
                if let last = piece.last, line.box.minX - last.box.maxX > 3 * max(last.box.height, line.box.height) {
                    if piece.count > 1 { out.append(piece.map(\.text).joined(separator: " ")) }
                    piece = []
                }
                piece.append(line)
            }
            if piece.count > 1 { out.append(piece.map(\.text).joined(separator: " ")) }
        }
        // Two-line titles on one spine ("CZŁOWIEK NA" over "KSIĘŻYCU"): neighbouring lines, close together,
        // sharing most of their length.
        let sorted = lines.sorted { $0.box.midY > $1.box.midY }
        for (i, a) in sorted.enumerated() {
            for b in sorted.dropFirst(i + 1) {
                let gap = a.box.minY - b.box.maxY
                let overlap = min(a.box.maxX, b.box.maxX) - max(a.box.minX, b.box.minX)
                if gap >= -0.002 && gap < 1.5 * max(a.box.height, b.box.height) && overlap > 0 {
                    out.append(a.text + " " + b.text)
                }
            }
        }
        return out
    }

    private static func clean(_ lines: [String]) -> [String] {
        let noise: Set<String> = ["penguin", "vintage", "harper", "picador", "faber", "bloomsbury", "random house", "classics", "orion",
                                  "hodder", "macmillan", "scribner", "anchor", "bantam", "tor", "orbit", "virago", "oxford", "everyman",
                                  "puffin", "penguin books", "vintage classics", "penguin classics", "a novel", "novel"]
        var seen = Set<String>()
        return lines.compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let letters = line.filter(\.isLetter).count
            guard letters >= 4, letters * 2 >= line.count else { return nil }
            if noise.contains(line.lowercased()) { return nil }
            return seen.insert(line.lowercased().filter(\.isLetter)).inserted ? line : nil
        }
        .prefix(120).map { $0 }
    }

    /// Apple Intelligence (on the phone): which real books do these spine words belong to? nil-safe when unavailable.
    private static func guesses(from lines: [String]) async -> [(title: String, author: String)] {
        guard #available(iOS 26.0, *), !lines.isEmpty, case .available = SystemLanguageModel.default.availability else { return [] }
        let session = LanguageModelSession(instructions: """
        You read text found on the spines of books on a shelf. The text is broken, partly misread and mixed with \
        publisher names. Name the real, published books it most likely shows, as title and author. Only books the \
        text clearly points to; never add books that aren't there.
        """)
        let prompt = "Spine text, one piece per line:\n" + lines.prefix(50).joined(separator: "\n")
        guard let reply = try? await session.respond(to: prompt, generating: SpineBooks.self) else { return [] }
        return reply.content.books.map { ($0.title, $0.author) }.filter { !$0.0.isEmpty }
    }

    /// Each candidate checked in the catalogues, a few at a time; nil when it isn't a book.
    /// 1. Open Library. 2. Lines Open Library didn't know: the Polish National Library (data.bn.org.pl, free,
    /// no key; many European books Open Library lacks). 3. Author first: a name seen on the spines
    /// ("JADOWSKA") brings that author's books, matched to the spine words.
    static func match(_ candidates: [Candidate]) -> AsyncStream<Found?> {
        AsyncStream { continuation in
            Task {
                let unmatched = Unmatched()
                await withTaskGroup(of: Found?.self) { group in
                    var next = 0
                    func add() {
                        guard next < candidates.count else { return }
                        let c = candidates[next]; next += 1
                        group.addTask {
                            let f: Found?
                            if let n = c.named { f = await named(n.title, n.author, spine: c.text) } else { f = await book(for: c.text) }
                            if f == nil && c.named == nil { await unmatched.add(c.text) }
                            return f
                        }
                    }
                    for _ in 0..<4 { add() }   // Open Library is slow when busy: four at a time
                    for await result in group { continuation.yield(result); add() }
                }
                var lines = await unmatched.lines
                let all = candidates.filter { $0.named == nil }.map(\.text)
                // 2. Google Books (with our key): the widest catalogue for European books and guides.
                //    Longest lines first, at most 40 (the key's free allowance is shared by every reader).
                if GoogleBooksKey.value != nil {
                    var seen = Set<String>()
                    let tryGoogle = lines.filter { significant($0).count >= 1 && $0.count >= 6 && seen.insert($0.lowercased()).inserted }
                        .sorted { $0.count > $1.count }.prefix(40)
                    var stillUnmatched = Set(lines)
                    await withTaskGroup(of: (String, Found?).self) { group in
                        var queue = Array(tryGoogle)
                        func add() { guard !queue.isEmpty else { return }; let l = queue.removeFirst(); group.addTask { (l, await googleBook(for: l)) } }
                        for _ in 0..<4 { add() }
                        for await (line, f) in group {
                            if let f { stillUnmatched.remove(line); continuation.yield(f) }
                            add()
                        }
                    }
                    lines = lines.filter(stillUnmatched.contains)
                }
                // 3. The Polish National Library, and author first.
                for await f in NationalLibrary.match(lines, allText: all) { continuation.yield(f) }
                continuation.finish()
            }
        }
    }

    private actor Unmatched {
        var lines: [String] = []
        func add(_ s: String) { lines.append(s) }
    }

    /// A book the on-device model named: kept only when the catalogue has it under that title.
    private static func named(_ title: String, _ author: String, spine: String) async -> Found? {
        guard let b = await ExploreCatalog.find(title: title, author: author),
              !BookSearch.isStudyGuide(title: b.title, author: b.author) else { return nil }
        return found(b, surname: surname(of: b.author))
    }

    /// The same book twice ("Little Women" and "Little Women, By Louisa May Alcott"): same author, one title starts the other.
    static func same(_ a: Found, _ b: Found) -> Bool {
        let ka = ExploreAdder.key(title: a.title, author: a.author), kb = ExploreAdder.key(title: b.title, author: b.author)
        if ka == kb { return true }
        // The same title from two catalogues with different author spellings: one book.
        if NationalLibrary.fold(mainTitle(a.title)).filter(\.isLetter) == NationalLibrary.fold(mainTitle(b.title)).filter(\.isLetter) { return true }
        let ta = a.title.lowercased().filter(\.isLetter), tb = b.title.lowercased().filter(\.isLetter)
        let sameAuthor = ka.split(separator: "|").last == kb.split(separator: "|").last
        return sameAuthor && min(ta.count, tb.count) >= 5 && (ta.hasPrefix(tb) || tb.hasPrefix(ta))
    }

    /// The catalogue book a line of spine text names, when its title words are really there
    /// (a one-letter slip in a long word counts: "PIRANES1", "Remians").
    static func book(for text: String) async -> Found? {
        if let f = await bookExact(text) { return f }
        // Stray letters at the edge of a spine ("MASTER & MARGARITA BNENOV"): try without the last, then the first word.
        let parts = text.split(separator: " ").map(String.init)
        guard parts.count >= 3 else { return nil }
        if let f = await bookExact(parts.dropLast().joined(separator: " ")) { return f }
        return await bookExact(parts.dropFirst().joined(separator: " "))
    }

    private static func bookExact(_ text: String) async -> Found? {
        guard let results = try? await ExploreCatalog.search(text: text, filters: ExploreFilters(language: .any), sort: .bestMatch, limit: 3).books
        else { return nil }
        let words = significant(text)
        func has(_ w: String) -> Bool { words.contains { $0 == w || (w.count >= 5 && close($0, w)) } }
        func exactly(_ w: String) -> Bool { words.contains(w) }
        for b in results where !BookSearch.isStudyGuide(title: b.title, author: b.author) {
            let titleWords = significant(mainTitle(b.title))
            guard !titleWords.isEmpty else { continue }
            let inText = titleWords.filter(has).count
            let sur = surname(of: b.author)
            // An author's name on a spine isn't a biography of them ("J.K. ROWLING" → not "J.K. Rowling" by Marc Shapiro).
            if b.title.range(of: #"^([A-Z]\.\s?){1,3}[A-Z][a-z]+$"#, options: .regularExpression) != nil { continue }
            // A one-word title must be read exactly (no "ASTRONOMYE" → "Asṭronomye").
            if titleWords.count == 1 && !exactly(titleWords[0]) { continue }
            let ok = inText == titleWords.count || (Double(inText) >= Double(titleWords.count) * 0.6 && has(sur))
            if ok && (titleWords.count >= 2 || text.split(separator: " ").count <= 4 || has(sur)) {
                return found(b, surname: sur)
            }
        }
        return nil
    }

    /// Google Books for a line Open Library didn't know; the same rules (every title word on the spine, or most
    /// of them plus the author's surname; one-word titles read exactly; no study guides, no biographies by name).
    static func googleBook(for text: String) async -> Found? {
        let words = significant(text)
        func has(_ w: String) -> Bool { words.contains { $0 == w || (w.count >= 5 && close($0, w)) } }
        for b in await BookSearch.google(text).prefix(5) where !BookSearch.isStudyGuide(title: b.title, author: b.author) {
            let titleWords = significant(mainTitle(b.title))
            // A "person" who is really the book's own title ("Harry Potter" as author) is a bad record.
            if Set(significant(b.author)).isSubset(of: Set(significant(b.title))) { continue }
            guard !titleWords.isEmpty, !b.author.isEmpty else { continue }
            if titleWords.count == 1 && !words.contains(titleWords[0]) { continue }
            if b.title.range(of: #"^([A-Z]\.\s?){1,3}[A-Z][a-z]+$"#, options: .regularExpression) != nil { continue }
            let sur = surname(of: b.author)
            let inText = titleWords.filter(has).count
            let ok = inText == titleWords.count || (Double(inText) >= Double(titleWords.count) * 0.6 && has(sur))
            guard ok, titleWords.count >= 2 || text.split(separator: " ").count <= 4 || has(sur) else { continue }
            return Found(title: mainTitle(b.title), author: b.author.components(separatedBy: ", ").first ?? b.author,
                         isbn: b.isbn, pages: b.pageCount, coverURL: b.coverURL)
        }
        return nil
    }

    /// The words that matter on a spine: "Murdle: Volume 1 (Murdle, 1)" → "Murdle".
    static func mainTitle(_ t: String) -> String {
        var s = t.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        if let colon = s.range(of: ":") , s.distance(from: s.startIndex, to: colon.lowerBound) >= 3 { s = String(s[..<colon.lowerBound]) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func found(_ b: ExploreBook, surname: String) -> Found {
        // Catalogue titles sometimes carry the author: "Little Women, By Louisa May Alcott".
        var title = b.title
        if let r = title.range(of: #",?\s+by\s+.+$"#, options: [.regularExpression, .caseInsensitive]),
           title[r].lowercased().contains(surname) { title = String(title[..<r.lowerBound]) }
        // …and series notes: "Thursday Murder Club : (the Thursday Murder Club 1)".
        title = title.replacingOccurrences(of: #"\s*[:;]?\s*\([^)]*\)\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ":;")))
        // The writer, not the translator: "Markus Zusak, Alexandra Ernst" → "Markus Zusak".
        let author = b.author.components(separatedBy: ", ").first ?? b.author
        return Found(title: title, author: author, isbn: b.isbn, pages: b.pages, coverURL: b.largeCoverURL ?? b.coverURL)
    }

    private static func surname(of author: String) -> String {
        author.components(separatedBy: ",").first?.split(separator: " ").last.map { $0.lowercased() } ?? ""
    }

    /// At most one letter different (OCR slips).
    private static func close(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        guard abs(x.count - y.count) <= 1 else { return false }
        var prev = Array(0...y.count)
        for i in 1...max(x.count, 1) where !x.isEmpty {
            var cur = [i] + Array(repeating: 0, count: y.count)
            for j in 1...max(y.count, 1) where !y.isEmpty {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            prev = cur
        }
        return prev[y.count] <= 1
    }

    private static func significant(_ s: String) -> [String] {
        let stop: Set<String> = ["the", "a", "an", "and", "of", "in", "on", "to", "for", "at", "by", "with"]
        return s.lowercased().replacingOccurrences(of: "&", with: " and ")
            .components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
            .filter { $0.count >= 2 && !stop.contains($0) }
    }

    private static func recognise(_ cg: CGImage, orientation: CGImagePropertyOrientation) async -> [Line] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let obs = (request.results as? [VNRecognizedTextObservation]) ?? []
                continuation.resume(returning: obs.compactMap { o in
                    guard let c = o.topCandidates(1).first, c.confidence >= 0.3 else { return nil }
                    return Line(text: c.string, box: o.boundingBox)
                })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.minimumTextHeight = 0.01
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
            do { try handler.perform([request]) } catch { continuation.resume(returning: []) }
        }
    }

    /// Three overlapping vertical slices: fewer spines each, so their letters are bigger for Vision.
    private static func strips(of cg: CGImage) -> [CGImage] {
        guard cg.width >= 900 else { return [] }
        let w = cg.width, h = cg.height, n = 3
        let stripW = Int(Double(w) / Double(n) * 1.3)
        return (0..<n).compactMap { i in
            let x = max(0, min(w - stripW, Int(Double(w) / Double(n) * Double(i)) - stripW / 10))
            return cg.cropping(to: CGRect(x: x, y: 0, width: stripW, height: h))
        }
    }

    /// The photo drawn the right way up (camera photos carry their rotation separately), at most 4000 px.
    private static func upright(_ image: UIImage) -> CGImage? {
        let scale = min(1, 4000 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}

/// The Polish National Library catalogue (data.bn.org.pl): free, no key, strong on Polish and other
/// European editions. Used for spine text Open Library doesn't know.
nonisolated enum NationalLibrary {
    struct Record: Sendable { let title: String; let author: String; let isbn: String? }

    static func match(_ lines: [String], allText: [String]) -> AsyncStream<ShelfReader.Found?> {
        AsyncStream { continuation in
            Task {
                let spineWords = Set(allText.flatMap(words))
                let names = Array(authors(in: allText).prefix(8))
                let shelfLetters = allText.map { fold($0).filter(\.isLetter) }.joined(separator: " ")
                // Lines worth a title search: at least two real words.
                // Longest lines first: they say the most.
                var seenLines = Set<String>()
                let titled = lines.filter { words($0).count >= 2 && seenLines.insert(words($0).joined(separator: " ")).inserted }
                    .sorted { words($0).count > words($1).count }.prefix(80)
                #if DEBUG
                print("Shelf scan library: \(lines.count) unmatched, \(titled.count) to search, authors: \(authors(in: allText).prefix(8))")
                #endif
                await withTaskGroup(of: ShelfReader.Found?.self) { group in
                    var queue = Array(titled)
                    func add() {
                        guard !queue.isEmpty else { return }
                        let line = queue.removeFirst()
                        group.addTask { await byTitle(line, spineWords: spineWords, names: names, shelfLetters: shelfLetters) }
                    }
                    for _ in 0..<4 { add() }
                    for await f in group { continuation.yield(f); add() }
                }
                // Author first: names on two or more spines, or "First Last" lines.
                for surname in names {
                    for f in await byAuthor(surname, lines: allText) { continuation.yield(f) }
                }
                continuation.finish()
            }
        }
    }

    /// Lower case, no accents ("Księżycu" → "ksiezycu", "Płomień" → "plomien"), so OCR slips on accents still match.
    static func fold(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "ł", with: "l").folding(options: .diacriticInsensitive, locale: nil)
    }

    static func words(_ s: String) -> [String] {
        let stop: Set<String> = ["the", "and", "of", "na", "i", "w", "z", "o", "do", "od", "sa", "der", "die", "das", "und", "a", "an"]
        return fold(s).components(separatedBy: CharacterSet.letters.inverted).filter { $0.count >= 2 && !stop.contains($0) }
    }

    /// The main title: "Bogowie muszą być szaleni / Seria o Dorze Wilk ; 2" → "Bogowie muszą być szaleni".
    private static func mainTitle(_ t: String) -> String {
        var s = t.components(separatedBy: " / ").first ?? t
        s = s.components(separatedBy: " : ").first ?? s
        return s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".:;/")))
    }

    /// "Jadowska, Aneta (1981- ) Fabryka Słów…" → "Aneta Jadowska".
    private static func person(_ a: String) -> String {
        guard let r = a.range(of: #"^([^,(]+),\s*([^(,]+?)\s*(\(|$)"#, options: .regularExpression) else { return a }
        let parts = a[r].components(separatedBy: ",")
        let last = parts[0].trimmingCharacters(in: .whitespaces)
        let first = parts.count > 1 ? parts[1].components(separatedBy: "(").first!.trimmingCharacters(in: .whitespaces) : ""
        return first.isEmpty ? last : "\(first) \(last)"
    }

    private static func search(_ params: [String: String]) async -> [Record] {
        var c = URLComponents(string: "https://data.bn.org.pl/api/institutions/bibs.json")!
        c.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) } + [URLQueryItem(name: "limit", value: "50")]
        guard let url = c.url else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue("QuietReading/0.1 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let bibs = json["bibs"] as? [[String: Any]] else { return [] }
        return bibs.compactMap { b in
            // Books only: an ISBN (10 or 13 digits), not a journal article (ISSN).
            let isbn = (b["isbnIssn"] as? String)?.filter { $0.isNumber || $0 == "X" }
            guard let isbn, isbn.count == 10 || isbn.count == 13, let t = b["title"] as? String else { return nil }
            return Record(title: mainTitle(t), author: person((b["author"] as? String) ?? ""), isbn: isbn)
        }
    }

    private static func found(_ r: Record) -> ShelfReader.Found {
        ShelfReader.Found(title: r.title, author: r.author, isbn: r.isbn, pages: nil,
                          coverURL: r.isbn.flatMap { URL(string: "https://covers.openlibrary.org/b/isbn/\($0)-M.jpg?default=false") })
    }

    /// A line of spine text → the library's book whose title is in it. All title words, or half of them
    /// (with a long one) when the book's author is also printed on the shelf.
    private static func byTitle(_ line: String, spineWords: Set<String>, names: [String], shelfLetters: String) async -> ShelfReader.Found? {
        let lineWords = Set(words(line))
        // Search with clear words as read (accents matter to the library), leaving out author names glued to
        // other letters ("ÉJADOWSKACE"); compare without accents.
        let original = line.components(separatedBy: CharacterSet.letters.inverted)
            .filter { w in w.count >= 3 && !names.contains { fold(w).contains($0) } }
        guard original.count >= 1, !original.isEmpty else { return nil }
        let records = await search(["title": original.sorted { $0.count > $1.count }.prefix(3).joined(separator: " ")])
        let fits = records.filter { r in
            let tw = words(r.title)
            guard tw.count >= 2 else { return false }
            if Set(tw).isSubset(of: lineWords) { return true }
            let matched = tw.filter { w in lineWords.contains(w) || lineWords.contains { near($0, w) } }
            let author = (words(r.author).last ?? "")
            return matched.count * 2 >= tw.count && matched.contains { $0.count >= 6 } && author.count >= 4 && shelfLetters.contains(author)
        }
        // The edition whose author is printed on the shelf (OCR slips allowed: "Myśliwiee" → Myśliwiec).
        let onShelf = { (r: Record) -> Bool in
            let parts = words(r.author)
            return parts.contains { p in p.count >= 4 && (spineWords.contains(p) || spineWords.contains { near($0, p) }) }
        }
        return (fits.first(where: onShelf) ?? fits.first).map(found)
    }

    /// Names seen on the spines: letters repeated on three or more lines, even when glued to their
    /// neighbours ("EJADOWSKAd", "JADOWSKAeEFNA" → "jadowska"), or the last word of a two-word line that looks
    /// like a name ("Michael Collins").
    private static func authors(in lines: [String]) -> [String] {
        let texts = lines.map { fold($0).filter(\.isLetter) }
        var count: [String: Int] = [:]
        for t in Set(texts) {
            let chars = Array(t)
            var here = Set<String>()
            for len in 6...max(6, min(12, chars.count)) where chars.count >= len {
                for start in 0...(chars.count - len) { here.insert(String(chars[start..<start + len])) }
            }
            for s in here { count[s, default: 0] += 1 }
        }
        // Most repeated first, then longest ("jadowska" on ten spines beats a phrase read three times),
        // and no pieces of a name already kept.
        let frequent = count.filter { $0.value >= 4 }.sorted { ($0.value, $0.key.count) > ($1.value, $1.key.count) }.map(\.key)
        var repeated: [String] = []
        for s in frequent where !repeated.contains(where: { $0.contains(s) || s.contains($0) }) { repeated.append(s) }
        let named = lines.compactMap { l -> String? in
            let parts = l.split(separator: " ")
            guard parts.count == 2, parts.allSatisfy({ $0.first?.isUppercase == true && $0.count >= 3 }) else { return nil }
            return words(String(parts[1])).first
        }
        var seen = Set<String>()
        return (repeated + named).filter { seen.insert($0).inserted }
    }

    /// An author whose name is on the shelf: their books whose title is on a spine line. Because the author is
    /// already known, half the title words are enough (spines often print the main words big and the rest small),
    /// with at least one long word read nearly right ("ZWYCIEZCA" → "Zwycięzca bierze wszystko").
    private static func byAuthor(_ surname: String, lines: [String]) async -> [ShelfReader.Found] {
        let records = await search(["author": surname])
        let lineWords = lines.map { Set(words($0)) }
        let lineLetters = lines.map { fold($0).filter(\.isLetter) }
        var seen = Set<String>()
        return records.compactMap { r in
            guard fold(r.author).filter(\.isLetter).contains(surname) || words(r.author).contains(where: { surname.contains($0) && $0.count >= 5 }) else { return nil }
            let tw = words(r.title)
            guard !tw.isEmpty else { return nil }
            let hit = zip(lineWords, lineLetters).contains { ws, letters in
                let matched = tw.filter { w in ws.contains(w) || (w.count >= 6 && (letters.contains(w) || ws.contains { near($0, w) })) }
                // The author is on the shelf, so one long, distinctive title word read nearly right is enough.
                return (matched.count * 2 >= tw.count && matched.contains { $0.count >= 6 }) || matched.contains { $0.count >= 8 }
            }
            guard hit, seen.insert(fold(r.title)).inserted else { return nil }
            return found(r)
        }
    }

    /// At most two letters different, for long words (OCR on stylised spines).
    private static func near(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        guard abs(x.count - y.count) <= 2, min(x.count, y.count) >= 5 else { return false }
        var prev = Array(0...y.count)
        for i in 1...x.count {
            var cur = [i] + Array(repeating: 0, count: y.count)
            for j in 1...y.count { cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1)) }
            prev = cur
        }
        return prev[y.count] <= 2
    }
}

@available(iOS 26.0, *)
@Generable
struct SpineBooks {
    @Guide(description: "Books clearly shown by the spine text, at most 25.", .maximumCount(25))
    var books: [SpineBook]
}

@available(iOS 26.0, *)
@Generable
struct SpineBook {
    @Guide(description: "The book's title, in its usual English form")
    var title: String
    @Guide(description: "The author's full name, or empty if unknown")
    var author: String
}
