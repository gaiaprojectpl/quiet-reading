import Foundation
#if canImport(ActivityKit)
import ActivityKit

/// Live Activity while reading (calm timer): the book on the Lock Screen, in the Dynamic Island and in StandBy.
/// Shared by the app (starts/ends it) and the widget extension (draws it).
nonisolated struct ReadingActivityAttributes: ActivityAttributes, Sendable {
    struct ContentState: Codable, Hashable, Sendable {
        /// When this reading session started (the timer counts from here, even when the phone is locked).
        var started: Date
        /// "p. 142 of 310" or "2 h 10 min of 10 h".
        var position: String
    }
    var title: String
    var author: String
    /// Theme accent as RRGGBB, so the activity matches the app.
    var accentHex: String
}
#endif
