import WidgetKit
import SwiftUI

/// Plus · Large · Book nook (PRD: "a decorative nook that fills as you read"): your latest finished books as
/// spines on a shelf, with a decoration for every 5 books (candle, cat, fairy lights, moon lamp). Nothing to lose.
struct BookNookWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BookNook", provider: SnapshotProvider()) { entry in
            BookNookView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Book nook · Plus")
        .description("A cosy shelf that fills as you finish books, with a decoration every 5 books.")
        .supportedFamilies([.systemLarge])
    }
}

private struct BookNookView: View {
    let snapshot: WidgetSnapshot

    var body: some View {
        if !snapshot.isPlus {
            ThemedWidget(snapshot: snapshot) { NookLocked() }.widgetURL(WidgetLink.plus)
        } else {
            ThemedWidget(snapshot: snapshot) { NookContent(snapshot: snapshot) }.widgetURL(WidgetLink.stats)
        }
    }
}

private struct NookLocked: View {
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s4) {
            Image(systemName: "crown").foregroundStyle(theme.palette.accentInk).accessibilityHidden(true)
            Spacer(minLength: 0)
            Text("A Plus widget").font(theme.headline(16, relativeTo: .headline)).foregroundStyle(theme.palette.ink)
            Text("Tap to see Quiet Reading Plus.").font(.caption2).foregroundStyle(theme.palette.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct NookContent: View {
    let snapshot: WidgetSnapshot
    @Environment(\.theme) private var theme

    private var finished: Int { snapshot.finishedTotal ?? 0 }
    private var unlocked: [BookNook.Decoration] { BookNook.unlocked(finished: finished) }
    private func has(_ id: String) -> Bool { unlocked.contains { $0.id == id } }

    private func spineColor(_ hex: String, _ i: Int) -> Color {
        if let v = UInt32(hex, radix: 16), !hex.isEmpty { return Color(hex: v) }
        let p = theme.palette
        return [p.accent, p.chart2, p.tintStrong, p.accentPressed, p.chart3][i % 5]
    }

    var body: some View {
        let p = theme.palette
        VStack(alignment: .leading, spacing: Space.s8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Your book nook").font(theme.headline(18, relativeTo: .headline)).foregroundStyle(p.ink)
                Spacer()
                if has("lights") {
                    Image(systemName: "sparkles").foregroundStyle(p.tintStrong).accessibilityHidden(true)
                }
            }
            Spacer(minLength: 0)
            // Top shelf: decorations.
            HStack(alignment: .bottom, spacing: Space.s16) {
                if has("lamp") { decoration("moon.stars", p.accentInk, size: 30) }
                Spacer()
                if has("candle") { decoration("flame", p.tintStrong, size: 24) }
            }
            .frame(height: 36)
            plank
            // Lower shelf: the latest spines, and the cat curled up at the end.
            HStack(alignment: .bottom, spacing: 3) {
                let spines = snapshot.spines ?? []
                ForEach(Array(spines.prefix(14).enumerated()), id: \.offset) { i, hex in
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(spineColor(hex, i))
                        .frame(width: CGFloat([14, 18, 12, 16, 20][i % 5]), height: CGFloat([78, 92, 70, 86, 96][i % 5]))
                        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.35)).frame(height: 2).padding(.top, 10) }
                }
                if spines.isEmpty {
                    Text("Finished books gather here.").font(.caption).foregroundStyle(p.ink2).frame(height: 70)
                }
                Spacer(minLength: 0)
                if has("cat") { decoration("cat", p.ink2, size: 30) }
            }
            plank
            Text(caption).font(.caption2).foregroundStyle(p.ink2).lineLimit(2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Your book nook: \(finished) books finished. Decorations: \(unlocked.isEmpty ? String(localized: "none yet") : unlocked.map(\.name).joined(separator: ", ")). \(caption)"))
    }

    private var plank: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(theme.palette.tintStrong)
            .frame(height: 6)
            .accessibilityHidden(true)
    }

    private func decoration(_ symbol: String, _ color: Color, size: CGFloat) -> some View {
        Image(systemName: symbol).font(.system(size: size * 0.7)).foregroundStyle(color)
            .frame(width: size, height: size).accessibilityHidden(true)
    }

    private var caption: String {
        if let next = BookNook.next(finished: finished) {
            let left = next.at - finished
            return left == 1 ? String(localized: "One more book and a \(next.name.lowercased()) joins your nook.")
                             : String(localized: "\(left) more books and a \(next.name.lowercased()) joins your nook.")
        }
        return String(localized: "Your nook is complete. \(finished) books and counting.")
    }
}

#Preview(as: .systemLarge) { BookNookWidget() } timeline: { SnapshotEntry(date: .now, snapshot: .preview) }
