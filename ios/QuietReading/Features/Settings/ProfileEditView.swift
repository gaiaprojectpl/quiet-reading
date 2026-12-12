import SwiftUI
import SwiftData
import PhotosUI
import AVFoundation

/// Flow 4 › Edit profile: photo, display name, account name, about me, show my name on widgets.
struct ProfileEditView: View {
    /// Opened by tapping the avatar: go straight to the photo choices.
    var startWithPhoto = false
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(NotificationCenterModel.self) private var notifications
    @Query(filter: #Predicate<Book> { $0.coverData != nil }) private var booksWithCovers: [Book]

    @AppStorage(ProfileKeys.name) private var savedName = ""
    @AppStorage(ProfileKeys.handle) private var savedHandle = ""
    @AppStorage(ProfileKeys.about) private var savedAbout = ""
    @AppStorage(ReadingTaste.genres) private var savedGenres = ""
    @AppStorage(ReadingTaste.favourites) private var savedFavourites = ""
    @AppStorage(ReadingTaste.avoid) private var savedAvoid = ""
    @AppStorage(ReadingTaste.worlds) private var savedWorlds = ""
    @State private var genres: Set<ExploreGenre> = []
    @State private var favourites = ""
    @State private var avoid = ""
    @State private var worlds = ""
    @AppStorage(ProfileKeys.showOnWidgets) private var savedShowOnWidgets = false

    @State private var name = ""
    @State private var handle = ""
    @State private var about = ""
    @State private var showOnWidgets = false
    @State private var photo: UIImage?
    @State private var originalPhoto: UIImage?
    @State private var photoMenu = false
    @State private var pickingLibrary = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var takingPhoto = false
    @State private var choosingCover = false
    @State private var confirmDiscard = false
    @State private var cameraBlocked = false

    private var handleValid: Bool { handle.isEmpty || handle.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" } }

    private var hasChanges: Bool {
        name != savedName || handle != savedHandle || about != savedAbout || showOnWidgets != savedShowOnWidgets || photo !== originalPhoto
            || genres != Set(ReadingTaste.genreList) || favourites != savedFavourites || avoid != savedAvoid || worlds != savedWorlds
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                HStack {
                    QsBackButton(title: "Cancel") { if hasChanges { confirmDiscard = true } else { dismiss() } }
                    Spacer()
                    Text("Edit profile").font(.body.weight(.semibold)).foregroundStyle(theme.palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Color.clear.frame(width: 80, height: 1)
                }
                VStack(spacing: Space.s8) {
                    // The photo itself is the button (Kaja, 30 Nov: "make the avatar amendable").
                    Button { photoMenu = true } label: {
                        ZStack(alignment: .bottomTrailing) {
                            AvatarView(image: photo, name: name, size: 96)
                            Image("qs.camera").resizable().frame(width: Size.iconS, height: Size.iconS)
                                .foregroundStyle(theme.palette.onAccent)
                                .frame(width: 28, height: 28)
                                .background(theme.palette.accent, in: Circle())
                                .overlay(Circle().strokeBorder(theme.palette.bg, lineWidth: 2))
                                .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(QsPressStyle())
                    .accessibilityLabel(photo == nil ? "Add a profile photo" : "Change profile photo")
                    Button("Change photo") { photoMenu = true }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(theme.palette.accentInk)
                        .frame(minHeight: Size.touchIos)
                }
                .frame(maxWidth: .infinity)
                field("Display name", text: $name)
                VStack(alignment: .leading, spacing: Space.s8) {
                    field("Account name", text: $handle, prefix: "@", error: !handleValid)
                    Text(handleValid ? "Shown on shared shelves. Letters, numbers, dots." : "Use letters, numbers and dots only.")
                        .font(.footnote)
                        .foregroundStyle(handleValid ? theme.palette.ink2 : theme.palette.error)
                }
                field("About me", text: $about)
                Toggle("Show my name on widgets", isOn: $showOnWidgets)
                    .font(.body).foregroundStyle(theme.palette.ink).tint(theme.palette.accent)
                tasteSection
            }
            .padding(.horizontal, Space.s20)
            .padding(.top, Space.s8)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Save", action: save)
                .buttonStyle(QsButtonStyle(priority: .primary))
                .disabled(!hasChanges || !handleValid)
                .padding(.horizontal, Space.s20)
                .padding(.top, Space.s12)
                .padding(.bottom, QsLayout.actionsAboveBottomLine)
                .background(theme.palette.bgEnd)
        }
        .background(theme.backdrop.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Profile photo", isPresented: $photoMenu, titleVisibility: .visible) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take photo") {
                    // Flow 4 › No camera access: explain and offer Settings instead of a dead end.
                    if AVCaptureDevice.authorizationStatus(for: .video) == .denied { cameraBlocked = true } else { takingPhoto = true }
                }
            }
            Button("Choose from library") { pickingLibrary = true }
            if !booksWithCovers.isEmpty { Button("Use a book cover") { choosingCover = true } }
            if photo != nil { Button("Remove photo", role: .destructive) { photo = nil } }
        }
        .photosPicker(isPresented: $pickingLibrary, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) { photo = image }
            }
        }
        .fullScreenCover(isPresented: $takingPhoto) { CameraCapture { photo = $0 } .ignoresSafeArea() }
        .sheet(isPresented: $choosingCover) {
            CoverPicker(books: booksWithCovers) { data in photo = UIImage(data: data) }
        }
        .alert("Allow camera access?", isPresented: $cameraBlocked) {
            Button("Not now", role: .cancel) {}
            Button("Open Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
        } message: {
            Text("Quiet Reading uses the camera only for your photo. It stays on this phone. You can also choose one from your library.")
        }
        // Flow 4 › Unsaved changes
        .alert("Discard your changes?", isPresented: $confirmDiscard) {
            Button("Keep editing", role: .cancel) {}
            Button("Discard", role: .destructive) { dismiss() }
        } message: {
            Text("Your profile stays as it was.")
        }
        .onAppear {
            name = savedName; handle = savedHandle; about = savedAbout; showOnWidgets = savedShowOnWidgets
            genres = Set(ReadingTaste.genreList); favourites = savedFavourites; avoid = savedAvoid; worlds = savedWorlds
            photo = Avatar.load(); originalPhoto = photo
            if startWithPhoto { photoMenu = true }
        }
    }

    /// Your reading taste (Kaja, 30 Nov): likes, dislikes and the worlds you love, so Astrid suggests better books.
    private var tasteSection: some View {
        VStack(alignment: .leading, spacing: Space.s16) {
            VStack(alignment: .leading, spacing: Space.s4) {
                Text("Your reading taste").font(theme.headline(22, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Optional. Astrid uses this to suggest books you’ll love. It stays on your phone.")
                    .font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            .padding(.top, Space.s16)
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Genres you enjoy").font(.footnote.weight(.medium)).foregroundStyle(theme.palette.ink2)
                FlowLayout {
                    ForEach(ExploreGenre.allCases) { g in
                        QsChip(title: g.title, isSelected: genres.contains(g)) {
                            if genres.contains(g) { genres.remove(g) } else { genres.insert(g) }
                        }
                    }
                }
            }
            longField("Books and authors you love", prompt: "Piranesi, Jane Austen…", text: $favourites)
            longField("Not for you", prompt: "Sad endings, horror…", text: $avoid)
            longField("Places, films and series you love", prompt: "Japan, Pride & Prejudice (1995)…", text: $worlds)
        }
        .padding(.bottom, Space.s24)
    }

    private func longField(_ label: LocalizedStringKey, prompt: LocalizedStringKey, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(theme.palette.ink2)
            TextField(prompt, text: text, axis: .vertical)
                .lineLimit(1...4)
                .font(.body)
                .padding(.horizontal, Space.s16).padding(.vertical, Space.s8)
                .frame(minHeight: Size.field)
                .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous)
                    .strokeBorder(theme.palette.lineStrong, lineWidth: Size.stroke))
                .accessibilityLabel(Text(label))
        }
    }

    private func field(_ label: LocalizedStringKey, text: Binding<String>, prefix: String? = nil, error: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: Space.s8) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(theme.palette.ink2)
            HStack(spacing: Space.s2) {
                if let prefix { Text(prefix).foregroundStyle(theme.palette.ink2) }
                TextField(label, text: text)
                    .textInputAutocapitalization(prefix == nil ? .words : .never)
                    .autocorrectionDisabled(prefix != nil)
            }
            .font(.body)
            .padding(.horizontal, Space.s16)
            .frame(minHeight: Size.field)
            .background(theme.palette.surface, in: RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radii.field, style: .continuous)
                .strokeBorder(error ? theme.palette.error : theme.palette.lineStrong, lineWidth: Size.stroke))
        }
    }

    private func save() {
        savedName = name.trimmingCharacters(in: .whitespaces)
        savedHandle = handle.trimmingCharacters(in: .whitespaces).lowercased()
        savedAbout = about.trimmingCharacters(in: .whitespaces)
        savedShowOnWidgets = showOnWidgets
        ReadingTaste.save(genres: ExploreGenre.allCases.filter(genres.contains))
        savedFavourites = favourites.trimmingCharacters(in: .whitespacesAndNewlines)
        savedAvoid = avoid.trimmingCharacters(in: .whitespacesAndNewlines)
        savedWorlds = worlds.trimmingCharacters(in: .whitespacesAndNewlines)
        if photo !== originalPhoto { Avatar.save(photo) }
        dismiss()   // saving is silent
    }
}

/// System camera for a quick photo (front for the profile, back for a book cover).
struct CameraCapture: UIViewControllerRepresentable {
    var front = true
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        AstridOverlay.shared.cameraOpened()   // Astrid's button stays out of the camera
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = front ? .front : .rear
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    static func dismantleUIViewController(_ picker: UIImagePickerController, coordinator: Coordinator) {
        AstridOverlay.shared.cameraClosed()
    }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraCapture
        init(_ parent: CameraCapture) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onPhoto(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// "Use a book cover" – pick one of your covers as the profile photo.
private struct CoverPicker: View {
    let books: [Book]
    let onPick: (Data) -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.s16) {
                Text("Use a book cover").font(theme.headline(22, relativeTo: .title2)).foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s12), count: 3), spacing: Space.s12) {
                    ForEach(books) { book in
                        Button {
                            if let data = book.coverData { onPick(data) }
                            dismiss()
                        } label: { BookCover(source: .data(book.coverData), title: book.title, width: nil) }
                            .buttonStyle(QsPressStyle())
                            .accessibilityLabel(book.title)
                    }
                }
            }
            .padding(Space.s20)
        }
        .background(theme.palette.surface.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(theme.radii.sheet)
    }
}
