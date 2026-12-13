import SwiftUI
import SwiftData
import UniformTypeIdentifiers

/// Flow 10 › B4 · Importing your library – from Home, Library or Settings (not only onboarding).
/// Runs in the background; "Keep using the app" closes this screen and a notification says when it's done.
struct ImportLibraryView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(ImportSession.self) private var session
    @State private var showPicker = false   // three ways in now, so the reader chooses (Kaja, 30 Nov)
    @AppStorage(ProfileKeys.lastImport) private var lastImport = 0.0
    @AppStorage(ProfileKeys.lastImportSource) private var lastImportSource = ""
    @State private var started = false
    @State private var showError = false
    @State private var showLink = false
    @State private var showKindle = false

    private var fraction: Double { session.total == 0 ? 0 : Double(session.done) / Double(session.total) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            HStack { QsBackButton(title: "Cancel", action: { dismiss() }); Spacer() }
            Text(started ? "Importing your library" : "Import library")
                .font(theme.headline(30, relativeTo: .title))
                .foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            if started, session.phase != .failed {
                if !session.sourceName.isEmpty {
                    Text("\(session.total) books from \(session.sourceName)")
                        .font(.subheadline).foregroundStyle(theme.palette.ink2)
                }
                QsProgressBar(value: session.phase == .finished ? 1 : fraction)
                Text([String(localized: "\(session.done) of \(session.total)"), session.timeLeftText].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.palette.ink)
                    .contentTransition(.numericText())
                    .gentleAnimation(session.done)
                Text("You can leave this screen. We’ll let you know when your library is ready, and books appear as they arrive.")
                    .font(.subheadline)
                    .foregroundStyle(theme.palette.ink2)
            } else {
                VStack(alignment: .leading, spacing: Space.s12) {
                    Text("Select the CSV file you exported from Goodreads (My Books › Import and export) or StoryGraph (Manage account), or the My Clippings.txt file from your Kindle.")
                    Text(GoodreadsLink.isOffered ? "You can also paste your Goodreads profile link or sign in to Amazon to import your Kindle highlights."
                                                 : "You can also sign in to Amazon to import your Kindle books and highlights.")
                    Text("This is a one-time sync. Later changes in Goodreads, StoryGraph, or Kindle won’t update here automatically.")
                }
                .font(.subheadline)
                .foregroundStyle(theme.palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
                if lastImport > 0 {
                    QsListCard {
                        QsListRow(icon: "qs.file", title: LocalizedStringKey(lastImportSource),
                                  subtitle: LocalizedStringKey(String(localized: "Imported \(Date(timeIntervalSince1970: lastImport).formatted(date: .abbreviated, time: .shortened)) · import again any time, nothing doubles")))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s8)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Space.s12) {
                if started, session.phase != .failed {
                    Button("Keep using the app") { dismiss() }
                        .buttonStyle(QsButtonStyle(priority: .secondary))
                } else {
                    Button("Choose file") { showPicker = true }
                        .buttonStyle(QsButtonStyle(priority: .primary))
                    if GoodreadsLink.isOffered {
                        Button("Sync Goodreads profile") { showLink = true }
                            .buttonStyle(QsButtonStyle(priority: .secondary))
                    }
                    Button("Sync with Kindle") { showKindle = true }
                        .buttonStyle(QsButtonStyle(priority: .secondary))
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.bottom, QsLayout.actionsAboveBottomLine)
            .background(theme.palette.bgEnd)
        }
        .background(theme.backdrop.ignoresSafeArea())
        .sheet(isPresented: $showLink) { GoodreadsLinkSheet(onStarted: { started = true }) }
        .sheet(isPresented: $showKindle) { KindleNotebookSheet(onStarted: { started = true }) }
        .fileImporter(isPresented: $showPicker, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            guard case .success(let url) = result else { return }
            session.start(fileURL: url, context: context)
            started = true
            showError = session.phase == .failed
        }
        .onChange(of: session.phase) { _, phase in
            if phase == .finished, started, !session.asksAboutShelves { dismiss() }
        }
        // "Bring your own shelves too?" first; close once it's answered and the covers are done.
        .ownShelvesPrompt(session)
        .onChange(of: session.asksAboutShelves) { _, asking in
            if !asking, session.phase == .finished, started { dismiss() }
        }
        .alert("We couldn’t read this file", isPresented: $showError) {
            Button("Help") { if let url = URL(string: "https://www.goodreads.com/review/import") { openURL(url) } }
            Button("Try again") { started = false; showPicker = true }
        } message: {
            Text("Make sure it’s the CSV from Goodreads › My Books › Import and export, or from StoryGraph › Manage account.")
        }
    }
}

/// Flow 10 › C4 · Something didn't load – generic fallback for any screen that fails to show its data.
struct DidNotLoadView: View {
    let retry: () -> Void

    var body: some View {
        VStack(spacing: Space.s16) {
            EmptyStateView(icon: "qs.refresh", title: "This didn’t load",
                           message: "Your books are safe on this phone. Try again in a moment.")
            Button("Try again", action: retry)
                .buttonStyle(QsButtonStyle(priority: .outline))
        }
    }
}
