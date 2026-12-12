import SwiftUI
import SwiftData

/// Import › "Bring your own shelves too?" (Kaja, 12 Dec 2026).
/// Shown when a Goodreads or StoryGraph file has shelves the reader made there ("favourites", "book club").
/// Every shelf starts ticked; the reader can leave some out. "Not now" keeps the books on their status shelves only.
struct OwnShelvesPrompt: View {
    @Environment(ImportSession.self) private var session
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @State private var chosen: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Bring your own shelves too?")
                        .font(theme.headline(24, relativeTo: .title2))
                        .foregroundStyle(theme.palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Some of these books are also on shelves you made in \(session.sourceName.isEmpty ? "Goodreads" : session.sourceName). Quiet Reading can make the same shelves for you.")
                        .font(.subheadline)
                        .foregroundStyle(theme.palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    ForEach(session.shelfOffers) { offer in
                        row(offer)
                        if offer != session.shelfOffers.last {
                            Rectangle().fill(theme.palette.line).frame(height: Size.stroke).padding(.leading, Space.s48)
                        }
                    }
                }
                .background(theme.palette.bg, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
                Text("Your books are in either way. You can make or change shelves later in the Library.")
                    .font(.footnote)
                    .foregroundStyle(theme.palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Space.s8) {
                Button(chosen.count == 1 ? "Make 1 shelf" : "Make \(chosen.count) shelves") {
                    session.makeShelves(chosen, context: context)
                }
                .buttonStyle(QsButtonStyle(priority: .primary))
                .disabled(chosen.isEmpty)
                Button("Not now") { session.skipShelves() }
                    .buttonStyle(QsButtonStyle(priority: .text))
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s12)
            .padding(.bottom, QsLayout.actionsAboveBottomLine)
            .background(theme.palette.surface)
        }
        .background(theme.palette.surface.ignoresSafeArea())
        // Half height fits two shelves; with more, open tall so every shelf is in view.
        .presentationDetents(session.shelfOffers.count > 2 ? [.large] : [.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(theme.radii.sheet)
        .onAppear { chosen = Set(session.shelfOffers.map(\.name)) }
        #if DEBUG
        // Test builds only: `-qsShelves make` answers "Make these shelves".
        .task {
            if UserDefaults.standard.string(forKey: "qsShelves") == "make" {
                try? await Task.sleep(for: .seconds(1))
                session.makeShelves(chosen, context: context)
            }
        }
        #endif
    }

    private func row(_ offer: ImportSession.ShelfOffer) -> some View {
        ShelfCheckRow(title: offer.name, detail: offer.count == 1 ? String(localized: "1 book") : String(localized: "\(offer.count) books"),
                      isOn: chosen.contains(offer.name)) {
            if chosen.contains(offer.name) { chosen.remove(offer.name) } else { chosen.insert(offer.name) }
        }
    }
}

/// A tick-box row for a shelf (import question, book › Shelves). 52 pt tall, the whole row is the button.
struct ShelfCheckRow: View {
    let title: String
    var detail: String? = nil
    let isOn: Bool
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s12) {
                ZStack {
                    RoundedRectangle(cornerRadius: Space.s4, style: .continuous)
                        .fill(isOn ? theme.palette.accent : .clear)
                    RoundedRectangle(cornerRadius: Space.s4, style: .continuous)
                        .strokeBorder(isOn ? theme.palette.accent : theme.palette.lineStrong, lineWidth: Size.focusRing)
                    if isOn {
                        Image("qs.check").resizable()
                            .frame(width: Size.iconS, height: Size.iconS)
                            .foregroundStyle(theme.palette.onAccent)
                    }
                }
                .frame(width: Size.iconL, height: Size.iconL)
                .accessibilityHidden(true)
                Text(title)
                    .font(.body)
                    .foregroundStyle(theme.palette.ink)
                Spacer(minLength: Space.s8)
                if let detail {
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(theme.palette.ink2)
                }
            }
            .padding(.horizontal, Space.s12)
            .frame(minHeight: Size.touchIos + Space.s8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

extension View {
    /// Shows "Bring your own shelves too?" when an import found shelves the reader made elsewhere.
    func ownShelvesPrompt(_ session: ImportSession) -> some View {
        sheet(isPresented: Binding(get: { session.asksAboutShelves }, set: { if !$0 { session.skipShelves() } })) {
            OwnShelvesPrompt()
        }
    }
}
