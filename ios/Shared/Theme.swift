import SwiftUI

nonisolated enum ThemeStorage {
    static let key = "themeID"
    /// In-app High contrast switch (App theme › Accessibility), on top of the system setting.
    static let forceHighContrast = "forceHighContrast"

    /// The 30 Nov 2026 redesign renamed the four themes. A reader who chose one keeps the theme in the same place:
    /// Peach & Sage → Lamplight, Clay & Cream → Morning Pages, Blush & Ivory → Sea Glass, Lavender & Mist → Stone & Ink.
    static func migrateRenamedThemes(_ defaults: UserDefaults = .standard) {
        let renamed = ["peachSage": "lamplight", "clayCream": "morningPages", "blushIvory": "seaGlass", "lavenderMist": "stoneInk"]
        if let old = defaults.string(forKey: key), let new = renamed[old] { defaults.set(new, forKey: key) }
    }
}

nonisolated struct ThemeKey: EnvironmentKey {
    static let defaultValue: ThemeID = .lamplight
}

extension EnvironmentValues {
    /// The active, already-resolved theme. Read colours as `theme.palette.ink` etc.
    nonisolated var theme: ThemeID {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

extension ThemeID {
    /// Accent as "RRGGBB" (for the Live Activity, which can't read the theme).
    var accentHex: String {
        let c = UIColor(palette.accent)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }

    /// Page background (redesign 30 Nov 2026): a soft vertical gradient from `bg` at the top to `bgEnd` at the bottom.
    var backdrop: LinearGradient {
        LinearGradient(colors: [palette.bg, palette.bgEnd], startPoint: .top, endPoint: .bottom)
    }

    /// Serif heading font of the theme (bundled in Resources/Fonts, registered by `QsFonts`).
    /// Scales with Dynamic Type.
    func headline(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom(headFont.family, size: size, relativeTo: style).weight(headFont.weight)
    }
}
