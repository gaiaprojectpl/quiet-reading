import Foundation

/// A small hand-picked list of well-loved, real books per mood and genre (English editions widely available).
/// Used when the on-device model names too few real books: each title still goes through the catalogue check
/// (`OnDeviceCompanion.verify`), and books the reader read or put aside are left out.
/// Page counts are approximate and only used to prefer short books when asked.
enum CuratedShelves {
    struct Pick { let title: String; let author: String; let short: Bool }

    static let shelves: [(words: [String], picks: [Pick])] = [
        (["cosy", "cozy", "comfort", "gentle", "warm", "tired", "calm", "soft", "quiet"], [
            .init(title: "Legends & Lattes", author: "Travis Baldree", short: true),
            .init(title: "A Psalm for the Wild-Built", author: "Becky Chambers", short: true),
            .init(title: "84, Charing Cross Road", author: "Helene Hanff", short: true),
            .init(title: "Small Things Like These", author: "Claire Keegan", short: true),
            .init(title: "The House in the Cerulean Sea", author: "TJ Klune", short: false),
            .init(title: "A Man Called Ove", author: "Fredrik Backman", short: false),
            .init(title: "The Thursday Murder Club", author: "Richard Osman", short: false),
            .init(title: "Howl's Moving Castle", author: "Diana Wynne Jones", short: true),
            .init(title: "Before the Coffee Gets Cold", author: "Toshikazu Kawaguchi", short: true),
            .init(title: "The Secret Garden", author: "Frances Hodgson Burnett", short: true)]),
        (["funny", "light", "laugh", "humour", "humor", "fun"], [
            .init(title: "Good Omens", author: "Terry Pratchett", short: false),
            .init(title: "The Hitchhiker's Guide to the Galaxy", author: "Douglas Adams", short: true),
            .init(title: "Three Men in a Boat", author: "Jerome K. Jerome", short: true),
            .init(title: "Cold Comfort Farm", author: "Stella Gibbons", short: true),
            .init(title: "The Rosie Project", author: "Graeme Simsion", short: false),
            .init(title: "Anxious People", author: "Fredrik Backman", short: false)]),
        (["hopeful", "uplifting", "happy", "kind", "feel good", "feel-good"], [
            .init(title: "The Midnight Library", author: "Matt Haig", short: false),
            .init(title: "Eleanor Oliphant Is Completely Fine", author: "Gail Honeyman", short: false),
            .init(title: "The Little Prince", author: "Antoine de Saint-Exupéry", short: true),
            .init(title: "Remarkably Bright Creatures", author: "Shelby Van Pelt", short: false),
            .init(title: "A Psalm for the Wild-Built", author: "Becky Chambers", short: true)]),
        (["romance", "love", "romantic"], [
            .init(title: "Pride and Prejudice", author: "Jane Austen", short: false),
            .init(title: "Persuasion", author: "Jane Austen", short: false),
            .init(title: "Beach Read", author: "Emily Henry", short: false),
            .init(title: "The Flatshare", author: "Beth O'Leary", short: false),
            .init(title: "Normal People", author: "Sally Rooney", short: false),
            .init(title: "Me Before You", author: "Jojo Moyes", short: false)]),
        (["mystery", "crime", "detective", "whodunit", "murder"], [
            .init(title: "The Thursday Murder Club", author: "Richard Osman", short: false),
            .init(title: "And Then There Were None", author: "Agatha Christie", short: true),
            .init(title: "The Murder of Roger Ackroyd", author: "Agatha Christie", short: true),
            .init(title: "Magpie Murders", author: "Anthony Horowitz", short: false),
            .init(title: "The Hound of the Baskervilles", author: "Arthur Conan Doyle", short: true),
            .init(title: "The Cuckoo's Calling", author: "Robert Galbraith", short: false)]),
        (["fantasy", "magic", "magical", "dragons", "fairy"], [
            .init(title: "Piranesi", author: "Susanna Clarke", short: true),
            .init(title: "The Night Circus", author: "Erin Morgenstern", short: false),
            .init(title: "Howl's Moving Castle", author: "Diana Wynne Jones", short: true),
            .init(title: "A Wizard of Earthsea", author: "Ursula K. Le Guin", short: true),
            .init(title: "Circe", author: "Madeline Miller", short: false),
            .init(title: "The Hobbit", author: "J. R. R. Tolkien", short: false)]),
        (["science fiction", "sci-fi", "sci fi", "space", "future", "robot"], [
            .init(title: "Project Hail Mary", author: "Andy Weir", short: false),
            .init(title: "All Systems Red", author: "Martha Wells", short: true),
            .init(title: "The Long Way to a Small, Angry Planet", author: "Becky Chambers", short: false),
            .init(title: "Klara and the Sun", author: "Kazuo Ishiguro", short: false),
            .init(title: "Station Eleven", author: "Emily St. John Mandel", short: false),
            .init(title: "The Left Hand of Darkness", author: "Ursula K. Le Guin", short: false)]),
        (["classic", "classics"], [
            .init(title: "Anne of Green Gables", author: "L. M. Montgomery", short: false),
            .init(title: "Jane Eyre", author: "Charlotte Brontë", short: false),
            .init(title: "Little Women", author: "Louisa May Alcott", short: false),
            .init(title: "North and South", author: "Elizabeth Gaskell", short: false),
            .init(title: "The Great Gatsby", author: "F. Scott Fitzgerald", short: true),
            .init(title: "Mrs Dalloway", author: "Virginia Woolf", short: true)]),
        (["historical", "history", "war"], [
            .init(title: "The Book Thief", author: "Markus Zusak", short: false),
            .init(title: "The Guernsey Literary and Potato Peel Pie Society", author: "Mary Ann Shaffer", short: false),
            .init(title: "Pachinko", author: "Min Jin Lee", short: false),
            .init(title: "Hamnet", author: "Maggie O'Farrell", short: false),
            .init(title: "The Remains of the Day", author: "Kazuo Ishiguro", short: false)]),
        (["literary", "beautiful", "moving", "sad", "thoughtful", "quiet"], [
            .init(title: "Small Things Like These", author: "Claire Keegan", short: true),
            .init(title: "Foster", author: "Claire Keegan", short: true),
            .init(title: "Klara and the Sun", author: "Kazuo Ishiguro", short: false),
            .init(title: "Stoner", author: "John Williams", short: false),
            .init(title: "Tomorrow, and Tomorrow, and Tomorrow", author: "Gabrielle Zevin", short: false),
            .init(title: "Never Let Me Go", author: "Kazuo Ishiguro", short: false)]),
        (["non-fiction", "nonfiction", "memoir", "true story", "nature"], [
            .init(title: "Braiding Sweetgrass", author: "Robin Wall Kimmerer", short: false),
            .init(title: "H is for Hawk", author: "Helen Macdonald", short: false),
            .init(title: "Educated", author: "Tara Westover", short: false),
            .init(title: "Quiet", author: "Susan Cain", short: false),
            .init(title: "The Year of Magical Thinking", author: "Joan Didion", short: true)]),
    ]

    /// Picks that fit the words of the request (and the plan's search), short ones first when asked.
    static func picks(for text: String, short: Bool) -> [Pick] {
        let lower = text.lowercased()
        var out: [Pick] = []
        for shelf in shelves where shelf.words.contains(where: { lower.contains($0) }) {
            for p in shelf.picks where !out.contains(where: { $0.title == p.title }) { out.append(p) }
        }
        if out.isEmpty { out = shelves[2].picks + shelves[0].picks }   // hopeful, then cosy
        return short ? out.filter(\.short) + out.filter { !$0.short } : out
    }
}
