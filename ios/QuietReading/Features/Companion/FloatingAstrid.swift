import SwiftUI
import UIKit

/// Astrid's button on every screen (Kaja, 12 Dec 2026): it floats in its own see-through window above the app,
/// so it shows over sheets and full-screen flows too (Update page, Finished, Add a book, Plus…).
/// It starts in the bottom-right corner; the reader can drag it anywhere, and on release it glides to the nearest
/// side at the height they chose. The spot is remembered. Taps pass through the window everywhere except the button
/// (and whatever the window presents: Astrid's chat and the Plus screen open from here).
/// Hidden during onboarding, in Astrid's chat, on the camera, and when the open iPhone Duo / foldable shows the side rail
/// (there the button docks in the rail instead).
@MainActor
final class AstridOverlay {
    static let shared = AstridOverlay()

    private var window: PassthroughWindow?
    private var host: UIHostingController<AnyView>?
    /// What the floating layer watches: camera screens open, the keyboard, and whether the splash has finished.
    let state = AstridOverlayState()

    private init() {
        // The button never sits on the keyboard: it steps aside while typing.
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.keyboardUp = true }
        }
        nc.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.state.keyboardUp = false }
        }
    }
    /// The button's frame in window points, kept by the SwiftUI layer for hit testing.
    var buttonFrame: CGRect = .zero

    /// The phone's safe area (status bar, home indicator), from Astrid's window.
    var safeInsets: UIEdgeInsets { window?.safeAreaInsets ?? .zero }

    func cameraOpened() { state.cameraCount += 1 }
    func cameraClosed() { state.cameraCount = max(0, state.cameraCount - 1) }

    /// Creates the window once, then swaps in fresh content (theme, environment) on every call.
    func show(_ content: AnyView) {
        if let host {
            host.rootView = content
            return
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            // No scene yet (very first moment of launch): try again shortly.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.show(content) }
            return
        }
        let window = PassthroughWindow(windowScene: scene)
        window.frame = scene.coordinateSpace.bounds
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        window.isActive = { [weak self] point in self?.buttonFrame.contains(point) ?? false }
        self.window = window
        self.host = host
    }
}

@Observable
final class AstridOverlayState {
    /// Camera screens currently open (each hides the button while it's up).
    var cameraCount = 0
    /// The splash has finished (the button appears with the app, not over the splash).
    var launched = false
    /// The keyboard is open (the button hides so it never covers keys).
    var keyboardUp = false
}

/// A window that only catches touches on Astrid's button, or on anything it presents (the chat, Plus).
final class PassthroughWindow: UIWindow {
    var isActive: (CGPoint) -> Bool = { _ in false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if rootViewController?.presentedViewController != nil { return super.hitTest(point, with: event) }
        return isActive(point) ? super.hitTest(point, with: event) : nil
    }
}

/// Where the reader left Astrid: a side and a height (0 = top of the free area, 1 = the default bottom spot).
nonisolated enum AstridSpot {
    static let sideKey = "astridSide"     // "right" (default) or "left"
    static let heightKey = "astridHeight" // 0…1, or missing = default corner

    static func reset() {
        UserDefaults.standard.removeObject(forKey: sideKey)
        UserDefaults.standard.removeObject(forKey: heightKey)
    }
}

/// The SwiftUI layer inside Astrid's window: the draggable button plus her chat and the Plus screen.
struct FloatingAstridLayer: View {
    /// False when the open Duo / foldable shows the side rail: there the button docks in the rail.
    let allowed: Bool
    /// The chat opens here as a full-screen page, except on the open Duo (there it's the right-hand page in RootView).
    let chatFullScreen: Bool
    @Environment(CompanionStore.self) private var companion
    @Environment(PlusAccess.self) private var plus
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AstridSpot.sideKey) private var side = "right"
    @AppStorage(AstridSpot.heightKey) private var height = 1.0
    @State private var drag: CGSize = .zero
    @State private var dragging = false
    @State private var showPlus = false
    @AppStorage(OnboardingStorage.key) private var onboardingDone = false
    private var overlay: AstridOverlayState { AstridOverlay.shared.state }

    /// Hidden during onboarding, over the splash, in Astrid's chat, on the camera, while the keyboard is open
    /// and where a screen asks (`buttonHidden`).
    private var visible: Bool {
        allowed && onboardingDone && overlay.launched && overlay.cameraCount == 0 && !overlay.keyboardUp && !companion.isOpen && !companion.buttonHidden
    }

    private let size: CGFloat = 56

    var body: some View {
        GeometryReader { geo in
            let area = freeArea(geo)
            let rest = restingCenter(in: area)
            let center = CGPoint(x: rest.x + drag.width, y: rest.y + drag.height)
            ZStack(alignment: .topLeading) {
                Color.clear
                // Always in place and faded in/out: in this separate window, views added later don't draw.
                CompanionButton(onTap: open)
                        .scaleEffect(dragging && !reduceMotion ? 1.08 : 1)
                        .position(center)
                        .highPriorityGesture(
                            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                                .onChanged { value in
                                    if !dragging { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                                    dragging = true
                                    drag = value.translation
                                }
                                .onEnded { value in
                                    let x = rest.x + value.translation.width
                                    let y = min(max(rest.y + value.translation.height, area.minY + size / 2), area.maxY - size / 2)
                                    let newSide = x < geo.size.width / 2 ? "left" : "right"
                                    let newHeight = Double((y - size / 2 - area.minY) / max(1, area.height - size))
                                    withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.8)) {
                                        side = newSide
                                        height = min(max(newHeight, 0), 1)
                                        drag = .zero
                                        dragging = false
                                    }
                                }
                        )
                        .accessibilityAction(named: side == "right" ? "Move to the left side" : "Move to the right side") {
                            side = side == "right" ? "left" : "right"
                        }
                        .accessibilityAction(named: "Move back to the corner") { AstridSpot.reset(); side = "right"; height = 1 }
                        .opacity(visible ? 1 : 0)
                        .allowsHitTesting(visible)
                        .accessibilityHidden(!visible)
                        .animation(reduceMotion ? nil : .easeOut(duration: Motion.base), value: visible)
                        // Touches reach the button only where it is, and only while it shows.
                        .onChange(of: center) { _, c in AstridOverlay.shared.buttonFrame = visible ? frame(c) : .zero }
                        .onChange(of: visible) { _, v in AstridOverlay.shared.buttonFrame = v ? frame(center) : .zero }
                        .onAppear { AstridOverlay.shared.buttonFrame = visible ? frame(center) : .zero }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
        .fullScreenCover(isPresented: Binding(get: { companion.isOpen && chatFullScreen },
                                              set: { if !$0 { companion.isOpen = false } })) {
            CompanionScreen().modifier(QsNotificationHost()).duoCover()
        }
        .fullScreenCover(isPresented: $showPlus) { PlusView().duoCover() }
    }

    private func open() {
        // Astrid is part of Plus (and of the free week). Without it, the button opens the Plus screen.
        if plus.isUnlocked { companion.isOpen = true } else { showPlus = true }
    }

    private func frame(_ c: CGPoint) -> CGRect {
        CGRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size)
    }

    /// Where the button may sit: inside the safe area, 20 pt from the sides, below the status bar and above
    /// where the tab bar is (its default spot: 16 pt above the tab bar, as before).
    private func freeArea(_ geo: GeometryProxy) -> CGRect {
        let w = AstridOverlay.shared.safeInsets
        let insets = EdgeInsets(top: w.top, leading: w.left, bottom: w.bottom, trailing: w.right)
        let top = insets.top + Space.s16
        let bottom = geo.size.height - insets.bottom - Self.tabBarHeight - Space.s16
        return CGRect(x: insets.leading + Space.s20, y: top,
                      width: geo.size.width - insets.leading - insets.trailing - Space.s40, height: max(size, bottom - top))
    }

    private func restingCenter(in area: CGRect) -> CGPoint {
        let x = side == "left" ? area.minX + size / 2 : area.maxX - size / 2
        let y = area.minY + size / 2 + CGFloat(height) * (area.height - size)
        return CGPoint(x: x, y: y)
    }

    /// The tab bar's height above the home indicator (icons, labels and padding).
    static let tabBarHeight: CGFloat = 79
}
