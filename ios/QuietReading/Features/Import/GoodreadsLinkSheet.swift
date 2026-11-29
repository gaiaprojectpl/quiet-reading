import SwiftUI
import SwiftData

/// "Goodreads profile link": paste the link, Quiet Reading reads the public shelves. No password, one-way.
struct GoodreadsLinkSheet: View {
    var onStarted: () -> Void = {}
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.openURL) private var openURL
    @Environment(ImportSession.self) private var session
    @State private var link = ""
    @State private var loading = false
    @State private var failure: GoodreadsLink.Failure?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            Text("Goodreads profile link").font(theme.headline(24, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Paste the link to your Goodreads profile. Your shelves come in one way: Reading, Read and Want to read (the latest 100 of each).")
                .font(.subheadline).foregroundStyle(theme.palette.ink2)
            QsTextField(label: "Profile link", text: $link, prompt: "goodreads.com/user/show/…", keyboard: .URL, capitalization: .never)
            if let failure {
                InfoBanner(message: message(failure), kind: .error)
            }
            InfoBanner(message: "We never ask for your Goodreads password. On Goodreads: your profile › Share › Copy link.")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.s20)
        .padding(.top, Space.s24)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Space.s12) {
                Button(action: start) {
                    if loading { ProgressView().tint(theme.palette.onAccent) } else { Text("Import my shelves") }
                }
                .buttonStyle(QsButtonStyle(priority: .primary))
                .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty || loading)
                if failure == .privateProfile {
                    Button("Use a CSV export instead") { if let url = URL(string: "https://www.goodreads.com/review/import") { openURL(url) } }
                        .buttonStyle(QsButtonStyle(priority: .text))
                }
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s12)
            .padding(.bottom, QsLayout.actionsAboveBottomLine)
            .background(theme.palette.surface)
        }
        .background(theme.palette.surface.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onAppear { if let pasted = UIPasteboard.general.string, pasted.contains("goodreads.com") { link = pasted } }
    }

    private func message(_ f: GoodreadsLink.Failure) -> LocalizedStringKey {
        switch f {
        case .notALink: "That doesn’t look like a Goodreads profile link. It usually starts with goodreads.com/user/show/."
        case .privateProfile: "This profile is private, so its shelves can’t be read. Make it public on Goodreads for a moment, or use a CSV export."
        case .offline: "Importing needs a connection. Your books are safe on this phone; try again when you’re online."
        case .empty: "These shelves are empty. Nothing was added."
        }
    }

    private func start() {
        failure = nil
        loading = true
        Task {
            do {
                let books = try await GoodreadsLink.fetch(link)
                session.start(imported: books, context: context)
                loading = false
                dismiss()
                onStarted()
            } catch let f as GoodreadsLink.Failure {
                loading = false
                failure = f
            } catch {
                loading = false
                failure = .offline
            }
        }
    }
}
