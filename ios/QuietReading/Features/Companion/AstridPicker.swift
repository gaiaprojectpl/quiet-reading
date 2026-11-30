import Foundation

/// Persona v0.3 suggestions without relying on the small model's memory of titles:
/// request words + the reader's favourites → Astrid's shelf (`AstridLibrary`) → up to 3 real books,
/// Want to read first, next-in-series when asked, nothing read / reading / put down / "Not for me" (by title
/// and by Open Library work), never volume 3 before 2. Text follows the persona pattern:
/// "Here are **two cosy reads** you haven't read yet. The first is already on your Want to read list."
/// + one follow-up question linked to a past book. Works on every iPhone (no Apple Intelligence needed).
@MainActor
enum AstridPicker {
    struct Request {
        var tags: Set<String>
        var likeTitle: String?
        /// The main genres of the "like" book: every pick must share one.
        var likeCore: Set<String> = []
        var holiday = false
        var short: Bool
        var shown: Set<String> = []   // titles already suggested in this conversation (for "more like these")
    }

    /// Does this message ask for books? ("recommend", "something like…", "in the mood for", "what next"…)
    static func asksForBooks(_ q: String) -> Bool {
        let l = q.lowercased()
        return ["recommend", "suggest", "something like", "books like", "a book like", "in the mood for", "looking for",
                "what should i read", "what to read", "next book", "next read", "what next", "find me", "find my",
                "any ideas", "something cosy", "something cozy", "something short", "something funny", "something light",
                "something new", "a short", "a cosy", "a cozy", "for my holiday", "for the holiday", "more like these",
                "something different", "something shorter", "more adventure", "more like", "give me", "i want a book",
                "i'd like a book", "read next", "plan reads", "reread", "re-read", "read again", "something less", "something lighter"].contains { l.contains($0) }
            // "Something romantic and gentle." / "Not for me, something less sad please."
            || l.hasPrefix("something ") || l.contains(", something ") || l.contains(". something ")
    }

    static func request(from question: String, previous: Request?) -> Request {
        let l = question.lowercased()
        var tags = AstridLibrary.tags(in: l)
        // "less sad", "less dark", "lighter": the opposite feeling, not the word itself.
        if l.contains("less sad") || l.contains("less dark") || l.contains("less heavy") || l.contains("lighter") {
            tags.subtract(["moving", "dark", "tense"])
            tags.formUnion(["hopeful", "funny"])
        }
        var like: String?
        if let r = l.range(of: "like ") {
            var rest = String(question[question.index(question.startIndex, offsetBy: l.distance(from: l.startIndex, to: r.upperBound))...])
            for stop in [" but", ",", ".", "?", " only", " just", " and "] { if let s = rest.lowercased().range(of: stop) { rest = String(rest[..<s.lowerBound]) } }
            rest = rest.replacingOccurrences(of: "*", with: "").trimmingCharacters(in: .whitespaces)
            if rest.split(separator: " ").count <= 8, !["these", "this", "that", "it"].contains(rest.lowercased()) { like = rest }
        }
        var core: Set<String> = []
        if let like, let e = AstridLibrary.entry(titled: like) { tags.formUnion(e.tags.subtracting(["quick"])); core = e.core }
        if l.contains("cosier") || l.contains("cozier") { tags.insert("cosy") }
        if l.contains("shorter") { tags.insert("quick") }
        if let previous, l.contains("more like these") || l.contains("shorter") || l.contains("something different") || l.contains("more adventure") {
            var t = previous.tags
            if l.contains("something different") { t = [] }
            if l.contains("more adventure") { t.insert("adventure") }
            tags.formUnion(t)
            return Request(tags: tags.subtracting(l.contains("something different") ? previous.tags : []), likeTitle: previous.likeTitle,
                           short: tags.contains("quick") || previous.short, shown: previous.shown)
        }
        let holiday = ["holiday", "trip", "beach", "vacation", "travel"].contains { l.contains($0) }
        return Request(tags: tags, likeTitle: like, likeCore: core, holiday: holiday, short: tags.contains("quick"))
    }

    /// The reader's taste: tags of books they rated 4+ (their finish moods + the shelf's tags for that book).
    private static func taste(_ c: CompanionContext) -> [String: Int] {
        var t: [String: Int] = [:]
        // Profile › Your reading taste counts like two favourite books per genre.
        let genreTags: [ExploreGenre: [String]] = [.fantasy: ["fantasy"], .romance: ["romance"], .mystery: ["mystery"], .cosyMystery: ["mystery", "cosy"],
            .thriller: ["tense", "mystery"], .scienceFiction: ["scifi"], .literary: ["literary"], .historical: ["historical"], .classics: ["classic"],
            .memoir: ["nonfiction"], .nonFiction: ["nonfiction"], .horror: ["dark"], .youngAdult: ["adventure"]]
        for g in ReadingTaste.genreList { for tag in genreTags[g] ?? [] { t[tag, default: 0] += 2 } }
        for line in c.finished where (line.stars ?? 4) >= 4 {
            for m in line.moods { for tag in AstridLibrary.moodTags[m.lowercased()] ?? [] { t[tag, default: 0] += 1 } }
            for tag in AstridLibrary.entry(titled: line.title)?.tags ?? [] { t[tag, default: 0] += 1 }
        }
        return t
    }

    private static func tags(of line: CompanionContext.Line) -> Set<String> {
        Set(line.moods.flatMap { AstridLibrary.moodTags[$0.lowercased()] ?? [] })
            .union(AstridLibrary.entry(titled: line.title)?.tags ?? [])
    }

    /// Builds the answer, or nil when nothing on the shelf fits (the model pipeline takes over).
    static func suggest(_ question: String, context c: CompanionContext, request: Request, rereads: Bool) async -> (CompanionMessage, Request)? {
        let exclude = (rereads ? Set(c.notForMe.map(CompanionContext.key)) : c.excludedKeys)
            .union(request.shown.map(CompanionContext.key))
            .union(request.likeTitle.map { [CompanionContext.key($0)] } ?? [])
        let taste = taste(c)
        let wantsTags = request.tags.subtracting(["quick"])
        // T18 · a reread, only because they asked: one favourite they finished (4★ and up), said out loud.
        let rereadScores: [(CompanionContext.Line, Double)] = c.finished.filter { ($0.stars ?? 0) >= 4 && !c.notForMe.contains($0.title) }.map { l in
            let shelfTags = AstridLibrary.entry(titled: l.title)?.tags ?? []
            return (l, (l.stars ?? 0) + Double(shelfTags.intersection(wantsTags.union(["cosy", "hopeful"])).count))
        }
        if rereads, let fav = rereadScores.max(by: { $0.1 < $1.1 })?.0, let stars = fav.stars {
            let hit = await OnDeviceCompanionLookup.verify("\(fav.title) by \(fav.author)")
            let s = stars.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(stars))" : String(format: "%.1f", stars)
            let pick = CompanionPick(id: hit?.id ?? "shelf:\(CompanionContext.key(fav.title))", title: fav.title, author: fav.author,
                                     pageCount: hit?.pageCount ?? fav.pages, isbn: hit?.isbn, coverURL: hit?.coverURL,
                                     reason: String(localized: "Reread · you gave it \(s) stars."))
            var m = CompanionMessage(role: .companion,
                                     text: String(localized: "*\(fav.title)*, a reread, since you gave it \(s) stars. Would you like a new book with the same feeling too?"),
                                     picks: [pick])
            m.offersBooks = true
            return (m, request)
        }
        // "Something like X" where X isn't on Astrid's shelf: the model knows more books, let it try.
        if request.likeTitle != nil && wantsTags.isEmpty { return nil }

        // Score the shelf: the request counts most, then the reader's taste. Short = under ~300 pages.
        var scored: [(AstridLibrary.Entry, Double)] = []
        // "Not for you" from the profile: books with those feelings are left out.
        let avoidText = (ReadingTaste.text(ReadingTaste.avoid) ?? "").lowercased()
        var avoid = Set<String>()
        if ["sad", "tragic", "cry", "grief"].contains(where: avoidText.contains) { avoid.insert("moving") }
        if ["horror", "dark", "violent", "scary", "gore"].contains(where: avoidText.contains) { avoid.formUnion(["dark", "tense"]) }
        if avoidText.contains("romance") || avoidText.contains("love stor") { avoid.insert("romance") }
        if ["sci-fi", "science fiction", "space"].contains(where: avoidText.contains) { avoid.insert("scifi") }
        if avoidText.contains("fantasy") { avoid.insert("fantasy") }
        for e in AstridLibrary.all where !exclude.contains(CompanionContext.key(e.title)) && e.tags.isDisjoint(with: avoid) {
            if request.short && !e.short { continue }
            let req = Double(e.tags.intersection(wantsTags).count)
            if !wantsTags.isEmpty && req == 0 { continue }
            if !request.likeCore.isEmpty && e.tags.isDisjoint(with: request.likeCore) { continue }
            let tasteScore = e.tags.reduce(0.0) { $0 + Double(min(taste[$1] ?? 0, 3)) } / 3
            // On Want to read: the reader chose it once, so it rises (persona: show it first).
            let onList = c.wantToReadKeys.contains(CompanionContext.key(e.title)) ? 2.0 : 0
            scored.append((e, req * 3 + tasteScore + onList))
        }
        scored.sort { $0.1 > $1.1 }
        // One book per author, top three.
        var picks: [AstridLibrary.Entry] = []
        for (e, _) in scored where picks.count < 6 && !picks.contains(where: { $0.author == e.author }) { picks.append(e) }

        // Next in a series they read, when they ask about a series or what's next.
        let l = question.lowercased()
        var seriesPicks: [CompanionContext.NextInSeries] = []
        if ["series", "sequel", "next in", "what next", "continue"].contains(where: { l.contains($0) }) {
            seriesPicks = Array(c.seriesNext.filter { !$0.onShelf }.prefix(2))
        }
        // T16 · "next in a series": only the next unread book of each series, nothing else.
        if !seriesPicks.isEmpty && ["series", "sequel", "next in"].contains(where: { l.contains($0) }) { picks = [] }
        guard !picks.isEmpty || !seriesPicks.isEmpty else { return nil }

        // Catalogue check (cover, pages, ISBN, work) in parallel; editions/translations of read books are dropped,
        // and never a later volume while an earlier one is unread.
        struct Checked { let entry: AstridLibrary.Entry?; let series: CompanionContext.NextInSeries?; let hit: BookCandidate?; let work: String? }
        var toCheck: [(AstridLibrary.Entry?, CompanionContext.NextInSeries?)] = seriesPicks.map { (nil, $0) } + picks.map { ($0, nil) }
        toCheck = Array(toCheck.prefix(5))
        let checked: [Checked] = await withTaskGroup(of: (Int, Checked).self) { group in
            for (i, item) in toCheck.enumerated() {
                let title = item.0?.title ?? item.1!.title
                let author = item.0?.author ?? item.1!.author
                group.addTask {
                    let hit = await OnDeviceCompanionLookup.verify("\(title) by \(author)")
                    let work = await WorkIndex.workKey(isbn: hit?.isbn, title: title, author: author)
                    return (i, Checked(entry: item.0, series: item.1, hit: hit, work: work))
                }
            }
            var out: [(Int, Checked)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
        let seriesOf = await WorkIndex.series(for: checked.compactMap(\.work))
        await SeriesCache.ensure(Set(seriesOf.values.map(\.id)))
        var kept = checked.filter { ch in
            guard let w = ch.work else { return true }
            if !rereads && c.excludedWorkKeys.contains(w) { return false }
            if ch.series == nil, let s = seriesOf[w], SeriesGuide.skipsAhead(series: s, read: c.readInSeries[s.id] ?? []) { return false }
            return true
        }
        if request.short { kept = kept.filter { ($0.hit?.pageCount ?? 0) <= 360 } }
        // Want to read first, then series, then the rest; three at most.
        kept.sort { a, b in
            let aw = c.wantToReadKeys.contains(CompanionContext.key(a.entry?.title ?? "")), bw = c.wantToReadKeys.contains(CompanionContext.key(b.entry?.title ?? ""))
            return aw && !bw
        }
        kept = Array(kept.prefix(3))
        guard !kept.isEmpty else { return nil }

        let favourites = c.finished.filter { ($0.stars ?? 0) >= 4 }
        func connection(_ e: AstridLibrary.Entry) -> String {
            let best = favourites.map { f in (f, tags(of: f).intersection(e.tags).subtracting(["quick", "classic"])) }
                .filter { !$0.1.isEmpty && CompanionContext.key($0.0.title) != CompanionContext.key(e.title) }
                .max { $0.1.count < $1.1.count }
            guard let (f, shared) = best else { return "" }
            let words = shared.sorted().prefix(2).compactMap { AstridLibrary.tagWords[$0] }.joined(separator: " and ")
            let stars = f.stars.map { " (you gave it \($0.formatted(.number.precision(.fractionLength(0...1)))) stars)" } ?? ""
            return " " + String(localized: "\(words.prefix(1).uppercased() + words.dropFirst()), like \(f.title)\(stars).")
        }

        let picksOut: [CompanionPick] = kept.map { ch in
            let title = ch.entry?.title ?? ch.series!.title
            let author = ch.entry?.author ?? ch.series!.author
            let onList = c.wantToReadKeys.contains(CompanionContext.key(title))
            let reason: String
            if let s = ch.series { reason = String(localized: "Next in your series: Book \(s.number.formatted()) of \(s.seriesName).") }
            else if let e = ch.entry { reason = e.hook + connection(e) }
            else { reason = "" }
            return CompanionPick(id: ch.hit?.id ?? "shelf:\(CompanionContext.key(title))", title: title, author: author,
                                 pageCount: ch.hit?.pageCount, isbn: ch.hit?.isbn, coverURL: ch.hit?.coverURL,
                                 reason: reason, onWantToRead: onList ? true : nil)
        }

        // Lead (persona: "Here are **two cosy reads** you haven't read yet.").
        let n = picksOut.count
        let number = [1: "one", 2: "two", 3: "three"][n] ?? "\(n)"
        let descriptor: String = {
            if let like = request.likeTitle { return n == 1 ? "book like *\(like)*" : "books like *\(like)*" }
            if request.holiday { return n == 1 ? "holiday read" : "holiday reads" }
            let word = wantsTags.sorted { (taste[$0] ?? 0) > (taste[$1] ?? 0) }.compactMap { AstridLibrary.tagWords[$0] }.first
            let shortWord = request.short ? "short " : ""
            return (word.map { "\(shortWord)\($0) " } ?? shortWord) + (n == 1 ? "read" : "reads")
        }()
        var text = n == 1 ? String(localized: "Here’s **\(number) \(descriptor)** you haven’t read yet.")
                          : String(localized: "Here are **\(number) \(descriptor)** you haven’t read yet.")
        if picksOut.first?.onWantToRead == true {
            text += " " + (n == 1 ? String(localized: "It’s already on your Want to read list.") : String(localized: "The first is already on your Want to read list."))
        }
        if let s = kept.first(where: { $0.series != nil })?.series {
            text += " " + String(localized: "*\(s.title)* is the next book in \(s.seriesName).")
        }

        // One follow-up question tied to a past book (persona), varied.
        let fav = favourites.first
        let questions: [String] = {
            guard let fav else {
                return [String(localized: "Would you like something shorter, or something with a little more adventure?")]
            }
            let favTags = tags(of: fav).subtracting(["quick", "classic"])
            let feel = favTags.sorted().first.flatMap { AstridLibrary.tagWords[$0] } ?? "special"
            return [
                String(localized: "Did you enjoy how \(feel) *\(fav.title)* was, or would you like something a little different this time?"),
                String(localized: "What did you love most about *\(fav.title)*? It helps me find the next one."),
                String(localized: "Would you like more with the feeling of *\(fav.title)*, or something new for a change?"),
            ]
        }()
        text += "\n\n" + questions[abs(question.hashValue) % questions.count]

        var shown = request.shown
        for p in picksOut { shown.insert(p.title) }
        var req = request
        req.shown = shown
        let message = CompanionMessage(role: .companion, text: text, picks: picksOut,
                                       followUps: [String(localized: "More like these"), String(localized: "Something shorter"), String(localized: "Something different")])
        return (message, req)
    }
}

/// The catalogue check, available without Apple Intelligence (same rules as the model pipeline).
enum OnDeviceCompanionLookup {
    static func verify(_ named: String) async -> BookCandidate? {
        if #available(iOS 26.0, *) { return await OnDeviceCompanion.verify(named) }
        return nil
    }
}
