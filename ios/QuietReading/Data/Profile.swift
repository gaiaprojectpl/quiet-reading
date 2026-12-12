import SwiftUI
import UserNotifications
import SwiftData
import StoreKit

/// The reader's profile, kept on this phone (accounts and sync come later).
nonisolated enum ProfileKeys {
    static let name = "profileName"
    static let handle = "profileHandle"
    static let about = "profileAbout"
    static let showOnWidgets = "profileShowOnWidgets"
    static let goal = "readingGoal"
    static let reminderOn = "reminderOn"
    static let reminderMinutes = "reminderMinutes"     // minutes after midnight
    static let appIcon = "appIcon"
    static let lastImport = "lastImportDate"
    static let lastImportSource = "lastImportSource"
    static let monthlyRecap = "monthlyRecap"
    /// Reading hand (Flow 4): left = panes and Pencil margins swap sides (margin notes, Astrid on the Duo).
    static let leftHanded = "writingHandLeft"
}

/// What the reader likes, in their own words (Profile › Your reading taste, or Astrid's first chat).
/// Kept on this phone; Astrid uses it to suggest better books. Every part is optional.
nonisolated enum ReadingTaste {
    static let genres = "tasteGenres"        // ExploreGenre raw values, comma-separated
    static let favourites = "tasteFavourites" // books and authors they love
    static let avoid = "tasteAvoid"          // what they'd rather not read
    static let worlds = "tasteWorlds"        // places they'd love to visit, films and series they love
    /// Astrid has asked once (answered or skipped), so she doesn't ask again.
    static let asked = "tasteAsked"

    private static var d: UserDefaults { .standard }
    static var genreList: [ExploreGenre] {
        (d.string(forKey: genres) ?? "").split(separator: ",").compactMap { ExploreGenre(rawValue: String($0)) }
    }
    static func text(_ key: String) -> String? { d.string(forKey: key).flatMap { $0.isEmpty ? nil : $0 } }
    static var isEmpty: Bool { genreList.isEmpty && text(favourites) == nil && text(avoid) == nil && text(worlds) == nil }

    /// One short paragraph for Astrid's instructions.
    static var summary: String? {
        var parts: [String] = []
        if !genreList.isEmpty { parts.append("Genres they enjoy: " + genreList.map { $0.title.lowercased() }.joined(separator: ", ") + ".") }
        if let f = text(favourites) { parts.append("Books and authors they love: \(f).") }
        if let a = text(avoid) { parts.append("They'd rather not read: \(a). Never suggest books like that.") }
        if let w = text(worlds) { parts.append("Places, films and series they love: \(w). Books set there or with that feeling may suit them.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// Genres named in free text ("I love fantasy and cosy mysteries").
    static func genres(in text: String) -> [ExploreGenre] {
        let l = text.lowercased()
        return ExploreGenre.allCases.filter { g in l.contains(g.title.lowercased()) || g.matchWordsPublic.contains { l.contains($0) } }
    }

    static func save(genres g: [ExploreGenre]) { d.set(g.map(\.rawValue).joined(separator: ","), forKey: genres) }
}

/// Profile photo stored as a small JPEG in Application Support.
enum Avatar {
    private static var url: URL {
        URL.applicationSupportDirectory.appending(path: "avatar.jpg")
    }

    static func load() -> UIImage? {
        (try? Data(contentsOf: url)).flatMap(UIImage.init(data:))
    }

    static func save(_ image: UIImage?) {
        try? FileManager.default.createDirectory(at: URL.applicationSupportDirectory, withIntermediateDirectories: true)
        if let data = image?.coverJPEG() { try? data.write(to: url) } else { try? FileManager.default.removeItem(at: url) }
    }
}

/// "Still with Anne of Green Gables?" – one gentle reminder a day, never more.
enum ReminderScheduler {
    static let id = "daily-reminder"

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func schedule(minutes: Int, book: Book?) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        let content = UNMutableNotificationContent()
        if let book {
            content.title = String(localized: "Still with \(book.title)?")
            content.body = book.currentPage > 0
                ? String(localized: "You were on page \(book.currentPage). Tap to update.")
                : String(localized: "Tap to add your page.")
        } else {
            content.title = String(localized: "A quiet moment to read?")
            content.body = String(localized: "Your shelf is here when you are.")
        }
        var time = DateComponents()
        time.hour = minutes / 60
        time.minute = minutes % 60
        // Tap → page update; touch and hold → Update · Finished (Flow 3 › Reminder notification).
        content.categoryIdentifier = book == nil ? "" : NotificationTaps.reminderCategory
        content.userInfo = ["link": book == nil ? "quietreading://add" : "quietreading://update-current"]
        let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func cancel() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    /// Keeps the reminder about the book read most recently (and its latest page), if the reminder is on.
    static func refresh(book: Book?) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: ProfileKeys.reminderOn) else { return }
        let minutes = defaults.object(forKey: ProfileKeys.reminderMinutes) as? Int ?? 20 * 60 + 30
        schedule(minutes: minutes, book: book)
    }
}

/// Flow 8 › Monthly recap notification: on the 1st at 9:00, a short look back at the month.
/// Off by default (calm, no pushy notifications); rescheduled whenever the reading changes.
enum RecapScheduler {
    static let id = "monthly-recap"

    static func update(books: [Book]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard UserDefaults.standard.bool(forKey: ProfileKeys.monthlyRecap) else { return }
        let cal = Calendar.current
        let now = Date.now
        let month = books.filter { $0.status == .read && $0.dateFinished.map { cal.isDate($0, equalTo: now, toGranularity: .month) } == true }
        let pagesRead = books.flatMap(\.sessions).filter { cal.isDate($0.date, equalTo: now, toGranularity: .month) }
            .reduce(0) { $0 + max(0, $1.toPage - $1.fromPage) }
        let pages = max(pagesRead, month.compactMap(\.pageCount).reduce(0, +))
        guard !month.isEmpty || pages > 0,
              let next = cal.date(byAdding: .month, value: 1, to: cal.dateInterval(of: .month, for: now)!.start) else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Your \(now.formatted(.dateTime.month(.wide))) in books is ready")
        var parts: [String] = []
        if !month.isEmpty { parts.append(month.count == 1 ? String(localized: "1 book") : String(localized: "\(month.count) books")) }
        if pages > 0 { parts.append(String(localized: "\(pages.formatted()) pages")) }
        if let fav = month.compactMap({ $0.stars ?? $0.rating.map(Double.init) }).max(), fav >= 4 {
            parts.append(String(localized: "one \(fav.formatted(.number.precision(.fractionLength(0...1))))-star favourite"))
        }
        content.body = ListFormatter.localizedString(byJoining: parts) + "."
        content.userInfo = ["link": "quietreading://year"]
        var when = cal.dateComponents([.year, .month, .day], from: next)
        when.hour = 9
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }
}

/// Export (GDPR): books and quotes as CSV files the reader can save or share.
enum DataExport {
    static func files(books: [Book]) -> [URL] {
        func esc(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let date = ISO8601DateFormatter()
        var csv = "Title,Author,ISBN13,Number of Pages,Shelf,Current Page,Date Added,Date Finished,My Rating,Moods,Bookshelves\n"
        for b in books {
            csv += [esc(b.title), esc(b.author), esc(b.isbn ?? ""), b.pageCount.map(String.init) ?? "", esc(b.status.shelfName),
                    String(b.currentPage), date.string(from: b.dateAdded), b.dateFinished.map(date.string) ?? "",
                    (b.stars ?? b.rating.map(Double.init)).map { String($0) } ?? "", esc(b.moods.joined(separator: "; ")), esc(b.shelves.joined(separator: ", "))]
                .joined(separator: ",") + "\n"
        }
        var quotes = "Book,Author,Quote,Page,Feeling,Date\n"
        for b in books { for q in b.quotes {
            quotes += [esc(b.title), esc(b.author), esc(q.text), q.page.map(String.init) ?? "", esc(q.mood ?? ""), date.string(from: q.date)]
                .joined(separator: ",") + "\n"
        } }
        let dir = URL.temporaryDirectory
        let booksURL = dir.appending(path: "Quiet Reading – books.csv")
        let quotesURL = dir.appending(path: "Quiet Reading – quotes.csv")
        try? csv.write(to: booksURL, atomically: true, encoding: .utf8)
        try? quotes.write(to: quotesURL, atomically: true, encoding: .utf8)
        return [booksURL, quotesURL]
    }
}

/// Plus (one-time purchase, StoreKit 2): one price, $9.99 once, for everything (Kaja, 7 Dec 2026).
/// Everyone gets 7 free days first: no card, nothing renews. After the trial the free app keeps working
/// and Plus features pause until bought. Astrid, Plus themes and icons, big widgets and Patterns check it.
/// The price always comes from the App Store (`displayPrice`), never from the app.
@Observable
final class PlusAccess {
    static let productID = "app.quietreading.plus"
    static let trialDays = 7

    enum StoreState: Equatable { case loading, ready(price: String), unavailable }
    enum PurchaseResult { case unlocked, cancelled, pending, failed }
    enum RestoreResult { case restored, nothing, failed }
    enum Trial: Equatable { case notStarted, active(daysLeft: Int, ends: Date), ended }

    /// Bought (or restored). Stored under the old key so earlier purchases carry over.
    var isPurchased: Bool {
        didSet {
            UserDefaults.standard.set(isPurchased, forKey: "plusUnlocked")
            if isPurchased { cancelTrialReminders() }
        }
    }
    /// When the 7 free days started (nil = not yet). One trial per phone.
    private(set) var trialStart: Date? {
        didSet { UserDefaults.standard.set(trialStart, forKey: "plusTrialStart") }
    }
    /// Refreshed when the app comes back to the front, so the trial ends on time.
    var now = Date.now

    /// Plus features are on: bought, or inside the free week.
    var isUnlocked: Bool {
        if isPurchased { return true }
        if case .active = trial { return true }
        return false
    }

    var trial: Trial {
        guard let trialStart else { return .notStarted }
        let ends = trialStart.addingTimeInterval(TimeInterval(Self.trialDays) * 86_400)
        guard now < ends else { return .ended }
        let days = Int((ends.timeIntervalSince(now) / 86_400).rounded(.up))
        return .active(daysLeft: max(1, days), ends: ends)
    }

    /// "Your free week has ended" shows once, the first time the app opens after it ends.
    var trialEndedSeen: Bool {
        didSet { UserDefaults.standard.set(trialEndedSeen, forKey: "plusTrialEndedSeen") }
    }
    /// Set to show the Plus screen from anywhere (theme, icon, widgets).
    var showPaywall = false
    /// A Plus theme the reader is trying on (Flow 5 › Live preview). Not saved.
    var previewTheme: ThemeID?
    private(set) var store: StoreState = .loading
    private(set) var isBusy = false

    private var product: Product?
    private var updates: Task<Void, Never>?

    init() {
        isPurchased = UserDefaults.standard.bool(forKey: "plusUnlocked")
        trialStart = UserDefaults.standard.object(forKey: "plusTrialStart") as? Date
        trialEndedSeen = UserDefaults.standard.bool(forKey: "plusTrialEndedSeen")
        #if DEBUG
        // Test builds: `-qsPlus YES|NO` sets Plus and keeps it for later launches (so widgets match).
        if UserDefaults.standard.object(forKey: "qsPlus") != nil {
            isPurchased = UserDefaults.standard.bool(forKey: "qsPlus")
            UserDefaults.standard.set(isPurchased, forKey: "plusUnlocked")
        }
        // `-qsTrial none | new | day6 | ended` sets the free week (day6 = 2 days left).
        switch UserDefaults.standard.string(forKey: "qsTrial") {
        case "none": trialStart = nil; trialEndedSeen = false
        case "new": trialStart = .now; trialEndedSeen = false
        case "day6": trialStart = .now.addingTimeInterval(-5.2 * 86_400); trialEndedSeen = false
        case "ended": trialStart = .now.addingTimeInterval(-8 * 86_400); trialEndedSeen = false
        default: break
        }
        #endif
        // Purchases approved later (Ask to Buy), refunds and purchases on another device.
        updates = Task { [weak self] in
            for await result in StoreKit.Transaction.updates { self?.apply(result) }
        }
        Task { await refreshEntitlement() }
    }

    func loadProduct() async {
        if case .ready = store, product != nil || Self.stub != nil { return }
        store = .loading
        #if DEBUG
        if let stub = Self.stub {
            try? await Task.sleep(for: .milliseconds(400))
            store = stub == "none" ? .unavailable : .ready(price: "$9.99")
            return
        }
        #endif
        // Give the store 8 seconds, then offer a way out.
        let loaded = await withTaskGroup(of: Product?.self) { group in
            group.addTask { try? await Product.products(for: [Self.productID]).first }
            group.addTask { try? await Task.sleep(for: .seconds(8)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        product = loaded
        store = loaded.map { .ready(price: $0.displayPrice) } ?? .unavailable
    }

    func purchase() async -> PurchaseResult {
        isBusy = true
        defer { isBusy = false }
        #if DEBUG
        if let stub = Self.stub {
            try? await Task.sleep(for: .seconds(1))
            switch stub {
            case "fail": return .failed
            case "pending": return .pending
            default: isPurchased = true; return .unlocked
            }
        }
        #endif
        guard let product else { return .failed }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else { return .failed }
                await transaction.finish()
                isPurchased = true
                return .unlocked
            case .pending: return .pending
            case .userCancelled: return .cancelled
            @unknown default: return .failed
            }
        } catch {
            return .failed
        }
    }

    func restore() async -> RestoreResult {
        isBusy = true
        defer { isBusy = false }
        #if DEBUG
        if let stub = Self.stub {
            try? await Task.sleep(for: .seconds(1))
            if stub == "restore" { isPurchased = true; return .restored }
            return .nothing
        }
        #endif
        do { try await AppStore.sync() } catch { return .failed }
        await refreshEntitlement()
        return isPurchased ? .restored : .nothing
    }

    private func refreshEntitlement() async {
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                isPurchased = true
            }
        }
    }

    private func apply(_ result: VerificationResult<StoreKit.Transaction>) {
        guard case .verified(let t) = result, t.productID == Self.productID else { return }
        isPurchased = t.revocationDate == nil
        Task { await t.finish() }
    }

    // MARK: Free week

    /// Starts the 7 free days (no store, no card, works offline) and schedules two reminders:
    /// 2 days before the end, and when it ends. Notifications are delivered quietly if the reader
    /// hasn't allowed them yet (provisional).
    func startTrial() {
        guard trialStart == nil else { return }
        now = .now
        trialStart = now
        let center = UNUserNotificationCenter.current()
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .provisional])
            let soon = UNMutableNotificationContent()
            soon.title = String(localized: "2 days of Plus left")
            soon.body = String(localized: "Keep Astrid, Sea Glass, Stone & Ink and big widgets with one $9.99 payment, or carry on with the free app.")
            let end = UNMutableNotificationContent()
            end.title = String(localized: "Your free week has ended")
            end.body = String(localized: "Your books, notes and stats are safe. Plus features are paused until you keep Plus.")
            for (id, content, day) in [("plus.trial.soon", soon, 5.0), ("plus.trial.end", end, Double(Self.trialDays))] {
                let trigger = UNTimeIntervalNotificationTrigger(timeInterval: day * 86_400, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
    }

    /// Called when the app comes to the front. Returns true the first time after the free week ended.
    func checkTrialEnded() -> Bool {
        now = .now
        guard !isPurchased, trial == .ended, !trialEndedSeen else { return false }
        trialEndedSeen = true
        return true
    }

    /// After buying, the reminders aren't needed.
    func cancelTrialReminders() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["plus.trial.soon", "plus.trial.end"])
    }

    /// Test builds only: `-qsStore ready | none | fail | pending | restore` fakes the App Store.
    private static var stub: String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: "qsStore")
        #else
        nil
        #endif
    }
}
