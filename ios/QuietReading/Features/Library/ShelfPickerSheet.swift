import SwiftUI
import SwiftData

/// Book › Shelves: tick the reader's own shelves this book is on, or make a new one (Kaja, 12 Dec 2026).
/// Changes save straight away; the status shelf (Reading, Finished…) is not touched here.
struct ShelfPickerSheet: View {
    let book: Book
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var books: [Book]
    @AppStorage(OwnShelves.key) private var storedShelves = ""
    @State private var naming = false
    @State private var newName = ""

    private var names: [String] { OwnShelves.all(stored: storedShelves, books: books) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                VStack(alignment: .leading, spacing: Space.s8) {
                    Text("Shelves")
                        .font(theme.headline(24, relativeTo: .title2))
                        .foregroundStyle(theme.palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(names.isEmpty ? "Make your own shelves, like Favourites or Book club. A book can be on several."
                                       : "Choose the shelves for “\(book.title)”. A book can be on several.")
                        .font(.subheadline)
                        .foregroundStyle(theme.palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    ForEach(names, id: \.self) { name in
                        ShelfCheckRow(title: name, isOn: book.shelves.contains(name)) { toggle(name) }
                        Rectangle().fill(theme.palette.line).frame(height: Size.stroke).padding(.leading, Space.s48)
                    }
                    // "New shelf" is the list's last row, so the only button is Done.
                    Button { newName = ""; naming = true } label: {
                        HStack(spacing: Space.s12) {
                            Image("qs.plus").resizable().frame(width: Size.iconM, height: Size.iconM)
                                .frame(width: Size.iconL, height: Size.iconL)
                                .accessibilityHidden(true)
                            Text("New shelf").font(.body.weight(.semibold))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(theme.palette.accentInk)
                        .padding(.horizontal, Space.s12)
                        .frame(minHeight: Size.touchIos + Space.s8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .background(theme.palette.bg, in: RoundedRectangle(cornerRadius: theme.radii.card, style: .continuous))
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Done") { dismiss() }
                .buttonStyle(QsButtonStyle(priority: .primary))
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s12)
                .padding(.bottom, QsLayout.actionsAboveBottomLine)
                .background(theme.palette.surface)
        }
        .background(theme.palette.surface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(theme.radii.sheet)
        .alert("New shelf", isPresented: $naming) {
            TextField("Shelf name", text: $newName)
            Button("Cancel", role: .cancel) {}
            Button("Make shelf") {
                if let name = OwnShelves.add(newName), !book.shelves.contains(name) { toggle(name) }
            }
        } message: {
            Text("“\(book.title)” goes on it straight away.")
        }
    }

    private func toggle(_ name: String) {
        if book.shelves.contains(name) { book.shelves.removeAll { $0 == name } } else { book.shelves.append(name) }
        try? context.save()
    }
}
