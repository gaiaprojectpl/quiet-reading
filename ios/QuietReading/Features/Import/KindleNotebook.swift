import SwiftUI
import SwiftData
import WebKit

/// Import › Amazon Kindle (Kaja, 30 Nov): sign in on Amazon's own page inside the app, then copy the Kindle books
/// and highlights from Amazon's Kindle Notebook (read.amazon.<country>/notebook) once.
/// It is a fetch, not a live sync: fetch again any time to bring in new highlights (nothing is copied twice).
/// The password goes only to Amazon; the sign-in isn't kept (a private web session that ends with this screen).
struct KindleNotebookSheet: View {
    var onStarted: () -> Void = {}
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ImportSession.self) private var session
    @AppStorage("kindleRegion") private var regionRaw = KindleRegion.guess.rawValue

    enum Step: Equatable { case intro, signIn, fetching(done: Int, total: Int), nothing, failed }
    @State private var step: Step = .intro
    @State private var model = KindleWebModel()

    private var region: KindleRegion { KindleRegion(rawValue: regionRaw) ?? .us }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .intro: intro
                case .signIn, .fetching: web
                case .nothing: message("No Kindle highlights found",
                                       "Your Amazon account has no Kindle books with highlights in this country’s store. Try another country, or import My Clippings.txt from your Kindle.")
                case .failed: message("We couldn’t read your Kindle notebook",
                                      "Amazon may have changed its page, or the connection dropped. Nothing was added. Try again in a moment.")
                }
            }
            .background(theme.backdrop.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    /// A fresh, private web session for each attempt.
    private func signIn() {
        let m = KindleWebModel()
        m.onFound = { books in
            if books.isEmpty { step = .nothing; return }
            session.start(imported: books, context: context)
            onStarted()
            dismiss()
        }
        m.onProgress = { done, total in step = .fetching(done: done, total: total) }
        m.onFailed = { step = .failed }
        model = m
        step = .signIn
    }

    // MARK: Intro

    private var intro: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Kindle highlights from Amazon")
                .font(theme.headline(28, relativeTo: .title)).foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Sign in on Amazon’s own page, and we’ll copy your Kindle books and highlights into Quiet Reading.")
                .font(.body).foregroundStyle(theme.palette.ink2)
            QsListCard {
                point("qs.refresh", "This copies them once. It isn’t a live sync: fetch again any time to bring in new highlights.")
                point("qs.lock", "Your password goes only to Amazon. We don’t see it or keep you signed in.")
                point("qs.library", "Books arrive in Library › All as Not sorted yet, with their highlights as quotes.")
            }
            QsLabeled("Kindle store") {
                Menu {
                    Picker("Kindle store", selection: $regionRaw) {
                        ForEach(KindleRegion.allCases) { Text($0.name).tag($0.rawValue) }
                    }
                } label: {
                    HStack {
                        Text(region.name).foregroundStyle(theme.palette.ink)
                        Spacer()
                        Image("qs.chevron").resizable().frame(width: Size.iconS, height: Size.iconS)
                            .rotationEffect(.degrees(90)).foregroundStyle(theme.palette.ink2).accessibilityHidden(true)
                    }
                    .padding(.horizontal, Space.s16)
                    .frame(minHeight: Size.field)
                    .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous).strokeBorder(theme.palette.lineStrong, lineWidth: Size.stroke))
                }
                .accessibilityLabel("Kindle store: \(region.name)")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s8)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Sign in to Amazon") { signIn() }
                .buttonStyle(QsButtonStyle(priority: .primary))
                .padding(.horizontal, Space.s20)
                .padding(.bottom, QsLayout.actionsAboveBottomLine)
        }
    }

    private func point(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: Space.s12) {
            Image(icon).resizable().frame(width: Size.iconM, height: Size.iconM).foregroundStyle(theme.palette.accentInk)
                .accessibilityHidden(true)
            Text(text).font(.subheadline).foregroundStyle(theme.palette.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Space.s16).padding(.vertical, Space.s12)
    }

    // MARK: Amazon's page

    private var web: some View {
        ZStack {
            KindleWebView(url: region.notebookURL, model: model)
                .id(ObjectIdentifier(model))
                .ignoresSafeArea(edges: .bottom)
            if case let .fetching(done, total) = step {
                VStack(spacing: Space.s12) {
                    ProgressView().tint(theme.palette.accent)
                    Text("Copying your Kindle highlights…").font(.headline).foregroundStyle(theme.palette.ink)
                    if total > 0 {
                        Text("\(done) of \(total) books").font(.subheadline).foregroundStyle(theme.palette.ink2)
                            .contentTransition(.numericText())
                    }
                    Text("Keep this screen open. It takes about a minute for a big library.")
                        .font(.footnote).foregroundStyle(theme.palette.ink2).multilineTextAlignment(.center)
                }
                .padding(Space.s24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(theme.backdrop.ignoresSafeArea())
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func message(_ title: LocalizedStringKey, _ body: LocalizedStringKey) -> some View {
        VStack(spacing: Space.s16) {
            EmptyStateView(icon: "qs.alert", title: title, message: body)
            Button("Try again") { step = .intro }
                .buttonStyle(QsButtonStyle(priority: .outline))
        }
        .padding(Space.s20)
    }
}

/// Amazon Kindle stores that have the Kindle Notebook.
enum KindleRegion: String, CaseIterable, Identifiable {
    case us = "com", uk = "co.uk", de = "de", fr = "fr", es = "es", it = "it", ca = "ca", au = "com.au", india = "in", jp = "co.jp"
    var id: String { rawValue }
    var name: String {
        switch self {
        case .us: "Amazon.com (US and most countries)"
        case .uk: "Amazon.co.uk"
        case .de: "Amazon.de (also Poland and Austria)"
        case .fr: "Amazon.fr"
        case .es: "Amazon.es"
        case .it: "Amazon.it"
        case .ca: "Amazon.ca"
        case .au: "Amazon.com.au"
        case .india: "Amazon.in"
        case .jp: "Amazon.co.jp"
        }
    }
    var notebookURL: URL { URL(string: "https://read.amazon.\(rawValue)/notebook")! }

    /// The store most readers in this country use.
    static var guess: KindleRegion {
        switch Locale.current.region?.identifier {
        case "GB", "IE": .uk
        case "DE", "AT", "PL", "CH", "CZ", "NL": .de
        case "FR", "BE": .fr
        case "ES": .es
        case "IT": .it
        case "CA": .ca
        case "AU", "NZ": .au
        case "IN": .india
        case "JP": .jp
        default: .us
        }
    }
}

/// Watches Amazon's page: once the Kindle Notebook shows the reader's library (they're signed in), reads every
/// book and its highlights with Amazon's own page code (same signed-in session), and hands back ImportedBooks.
@Observable
final class KindleWebModel: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    var onFound: ([ImportedBook]) -> Void = { _ in }
    var onProgress: (Int, Int) -> Void = { _, _ in }
    var onFailed: () -> Void = {}
    private var reading = false

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !reading, webView.url?.path.hasPrefix("/notebook") == true else { return }
        Task { @MainActor in
            // Signed in when the notebook's library list is on the page.
            let ready = (try? await webView.callAsyncJavaScript("return !!document.querySelector('#kp-notebook-library, .kp-notebook-library-each-book')",
                                                                contentWorld: .page)) as? Bool ?? false
            guard ready, !reading else { return }
            reading = true
            onProgress(0, 0)
            do {
                let raw = try await webView.callAsyncJavaScript(Self.script, contentWorld: .page) as? String ?? "[]"
                onFound(Self.books(from: raw))
            } catch {
                reading = false
                onFailed()
            }
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let d = message.body as? [String: Any], let done = d["done"] as? Int, let total = d["total"] as? Int else { return }
        onProgress(done, total)
    }

    private struct RawBook: Decodable { let title: String; let author: String; let highlights: [RawHighlight] }
    private struct RawHighlight: Decodable { let text: String; let page: Int? }

    static func books(from json: String) -> [ImportedBook] {
        guard let data = json.data(using: .utf8), let raw = try? JSONDecoder().decode([RawBook].self, from: data) else { return [] }
        return raw.filter { !$0.title.isEmpty }.map { b in
            var book = ImportedBook(title: cleanTitle(b.title), author: b.author, isbn: nil, pageCount: nil, status: .unsorted,
                                    dateFinished: nil, rating: nil, source: .kindle)
            book.format = .ebook
            book.highlights = b.highlights.map { .init(text: $0.text, page: $0.page) }
            return book
        }
    }

    /// "Piranesi (English Edition)" / "Circe: A Novel" → "Piranesi" / "Circe".
    private static func cleanTitle(_ t: String) -> String {
        var s = t.replacingOccurrences(of: #"\s*\((English Edition|Kindle Edition|[^)]*Edition)\)"#, with: "", options: [.regularExpression, .caseInsensitive])
        if let r = s.range(of: #":\s*A Novel$"#, options: [.regularExpression, .caseInsensitive]) { s = String(s[..<r.lowerBound]) }
        return s.trimmingCharacters(in: .whitespaces)
    }

    /// Runs inside Amazon's notebook page: every book in the library (all pages), then each book's highlights (all pages).
    static let script = #"""
    const parse = async (url) => new DOMParser().parseFromString(await (await fetch(url, { credentials: 'include' })).text(), 'text/html');
    const books = [];
    let page = document;
    for (let i = 0; i < 60; i++) {
      page.querySelectorAll('.kp-notebook-library-each-book').forEach(el => {
        const asin = el.id;
        const title = (el.querySelector('h2') || {}).textContent || '';
        const author = ((el.querySelector('p') || {}).textContent || '').replace(/^\s*(By|Von|De|Di|Par|Por|著者)\s*:?\s*/i, '');
        if (asin && title.trim() && !books.some(b => b.asin === asin)) books.push({ asin, title: title.trim(), author: author.trim(), highlights: [] });
      });
      const next = page.querySelector('.kp-notebook-library-next-page-start');
      if (!next || !next.value) break;
      page = await parse('/notebook?library=list&token=' + encodeURIComponent(next.value));
    }
    for (let b = 0; b < books.length; b++) {
      const book = books[b];
      let url = '/notebook?asin=' + book.asin + '&contentLimitState=&';
      for (let p = 0; p < 40; p++) {
        const d = await parse(url);
        d.querySelectorAll('.a-row.a-spacing-base').forEach(row => {
          const hl = row.querySelector('#highlight, .kp-notebook-highlight');
          const text = hl ? hl.textContent.trim() : '';
          if (!text) return;
          const header = ((row.querySelector('#annotationHighlightHeader, .kp-notebook-metadata') || {}).textContent || '');
          const m = header.match(/(Page|Seite|Página|Pagina|Strona|Pagina|ページ)\s*[:：]?\s*([0-9]+)/i);
          book.highlights.push({ text, page: m ? parseInt(m[2], 10) : null });
        });
        const tok = d.querySelector('.kp-notebook-annotations-next-page-start');
        const state = d.querySelector('.kp-notebook-content-limit-state');
        if (!tok || !tok.value) break;
        url = '/notebook?asin=' + book.asin + '&token=' + encodeURIComponent(tok.value) + '&contentLimitState=' + encodeURIComponent(state ? state.value : '');
      }
      window.webkit.messageHandlers.kindleProgress.postMessage({ done: b + 1, total: books.length });
    }
    return JSON.stringify(books);
    """#
}

/// Amazon's page in a private web session (nothing kept after this screen closes).
struct KindleWebView: UIViewRepresentable {
    let url: URL
    let model: KindleWebModel

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(model, name: "kindleProgress")
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = model
        web.allowsBackForwardNavigationGestures = true
        web.load(URLRequest(url: url))
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ()) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "kindleProgress")
    }
}
