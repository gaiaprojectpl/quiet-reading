import SwiftUI
import SwiftData

/// Long press on a book you own (Library, Home › Up next): move it to a shelf, open it, or delete it.
/// Delete sits at the bottom and always asks first (same words as the book page's Remove).
struct BookContextMenu: ViewModifier {
    let book: Book
    var onOpen: (() -> Void)? = nil
    @Environment(\.modelContext) private var context
    @Environment(NotificationCenterModel.self) private var notifications
    @State private var confirmDelete = false
    @State private var pickingShelves = false
    @AppStorage(OwnShelves.key) private var storedShelves = ""

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Section("Move to shelf") {
                    ForEach(ReadingStatus.shelves.filter { $0 != book.status }, id: \.self) { s in
                        Button { move(to: s) } label: { Label(s.shelfName, image: s.icon) }
                    }
                }
                // The reader's own shelves: a tick shows the ones it's on.
                Menu {
                    ForEach((OwnShelves.names(storedShelves) + book.shelves).uniqued(), id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { book.shelves.contains(name) }, set: { on in
                            if on { book.shelves.append(name) } else { book.shelves.removeAll { $0 == name } }
                            try? context.save()
                        }))
                    }
                    Button { pickingShelves = true } label: { Label("New shelf", image: "qs.plus") }
                } label: { Label("Add to my shelves", image: "qs.bookmark") }
                if let onOpen { Button(action: onOpen) { Label("Open book", image: "qs.book") } }
                Divider()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", image: "qs.trash") }
            }
            .sheet(isPresented: $pickingShelves) { ShelfPickerSheet(book: book) }
            .alert("Delete “\(book.title)”?", isPresented: $confirmDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    context.delete(book)
                    try? context.save()
                }
            } message: {
                Text("Your progress, notes and quotes for this book will be deleted. This can’t be undone.")
            }
    }

    private func move(to s: ReadingStatus) {
        let undo = book.move(to: s)
        try? context.save()
        notifications.show(String(localized: "Moved to \(s.shelfName)"), message: String(localized: "“\(book.title)” is on its new shelf."),
                           kind: .info, actionTitle: String(localized: "Undo")) { [context] in
            undo()
            try? context.save()
        }
    }
}

extension View {
    func bookMenu(_ book: Book, onOpen: (() -> Void)? = nil) -> some View { modifier(BookContextMenu(book: book, onOpen: onOpen)) }
}
