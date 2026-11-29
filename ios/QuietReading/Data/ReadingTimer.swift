import Foundation
import Observation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// The calm reading timer (Functionalities P3.6): start in a book's details, it keeps counting when the phone
/// locks (it stores the start time, not ticks), shows as a Live Activity, and on Stop the page update opens with
/// the minutes filled in, so "time left" comes from the reader's own pace. No sounds, no pressure.
@MainActor @Observable
final class ReadingTimer {
    static let shared = ReadingTimer()
    private static let startKey = "readingTimerStart", bookKey = "readingTimerBook"

    private(set) var started: Date?
    /// The book's title + author key ("matchKey"), so the right book opens after Stop.
    private(set) var bookKey: String?
    /// Set when the reader taps Stop (app or Live Activity): the book whose update panel should open, with minutes.
    var finished: (bookKey: String, minutes: Int)?

    private init() {
        let d = UserDefaults.standard
        if let t = d.object(forKey: Self.startKey) as? Date { started = t; bookKey = d.string(forKey: Self.bookKey) }
    }

    func isRunning(for book: Book) -> Bool { started != nil && bookKey == book.matchKey }
    var isRunning: Bool { started != nil }

    func start(_ book: Book, accentHex: String) {
        if isRunning { stop(open: false) }
        let now = Date.now
        started = now; bookKey = book.matchKey
        UserDefaults.standard.set(now, forKey: Self.startKey)
        UserDefaults.standard.set(book.matchKey, forKey: Self.bookKey)
        #if canImport(ActivityKit)
        if ActivityAuthorizationInfo().areActivitiesEnabled {
            let attributes = ReadingActivityAttributes(title: book.title, author: book.author, accentHex: accentHex)
            let state = ReadingActivityAttributes.ContentState(started: now, position: book.position())
            _ = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil))
        }
        #endif
    }

    /// Stops the timer; `open` asks the app to show the page update with the minutes read.
    func stop(open: Bool = true) {
        guard let started else { return }
        let minutes = max(1, Int((Date.now.timeIntervalSince(started) / 60).rounded()))
        if open, let key = bookKey { finished = (key, minutes) }
        self.started = nil
        bookKey = nil
        UserDefaults.standard.removeObject(forKey: Self.startKey)
        UserDefaults.standard.removeObject(forKey: Self.bookKey)
        #if canImport(ActivityKit)
        Task {
            for activity in Activity<ReadingActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        #endif
    }
}
