import SwiftUI
import SwiftData
import PhotosUI
import Vision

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
        .background(theme.palette.bg.ignoresSafeArea())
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
            if !found.isEmpty {
                Text(found.count == 1 ? String(localized: "1 book found so far") : String(localized: "\(found.count) books found so far"))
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
                .background(theme.palette.bg)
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
                        if f.title.count < found[i].title.count { found[i] = f }
                    } else { found.append(f) }
                }
                progress.done += 1
            }
            #if DEBUG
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
        // Covers arrive quietly in the background.
        for (b, f) in zip(added, adding) {
            Task {
                if let data = await BookSearch.coverData(isbn: f.isbn, fallbackURL: f.coverURL) {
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
        .background(theme.palette.bg.ignoresSafeArea())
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
nonisolated enum ShelfReader {
    struct Found: Identifiable, Hashable, Sendable {
        var id = UUID()
        var title: String
        var author: String
        var isbn: String?
        var pages: Int?
        var coverURL: URL?
    }

    /// Text on the spines. Spines are usually turned sideways, so the photo is read three ways
    /// (as taken, turned left, turned right); each line of text is one candidate.
    static func candidates(in image: UIImage) async -> [String] {
        guard let cg = upright(image) else { return [] }
        var lines: [String] = []
        for orientation in [CGImagePropertyOrientation.up, .left, .right] {
            lines += await recognise(cg, orientation: orientation)
        }
        // Publisher names and series marks are on many spines but are never the book.
        let noise = ["penguin", "vintage", "harper", "picador", "faber", "bloomsbury", "random house", "classics", "orion",
                     "hodder", "macmillan", "scribner", "anchor", "bantam", "tor", "orbit", "virago", "oxford", "everyman", "puffin"]
        var seen = Set<String>()
        return lines.compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            let letters = line.filter(\.isLetter).count
            guard letters >= 4, letters * 2 >= line.count else { return nil }
            let lower = line.lowercased()
            if noise.contains(lower) { return nil }
            return seen.insert(lower.filter(\.isLetter)).inserted ? line : nil
        }
        .prefix(40).map { $0 }
    }

    /// Each candidate checked in the catalogue, a few at a time; nil when it isn't a book title.
    static func match(_ candidates: [String]) -> AsyncStream<Found?> {
        AsyncStream { continuation in
            Task {
                await withTaskGroup(of: Found?.self) { group in
                    var next = 0
                    func add() {
                        guard next < candidates.count else { return }
                        let c = candidates[next]; next += 1
                        group.addTask { await book(for: c) }
                    }
                    for _ in 0..<4 { add() }   // Open Library is slow when busy: four at a time
                    for await result in group { continuation.yield(result); add() }
                }
                continuation.finish()
            }
        }
    }

    /// The same book twice ("Little Women" and "Little Women, By Louisa May Alcott"): same author, one title starts the other.
    static func same(_ a: Found, _ b: Found) -> Bool {
        let ka = ExploreAdder.key(title: a.title, author: a.author), kb = ExploreAdder.key(title: b.title, author: b.author)
        if ka == kb { return true }
        let ta = a.title.lowercased().filter(\.isLetter), tb = b.title.lowercased().filter(\.isLetter)
        let sameAuthor = ka.split(separator: "|").last == kb.split(separator: "|").last
        return sameAuthor && min(ta.count, tb.count) >= 5 && (ta.hasPrefix(tb) || tb.hasPrefix(ta))
    }

    /// The catalogue book a line of spine text names, when its title words are really there.
    static func book(for text: String) async -> Found? {
        guard let results = try? await ExploreCatalog.search(text: text, filters: ExploreFilters(language: .any), sort: .bestMatch, limit: 3).books
        else { return nil }
        let words = Set(significant(text))
        for b in results where !BookSearch.isStudyGuide(title: b.title, author: b.author) {
            let titleWords = significant(b.title)
            guard !titleWords.isEmpty else { continue }
            let inText = titleWords.filter(words.contains).count
            // Every title word on the spine, or most of them plus the author's surname.
            let surname = b.author.components(separatedBy: ",").first?.split(separator: " ").last.map { $0.lowercased() } ?? ""
            let ok = inText == titleWords.count || (Double(inText) >= Double(titleWords.count) * 0.6 && words.contains(surname))
            if ok && (titleWords.count >= 2 || text.split(separator: " ").count <= 4) {
                // Catalogue titles sometimes carry the author: "Little Women, By Louisa May Alcott".
                var title = b.title
                if let r = title.range(of: #",?\s+by\s+.+$"#, options: [.regularExpression, .caseInsensitive]),
                   title[r].lowercased().contains(surname) { title = String(title[..<r.lowerBound]) }
                return Found(title: title, author: b.author, isbn: b.isbn, pages: b.pages, coverURL: b.largeCoverURL ?? b.coverURL)
            }
        }
        return nil
    }

    private static func significant(_ s: String) -> [String] {
        let stop: Set<String> = ["the", "a", "an", "and", "of", "in", "on", "to", "for", "at", "by", "with"]
        return s.lowercased().components(separatedBy: CharacterSet.letters.union(.decimalDigits).inverted)
            .filter { $0.count >= 2 && !stop.contains($0) }
    }

    private static func recognise(_ cg: CGImage, orientation: CGImagePropertyOrientation) async -> [String] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let obs = (request.results as? [VNRecognizedTextObservation]) ?? []
                continuation.resume(returning: obs.compactMap { o in
                    guard let c = o.topCandidates(1).first, c.confidence >= 0.4 else { return nil }
                    return c.string
                })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.minimumTextHeight = 0.015
            let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation)
            do { try handler.perform([request]) } catch { continuation.resume(returning: []) }
        }
    }

    /// The photo drawn the right way up (camera photos carry their rotation separately), at most 3000 px.
    private static func upright(_ image: UIImage) -> CGImage? {
        let scale = min(1, 3000 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}
