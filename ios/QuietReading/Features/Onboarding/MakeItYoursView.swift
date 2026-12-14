import SwiftUI

/// Figma › 1.2 · Step 10 "Make it yours" (was "Your preferences", Kaja 14 Dec 2026): name, @name, goal and one of the
/// two free themes. The theme applies the moment it's tapped, so the reader sees it straight away.
struct MakeItYoursView: View {
    let onContinue: () -> Void
    @Environment(\.theme) private var theme
    @AppStorage(ProfileKeys.name) private var name = ""
    @AppStorage(ProfileKeys.handle) private var handle = ""
    @AppStorage(ProfileKeys.goal) private var goal = 0
    @AppStorage(ThemeStorage.key) private var chosenTheme: ThemeID = .lamplight
    @State private var nameDraft = ""
    @State private var handleDraft = ""
    @State private var handleTouched = false
    @State private var goalDraft = ""

    private static let freeThemes: [ThemeID] = [.lamplight, .morningPages]
    private var handleProblem: String? { handleDraft.isEmpty ? nil : Handle.problem(Handle.clean(handleDraft)) }

    var body: some View {
        OnboardingPage(spacing: Space.s16) {
            OnboardingTitle(text: "Make it yours")
            QsTextField(label: "Your name", text: $nameDraft, capitalization: .words)
                .onChange(of: nameDraft) { _, new in if !handleTouched { handleDraft = Handle.make(from: new) } }
            VStack(alignment: .leading, spacing: Space.s4) {
                QsTextField(label: "Your @name", text: Binding(get: { handleDraft }, set: { handleDraft = $0; handleTouched = true }),
                            capitalization: .never)
                Text(handleProblem ?? String(localized: "Friends find you by it. Change it in Profile any time."))
                    .font(.footnote).foregroundStyle(handleProblem == nil ? theme.palette.ink2 : theme.palette.error)
            }
            VStack(alignment: .leading, spacing: Space.s4) {
                QsTextField(label: "Yearly reading goal (optional)", text: $goalDraft, prompt: "For example 24", keyboard: .numberPad)
                Text("You can change or turn it off any time.").font(.footnote).foregroundStyle(theme.palette.ink2)
            }
            VStack(alignment: .leading, spacing: Space.s8) {
                Text("Theme").font(.subheadline.weight(.semibold)).foregroundStyle(theme.palette.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Self.freeThemes, id: \.self) { t in
                    Button {
                        withAnimation(.easeInOut(duration: Motion.base)) { chosenTheme = t }
                    } label: {
                        HStack(spacing: Space.s12) {
                            Image(systemName: chosenTheme == t ? "largecircle.fill.circle" : "circle")
                                .font(.title3)
                                .foregroundStyle(chosenTheme == t ? theme.palette.accent : theme.palette.lineStrong)
                                .accessibilityHidden(true)
                            Text(t.displayName).font(.body).foregroundStyle(theme.palette.ink)
                            Spacer()
                        }
                        .frame(minHeight: Size.touchIos)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosenTheme == t ? [.isButton, .isSelected] : .isButton)
                }
                Text("It changes straight away, so you can see it. More themes come with Plus.")
                    .font(.footnote).foregroundStyle(theme.palette.ink2)
            }
        } actions: {
            Button("Continue") { save(); onContinue() }
                .buttonStyle(QsButtonStyle(priority: .primary))
                .disabled(handleProblem != nil)
        }
        .onAppear {
            nameDraft = name
            if handle.isEmpty { handleDraft = Handle.make(from: name) } else { handleDraft = handle; handleTouched = true }
            goalDraft = goal > 0 ? String(goal) : ""
            if !Self.freeThemes.contains(chosenTheme) { chosenTheme = .lamplight }
        }
    }

    private func save() {
        name = nameDraft.trimmingCharacters(in: .whitespaces)
        let h = Handle.clean(handleDraft)
        handle = h.isEmpty ? Handle.make(from: name) : h
        goal = Int(goalDraft.filter(\.isNumber)) ?? 0
    }
}
