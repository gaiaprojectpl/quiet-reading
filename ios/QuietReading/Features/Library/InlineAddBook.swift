import SwiftUI
import SwiftData

/// 🎇 Mockups › 2.3 Library & book details › Main path · v2 · Add a book inline.
/// A field under the Library title: type a title, author or ISBN, the top matches appear right in the list,
/// and "+ Add" puts the book on Want to read (saved straight away, Undo in the notification).
struct InlineAddBook: View {
    let books: [Book]
    /// "Not it? Add by photo" opens the full Add flow.
    var onAddByPhoto: () -> Void = {}

    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @Environment(Connectivity.self) private var connectivity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var query = ""
    @State private var results: [BookCandidate] = []
    @State private var loading = false
    @State private var searched = false
    @State private var addedCount = 0
    @State private var searchTask: Task<Void, Never>?
    @FocusState private var focused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            field
            if !trimmed.isEmpty { resultsArea }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: Motion.base), value: results)
        .animation(reduceMotion ? nil : .easeOut(duration: Motion.base), value: loading)
        .sensoryFeedback(.success, trigger: addedCount)
        .onChange(of: query) { _, _ in scheduleSearch() }
        #if DEBUG
        // Test builds only: `-qsLibrary inlineadd` types "sarah j maas" (or `-qsInlineQuery "…"`).
        .task {
            if UserDefaults.standard.string(forKey: "qsLibrary") == "inlineadd" {
                query = UserDefaults.standard.string(forKey: "qsInlineQuery") ?? "sarah j maas"
            }
        }
        #endif
    }

    // MARK: Field

    private var field: some View {
        HStack(spacing: Space.s8) {
            Image("qs.plus")
                .resizable()
                .frame(width: Size.iconM, height: Size.iconM)
                .foregroundStyle(theme.palette.accentInk)
                .accessibilityHidden(true)
            TextField("Add a book: title, author or ISBN", text: $query)
                .font(.body)
                .focused($focused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .onSubmit { scheduleSearch(now: true) }
            if !query.isEmpty {
                Button {
                    query = ""
                    focused = false
                } label: {
                    Image("qs.close")
                        .resizable()
                        .frame(width: Size.iconM, height: Size.iconM)
                        .foregroundStyle(theme.palette.ink2)
                        .frame(width: Size.touchIos, height: Size.touchIos)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
                .padding(.trailing, -Space.s12)
            }
        }
        .padding(.horizontal, Space.s16)
        .frame(minHeight: Size.field + Space.s4)
        .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous)
            .strokeBorder(focused ? theme.palette.focus : theme.palette.lineStrong,
                          lineWidth: focused ? Size.focusRing : Size.stroke))
    }

    // MARK: Results

    @ViewBuilder private var resultsArea: some View {
        if !connectivity.isOnline {
            // Flow 10 › offline: say what's true and what still works.
            InfoBanner(message: "Finding books needs a connection. You can still add one by photo.")
            addByPhotoLink
        } else if loading && results.isEmpty {
            VStack(spacing: 0) { ForEach(0..<3, id: \.self) { _ in SkeletonRow() } }
                .accessibilityElement()
                .accessibilityLabel("Searching")
        } else if searched && results.isEmpty {
            Text("No books match “\(trimmed)”. Check the spelling, or try the author’s name.")
                .font(.subheadline)
                .foregroundStyle(theme.palette.ink2)
                .padding(.vertical, Space.s4)
            addByPhotoLink
        } else if !results.isEmpty {
            VStack(spacing: 0) {
                ForEach(results) { candidate in
                    InlineResultRow(candidate: candidate, onShelf: isOnShelf(candidate)) { add(candidate) }
                }
            }
            addByPhotoLink
        }
    }

    private var addByPhotoLink: some View {
        Button(action: onAddByPhoto) {
            Text("Not it? Add by photo")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.palette.accentInk)
                .frame(minHeight: Size.touchIos)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Data

    private func scheduleSearch(now: Bool = false) {
        searchTask?.cancel()
        let text = trimmed
        guard text.count >= 3, connectivity.isOnline else {
            results = []; loading = false; searched = false
            return
        }
        searchTask = Task {
            // Wait until typing pauses, so each key press doesn't start a search.
            if !now { try? await Task.sleep(for: .milliseconds(450)) }
            guard !Task.isCancelled else { return }
            // Loading rule: nothing for the first 0.3 s, then skeletons.
            let skeleton = Task {
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { loading = true }
            }
            let digits = text.filter(\.isNumber)
            let isISBN = (digits.count == 10 || digits.count == 13) && digits.count >= text.count - 3
            let found = isISBN ? await BookSearch.lookup(isbn: digits) : await BookSearch.search(text)
            skeleton.cancel()
            guard !Task.isCancelled else { return }
            results = Array(Self.relevant(found, for: text, isISBN: isISBN).prefix(3))
            loading = false
            searched = true
        }
    }

    /// Only books whose title or author shares a word with what was typed (no "Fourth Wing" for "sarah j maas"),
    /// no study guides, and English editions before translations (the app is English only).
    static func relevant(_ found: [BookCandidate], for text: String, isISBN: Bool) -> [BookCandidate] {
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 1 }
        let english = String(localized: "\(Locale.current.localizedString(forLanguageCode: "en")?.capitalized ?? "English") edition")
        return found
            .filter { !BookSearch.isStudyGuide(title: $0.title, author: $0.author) }
            .filter { c in
                guard !isISBN, !words.isEmpty else { return true }
                let hay = (c.title + " " + c.author).lowercased()
                return words.contains { hay.contains($0) }
            }
            .enumerated()
            .sorted { a, b in
                let ea = a.element.detail == nil || a.element.detail == english
                let eb = b.element.detail == nil || b.element.detail == english
                return ea != eb ? ea : a.offset < b.offset
            }
            .map(\.element)
            // One row per book: "The Covenant of Water (Oprah's Book Club)" is the same book as "The Covenant of Water".
            .reduce(into: [BookCandidate]()) { kept, c in
                if !kept.contains(where: { workKey($0) == workKey(c) }) { kept.append(c) }
            }
    }

    /// Title without "(…)" edition notes, plus the first author, ignoring case and punctuation.
    static func workKey(_ c: BookCandidate) -> String { workKey(title: c.title, author: c.author) }
    static func workKey(title: String, author: String) -> String {
        let bare = title.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression)
        return ExploreAdder.key(title: bare, author: author)
    }

    private func isOnShelf(_ c: BookCandidate) -> Bool {
        let key = Self.workKey(c)
        return books.contains { book in
            if let isbn = c.isbn, !isbn.isEmpty, book.isbn == isbn { return true }
            return Self.workKey(title: book.title, author: book.author) == key
        }
    }

    private func add(_ c: BookCandidate) {
        BookAdder.add(title: c.title, author: c.author, isbn: c.isbn, pageCount: c.pageCount, status: .toRead,
                      photo: nil, coverURL: c.coverURL, context: context, notifications: notifications,
                      isOnline: connectivity.isOnline)
        addedCount += 1
    }
}

/// One match: cover, title, author, and "+ Add" (or a check once it's on a shelf).
private struct InlineResultRow: View {
    let candidate: BookCandidate
    let onShelf: Bool
    let onAdd: () -> Void
    @Environment(\.theme) private var theme
    @State private var cover: Data?

    private var meta: String {
        [candidate.author, candidate.pageCount.map { String(localized: "\($0) pages") }]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: Space.s12) {
            BookCover(source: .data(cover), title: candidate.title, width: 36)
            VStack(alignment: .leading, spacing: Space.s2) {
                Text(candidate.title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(theme.palette.ink)
                    .lineLimit(2)
                Text(meta)
                    .font(.footnote)
                    .foregroundStyle(theme.palette.ink2)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            addButton
        }
        .padding(.vertical, Space.s8)
        .task(id: candidate.id) {
            if let url = candidate.coverURL { cover = await BookSearch.download(url) }
        }
    }

    @ViewBuilder private var addButton: some View {
        if onShelf {
            HStack(spacing: Space.s4) {
                Image("qs.check").resizable().frame(width: Size.iconS, height: Size.iconS).accessibilityHidden(true)
                Text("On your shelf")
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(theme.palette.accentInk)
            .padding(.horizontal, Space.s12)
            .frame(minHeight: Size.touchIos)
            .accessibilityLabel("\(candidate.title) is on your shelf")
            .transition(.opacity)
        } else {
            Button(action: onAdd) {
                HStack(spacing: Space.s4) {
                    Image("qs.plus").resizable().frame(width: Size.iconS, height: Size.iconS).accessibilityHidden(true)
                    Text("Add")
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(theme.palette.accentInk)
                .padding(.horizontal, Space.s12)
                .frame(minHeight: Size.buttonSmall - Space.s8)
                .background(theme.palette.surface, in: Capsule())
                .overlay(Capsule().strokeBorder(theme.palette.lineStrong, lineWidth: Size.stroke))
                .frame(minHeight: Size.touchIos)
                .contentShape(Rectangle())
            }
            .buttonStyle(QsPressStyle())
            .accessibilityLabel("Add \(candidate.title) to Want to read")
        }
    }
}
