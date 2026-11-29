import ActivityKit
import WidgetKit
import SwiftUI

/// Live Activity while reading: book, a calm counting timer and Stop (opens the page update with the minutes).
/// Lock Screen, Dynamic Island and StandBy. No sounds, no alerts.
struct ReadingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReadingActivityAttributes.self) { context in
            LockView(context: context)
                .activityBackgroundTint(Color(.systemBackground).opacity(0.85))
                .widgetURL(URL(string: "quietreading://timer-stop"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "book").foregroundStyle(accent(context)).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.started...Date.distantFuture, countsDown: false)
                        .monospacedDigit().font(.title3).frame(maxWidth: 90, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(context.attributes.title).font(.headline).lineLimit(1)
                            Text(context.state.position).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Link(destination: URL(string: "quietreading://timer-stop")!) {
                            Text("Stop").font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .background(accent(context), in: Capsule())
                                .foregroundStyle(.white)
                        }
                        .accessibilityLabel("Stop reading and update my page")
                    }
                }
            } compactLeading: {
                Image(systemName: "book").foregroundStyle(accent(context))
            } compactTrailing: {
                Text(timerInterval: context.state.started...Date.distantFuture, countsDown: false)
                    .monospacedDigit().frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "book").foregroundStyle(accent(context))
            }
            .widgetURL(URL(string: "quietreading://timer-stop"))
        }
    }

    private func accent(_ context: ActivityViewContext<ReadingActivityAttributes>) -> Color {
        UInt32(context.attributes.accentHex, radix: 16).map { Color(hex: $0) } ?? .green
    }

    private struct LockView: View {
        let context: ActivityViewContext<ReadingActivityAttributes>
        var body: some View {
            let tint = UInt32(context.attributes.accentHex, radix: 16).map { Color(hex: $0) } ?? .green
            HStack(spacing: 14) {
                Image(systemName: "book").font(.title2).foregroundStyle(tint).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Reading").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                    Text(context.state.position).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text(timerInterval: context.state.started...Date.distantFuture, countsDown: false)
                        .monospacedDigit().font(.title3.weight(.medium)).multilineTextAlignment(.trailing)
                    Link(destination: URL(string: "quietreading://timer-stop")!) {
                        Text("Stop").font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .background(tint, in: Capsule()).foregroundStyle(.white)
                    }
                    .accessibilityLabel("Stop reading and update my page")
                }
            }
            .padding(16)
            .accessibilityElement(children: .contain)
        }
    }
}
