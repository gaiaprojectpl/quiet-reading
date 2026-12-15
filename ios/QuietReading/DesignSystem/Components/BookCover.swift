import SwiftUI
import UIKit

/// A book cover at 2:3, with the theme's cover radius and soft shadow.
/// Without an image it shows a calm placeholder with the title (covers fill in later).
struct BookCover: View {
    enum Source {
        case data(Data?)
        case asset(String)
    }

    let source: Source
    var title: String = ""
    /// Fixed width (height = 1.5 × width), or nil to fill the available width (grid tiles).
    var width: CGFloat? = Size.coverM
    @Environment(\.theme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.radii.cover, style: .continuous)
        sized
            .clipShape(shape)
            .shadow(color: .black.opacity(0.16), radius: 4, x: 0, y: 3)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var sized: some View {
        if let width {
            content.frame(width: width, height: width * 1.5)
        } else {
            Color.clear
                .aspectRatio(2 / 3, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay { content }
        }
    }

    @ViewBuilder private var content: some View {
        switch source {
        case .asset(let name):
            Image(name).resizable().scaledToFill()
        case .data(let data):
            if let data {
                // Grid tiles (no fixed width) are at most about 260 pt tall.
                DecodedCover(data: data, px: CoverImageCache.pixels(forPointHeight: (width ?? 174) * 1.5)) { placeholder }
            } else {
                placeholder
            }
        }
    }

    private var placeholder: some View {
        ZStack {
            theme.palette.disabledBg
            Text(title)
                .font(.caption2)
                .foregroundStyle(theme.palette.ink2)
                .multilineTextAlignment(.center)
                .padding(Space.s4)
        }
    }
}

/// A saved cover, decoded in the background at the size it's shown and kept for the next redraw.
private struct DecodedCover<Placeholder: View>: View {
    let data: Data
    let px: Int
    @ViewBuilder var placeholder: Placeholder
    @State private var image: UIImage?

    var body: some View {
        // A cover decoded before shows straight away, with no placeholder flash in lists.
        let shown = image ?? CoverImageCache.shared.cached(data, px: px)
        ZStack {
            if let shown {
                Image(uiImage: shown).resizable().scaledToFill()
            } else {
                placeholder
            }
        }
        .task(id: data) { image = await CoverImageCache.shared.image(data, px: px) }
    }
}
