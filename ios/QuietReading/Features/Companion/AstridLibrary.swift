import Foundation

/// Astrid's own shelf: well-loved, real books (English editions widely available), each with mood and genre
/// tags and a one-line hook. Used to suggest books that fit the request *and* the reader's favourites without
/// relying on the small on-device model to remember titles (it often invents them). Every pick is still checked
/// in the catalogue (cover, pages, ISBN) and against the reader's shelves before it is shown.
enum AstridLibrary {
    struct Entry: Hashable {
        let title: String
        let author: String
        /// Main genre or mood first ("fantasy", "cosy"…); the first two are what "like this book" must share.
        let tagList: [String]
        var tags: Set<String> { Set(tagList) }
        var core: Set<String> { Set(tagList.prefix(2)) }
        let short: Bool
        /// One plain, spoiler-free line about the book.
        let hook: String

        init(title: String, author: String, tags: [String], short: Bool, hook: String) {
            self.title = title; self.author = author; self.tagList = tags; self.short = short; self.hook = hook
        }
    }

    // Tags: cosy, hopeful, funny, moving, dark, tense, thoughtful, romance, mystery, fantasy, scifi, classic,
    // historical, literary, nonfiction, nature, family, friendship, foundfamily, adventure, magical, gentle, quick.
    static let all: [Entry] = [
        // Cosy & gentle
        .init(title: "Legends & Lattes", author: "Travis Baldree", tags: ["cosy", "fantasy", "foundfamily", "gentle", "funny"], short: true, hook: "A retired orc warrior opens a coffee shop."),
        .init(title: "A Psalm for the Wild-Built", author: "Becky Chambers", tags: ["cosy", "scifi", "hopeful", "gentle", "thoughtful", "nature"], short: true, hook: "A tea monk and a robot wander and wonder."),
        .init(title: "The House in the Cerulean Sea", author: "TJ Klune", tags: ["cosy", "fantasy", "foundfamily", "hopeful", "funny"], short: false, hook: "A caseworker visits an orphanage of magical children."),
        .init(title: "Under the Whispering Door", author: "TJ Klune", tags: ["cosy", "fantasy", "moving", "hopeful", "foundfamily"], short: false, hook: "A gentle story about grief, set in a tea shop."),
        .init(title: "84, Charing Cross Road", author: "Helene Hanff", tags: ["cosy", "nonfiction", "funny", "friendship", "quick", "gentle"], short: true, hook: "Twenty years of letters between a writer and a bookshop."),
        .init(title: "Howl's Moving Castle", author: "Diana Wynne Jones", tags: ["cosy", "fantasy", "funny", "magical", "romance"], short: true, hook: "A young woman under a spell takes refuge in a wizard's castle."),
        .init(title: "Before the Coffee Gets Cold", author: "Toshikazu Kawaguchi", tags: ["cosy", "magical", "moving", "gentle", "quick"], short: true, hook: "A Tokyo café where you can travel back in time, briefly."),
        .init(title: "The Secret Garden", author: "Frances Hodgson Burnett", tags: ["cosy", "classic", "nature", "hopeful", "friendship"], short: true, hook: "A lonely girl brings a hidden garden back to life."),
        .init(title: "Anne of Green Gables", author: "L. M. Montgomery", tags: ["cosy", "classic", "funny", "hopeful", "family"], short: false, hook: "A talkative orphan finds a home on Prince Edward Island."),
        .init(title: "The Thursday Murder Club", author: "Richard Osman", tags: ["cosy", "mystery", "funny", "friendship"], short: false, hook: "Four retirees solve murders from their village."),
        .init(title: "A Man Called Ove", author: "Fredrik Backman", tags: ["cosy", "funny", "moving", "hopeful", "friendship"], short: false, hook: "A grumpy widower and the neighbours who won't leave him alone."),
        .init(title: "Remarkably Bright Creatures", author: "Shelby Van Pelt", tags: ["cosy", "hopeful", "moving", "friendship", "funny"], short: false, hook: "A widow, a drifter and a very clever octopus."),
        .init(title: "The Guernsey Literary and Potato Peel Pie Society", author: "Mary Ann Shaffer", tags: ["cosy", "historical", "friendship", "hopeful", "romance"], short: false, hook: "Letters from an island book club after the war."),
        .init(title: "The Little Paris Bookshop", author: "Nina George", tags: ["cosy", "romance", "moving", "gentle"], short: false, hook: "A bookseller who prescribes novels sets off down the river."),
        .init(title: "Days at the Morisaki Bookshop", author: "Satoshi Yagisawa", tags: ["cosy", "gentle", "quick", "family"], short: true, hook: "A young woman finds her footing in her uncle's Tokyo bookshop."),
        .init(title: "The Very Secret Society of Irregular Witches", author: "Sangu Mandanna", tags: ["cosy", "fantasy", "romance", "foundfamily", "funny"], short: false, hook: "A lonely witch is hired to teach three young witches."),
        // Hopeful & uplifting
        .init(title: "The Midnight Library", author: "Matt Haig", tags: ["hopeful", "magical", "thoughtful", "moving"], short: false, hook: "A library of the lives you could have lived."),
        .init(title: "Eleanor Oliphant Is Completely Fine", author: "Gail Honeyman", tags: ["hopeful", "funny", "moving", "friendship"], short: false, hook: "A solitary office worker slowly lets people in."),
        .init(title: "The Little Prince", author: "Antoine de Saint-Exupéry", tags: ["hopeful", "classic", "thoughtful", "quick", "gentle"], short: true, hook: "A pilot in the desert meets a small prince from a tiny planet."),
        .init(title: "Tuesdays with Morrie", author: "Mitch Albom", tags: ["hopeful", "nonfiction", "moving", "quick"], short: true, hook: "Weekly visits with a dying teacher and what he taught."),
        .init(title: "Anxious People", author: "Fredrik Backman", tags: ["funny", "hopeful", "moving", "mystery"], short: false, hook: "A failed robbery turns into a very odd hostage situation."),
        .init(title: "The Rosie Project", author: "Graeme Simsion", tags: ["funny", "romance", "hopeful"], short: false, hook: "A genetics professor designs a questionnaire to find a wife."),
        // Funny
        .init(title: "Good Omens", author: "Terry Pratchett", tags: ["funny", "fantasy", "friendship"], short: false, hook: "An angel and a demon try to stop the end of the world."),
        .init(title: "Guards! Guards!", author: "Terry Pratchett", tags: ["funny", "fantasy", "adventure"], short: false, hook: "A hapless city watch against a summoned dragon."),
        .init(title: "The Hitchhiker's Guide to the Galaxy", author: "Douglas Adams", tags: ["funny", "scifi", "adventure", "quick"], short: true, hook: "Earth is demolished and Arthur Dent is still in his dressing gown."),
        .init(title: "Three Men in a Boat", author: "Jerome K. Jerome", tags: ["funny", "classic", "quick", "friendship"], short: true, hook: "Three friends and a dog take a boat up the Thames."),
        .init(title: "Cold Comfort Farm", author: "Stella Gibbons", tags: ["funny", "classic", "quick"], short: true, hook: "A sensible young woman tidies up her gloomy country relatives."),
        .init(title: "Lessons in Chemistry", author: "Bonnie Garmus", tags: ["funny", "historical", "hopeful"], short: false, hook: "A 1960s chemist ends up hosting a cooking show."),
        // Romance
        .init(title: "Pride and Prejudice", author: "Jane Austen", tags: ["romance", "classic", "funny"], short: false, hook: "Elizabeth Bennet and the proud Mr Darcy."),
        .init(title: "Persuasion", author: "Jane Austen", tags: ["romance", "classic", "moving", "gentle"], short: false, hook: "A second chance at a love given up eight years ago."),
        .init(title: "North and South", author: "Elizabeth Gaskell", tags: ["romance", "classic", "historical"], short: false, hook: "A clergyman's daughter in an industrial northern town."),
        .init(title: "Beach Read", author: "Emily Henry", tags: ["romance", "funny", "moving"], short: false, hook: "Two writers swap genres for a summer."),
        .init(title: "Book Lovers", author: "Emily Henry", tags: ["romance", "funny"], short: false, hook: "A literary agent keeps running into a brooding editor."),
        .init(title: "The Flatshare", author: "Beth O'Leary", tags: ["romance", "funny", "cosy"], short: false, hook: "Two strangers share a flat and a bed, never at the same time."),
        .init(title: "Normal People", author: "Sally Rooney", tags: ["romance", "literary", "moving"], short: false, hook: "Two young people circle each other through school and university."),
        .init(title: "Me Before You", author: "Jojo Moyes", tags: ["romance", "moving"], short: false, hook: "A carer and the man she is hired to look after."),
        .init(title: "Jane Eyre", author: "Charlotte Brontë", tags: ["romance", "classic", "dark"], short: false, hook: "A governess with a fierce sense of herself."),
        // Mystery & tense
        .init(title: "And Then There Were None", author: "Agatha Christie", tags: ["mystery", "classic", "tense", "dark", "quick"], short: true, hook: "Ten strangers on an island, and one by one they die."),
        .init(title: "The Murder of Roger Ackroyd", author: "Agatha Christie", tags: ["mystery", "classic", "quick"], short: true, hook: "Poirot in a village full of secrets."),
        .init(title: "Murder on the Orient Express", author: "Agatha Christie", tags: ["mystery", "classic", "quick"], short: true, hook: "A murder on a snowbound train."),
        .init(title: "The Hound of the Baskervilles", author: "Arthur Conan Doyle", tags: ["mystery", "classic", "tense", "quick"], short: true, hook: "Holmes, Watson and a legend on the moors."),
        .init(title: "Magpie Murders", author: "Anthony Horowitz", tags: ["mystery", "funny"], short: false, hook: "A mystery hidden inside a mystery manuscript."),
        .init(title: "The Cuckoo's Calling", author: "Robert Galbraith", tags: ["mystery", "tense"], short: false, hook: "A private detective looks into a model's fall."),
        .init(title: "Rebecca", author: "Daphne du Maurier", tags: ["mystery", "classic", "dark", "tense", "romance"], short: false, hook: "A new wife haunted by the first Mrs de Winter."),
        .init(title: "The Secret History", author: "Donna Tartt", tags: ["mystery", "literary", "dark"], short: false, hook: "Classics students and a death they caused."),
        .init(title: "The Seven Deaths of Evelyn Hardcastle", author: "Stuart Turton", tags: ["mystery", "tense", "magical"], short: false, hook: "The same day, a different body, until the murder is solved."),
        // Fantasy & magical
        .init(title: "Piranesi", author: "Susanna Clarke", tags: ["fantasy", "magical", "thoughtful", "gentle"], short: true, hook: "A man lives in an endless house of halls and tides."),
        .init(title: "The Night Circus", author: "Erin Morgenstern", tags: ["fantasy", "magical", "romance"], short: false, hook: "A circus that opens only at night, and a duel of magicians."),
        .init(title: "A Wizard of Earthsea", author: "Ursula K. Le Guin", tags: ["fantasy", "classic", "adventure", "thoughtful"], short: true, hook: "A young mage and the shadow he set loose."),
        .init(title: "Circe", author: "Madeline Miller", tags: ["fantasy", "historical", "moving"], short: false, hook: "The witch of Greek myth tells her own story."),
        .init(title: "The Song of Achilles", author: "Madeline Miller", tags: ["fantasy", "historical", "romance", "moving"], short: false, hook: "Achilles and Patroclus, from boyhood to Troy."),
        .init(title: "The Hobbit", author: "J. R. R. Tolkien", tags: ["fantasy", "classic", "adventure", "cosy"], short: false, hook: "A comfortable hobbit is swept into a dragon quest."),
        .init(title: "The Bear and the Nightingale", author: "Katherine Arden", tags: ["fantasy", "historical", "dark"], short: false, hook: "Russian folklore in a snowbound village."),
        .init(title: "Uprooted", author: "Naomi Novik", tags: ["fantasy", "adventure", "romance"], short: false, hook: "A village girl taken by a wizard to fight a corrupted wood."),
        .init(title: "The Ocean at the End of the Lane", author: "Neil Gaiman", tags: ["fantasy", "magical", "dark", "quick"], short: true, hook: "A man remembers a strange childhood summer."),
        .init(title: "Stardust", author: "Neil Gaiman", tags: ["fantasy", "romance", "adventure", "quick"], short: true, hook: "A young man crosses a wall to fetch a fallen star."),
        .init(title: "Spinning Silver", author: "Naomi Novik", tags: ["fantasy", "historical"], short: false, hook: "Three women and a winter king."),
        .init(title: "Jonathan Strange & Mr Norrell", author: "Susanna Clarke", tags: ["fantasy", "historical", "funny"], short: false, hook: "Two magicians bring magic back to Regency England."),
        // Science fiction
        .init(title: "Project Hail Mary", author: "Andy Weir", tags: ["scifi", "adventure", "funny", "hopeful", "friendship"], short: false, hook: "A teacher wakes up alone on a spaceship with no memory."),
        .init(title: "The Martian", author: "Andy Weir", tags: ["scifi", "adventure", "funny", "tense"], short: false, hook: "An astronaut stranded on Mars, armed with botany."),
        .init(title: "All Systems Red", author: "Martha Wells", tags: ["scifi", "funny", "adventure", "quick"], short: true, hook: "A security robot who would rather watch its shows."),
        .init(title: "The Long Way to a Small, Angry Planet", author: "Becky Chambers", tags: ["scifi", "cosy", "foundfamily", "hopeful"], short: false, hook: "Life aboard a tunnelling ship and its kind crew."),
        .init(title: "Klara and the Sun", author: "Kazuo Ishiguro", tags: ["scifi", "literary", "moving", "gentle", "thoughtful"], short: false, hook: "An Artificial Friend watches over a sick girl."),
        .init(title: "Station Eleven", author: "Emily St. John Mandel", tags: ["scifi", "literary", "moving", "hopeful"], short: false, hook: "A travelling theatre company after the collapse."),
        .init(title: "The Left Hand of Darkness", author: "Ursula K. Le Guin", tags: ["scifi", "classic", "thoughtful"], short: false, hook: "An envoy on a frozen world without fixed genders."),
        .init(title: "Never Let Me Go", author: "Kazuo Ishiguro", tags: ["scifi", "literary", "moving", "dark"], short: false, hook: "Friends from an English boarding school with a secret purpose."),
        .init(title: "Flowers for Algernon", author: "Daniel Keyes", tags: ["scifi", "classic", "moving"], short: true, hook: "An experiment makes a man brilliant, for a while."),
        // Literary & thoughtful
        .init(title: "Small Things Like These", author: "Claire Keegan", tags: ["literary", "historical", "moving", "quick", "gentle"], short: true, hook: "A coal merchant makes a quiet choice at Christmas."),
        .init(title: "Foster", author: "Claire Keegan", tags: ["literary", "moving", "quick", "gentle", "family"], short: true, hook: "A girl spends a summer with distant relatives."),
        .init(title: "Stoner", author: "John Williams", tags: ["literary", "moving", "thoughtful"], short: false, hook: "The quiet life of a university teacher."),
        .init(title: "Tomorrow, and Tomorrow, and Tomorrow", author: "Gabrielle Zevin", tags: ["literary", "friendship", "moving"], short: false, hook: "Two friends make video games over thirty years."),
        .init(title: "The Remains of the Day", author: "Kazuo Ishiguro", tags: ["literary", "historical", "moving", "gentle"], short: false, hook: "An English butler takes a road trip and looks back."),
        .init(title: "A Gentleman in Moscow", author: "Amor Towles", tags: ["literary", "historical", "cosy", "hopeful"], short: false, hook: "A count under house arrest in a Moscow hotel."),
        .init(title: "The Book Thief", author: "Markus Zusak", tags: ["historical", "moving", "family"], short: false, hook: "A girl steals books in Nazi Germany, narrated by Death."),
        .init(title: "Pachinko", author: "Min Jin Lee", tags: ["historical", "family", "moving"], short: false, hook: "Four generations of a Korean family in Japan."),
        .init(title: "Hamnet", author: "Maggie O'Farrell", tags: ["historical", "literary", "moving", "family"], short: false, hook: "Shakespeare's family and the loss of their son."),
        .init(title: "Gilead", author: "Marilynne Robinson", tags: ["literary", "gentle", "thoughtful", "family"], short: false, hook: "An old pastor writes a letter to his young son."),
        .init(title: "The Housekeeper and the Professor", author: "Yoko Ogawa", tags: ["literary", "gentle", "friendship", "quick"], short: true, hook: "A maths professor whose memory lasts eighty minutes."),
        .init(title: "Convenience Store Woman", author: "Sayaka Murata", tags: ["literary", "funny", "quick"], short: true, hook: "A woman who is perfectly at home behind the till."),
        .init(title: "Mrs Dalloway", author: "Virginia Woolf", tags: ["literary", "classic", "thoughtful", "quick"], short: true, hook: "One June day in London, preparing for a party."),
        .init(title: "The Great Gatsby", author: "F. Scott Fitzgerald", tags: ["classic", "literary", "romance", "quick"], short: true, hook: "Parties, longing and a green light across the bay."),
        .init(title: "Little Women", author: "Louisa May Alcott", tags: ["classic", "family", "cosy", "moving"], short: false, hook: "Four sisters growing up during the Civil War."),
        .init(title: "Middlemarch", author: "George Eliot", tags: ["classic", "literary", "thoughtful"], short: false, hook: "Lives and marriages in a provincial English town."),
        .init(title: "A Tree Grows in Brooklyn", author: "Betty Smith", tags: ["classic", "family", "hopeful", "moving"], short: false, hook: "A girl growing up in early-1900s Brooklyn."),
        .init(title: "Of Mice and Men", author: "John Steinbeck", tags: ["classic", "moving", "quick", "friendship"], short: true, hook: "Two drifting farmhands and their shared dream."),
        // Non-fiction
        .init(title: "Braiding Sweetgrass", author: "Robin Wall Kimmerer", tags: ["nonfiction", "nature", "hopeful", "thoughtful"], short: false, hook: "A botanist on plants, gratitude and Indigenous knowledge."),
        .init(title: "H is for Hawk", author: "Helen Macdonald", tags: ["nonfiction", "nature", "moving"], short: false, hook: "Training a goshawk through a year of grief."),
        .init(title: "Educated", author: "Tara Westover", tags: ["nonfiction", "moving", "family"], short: false, hook: "From a survivalist family to a Cambridge PhD."),
        .init(title: "Quiet", author: "Susan Cain", tags: ["nonfiction", "thoughtful"], short: false, hook: "On the power of introverts."),
        .init(title: "The Year of Magical Thinking", author: "Joan Didion", tags: ["nonfiction", "moving", "quick"], short: true, hook: "A year of grief, written with clear eyes."),
        .init(title: "Wintering", author: "Katherine May", tags: ["nonfiction", "gentle", "cosy", "thoughtful"], short: true, hook: "On resting and recovering in life's cold seasons."),
        .init(title: "The Salt Path", author: "Raynor Winn", tags: ["nonfiction", "nature", "hopeful", "adventure"], short: false, hook: "A couple walk the South West Coast Path after losing their home."),
    ]

    /// Words in a request → tags.
    static let words: [String: [String]] = [
        "cosy": ["cosy"], "cozy": ["cosy"], "comfort": ["cosy", "gentle"], "comforting": ["cosy", "gentle"], "gentle": ["gentle"],
        "warm": ["cosy", "hopeful"], "tired": ["cosy", "gentle", "quick"], "calm": ["gentle"], "quiet": ["gentle"], "soft": ["gentle"],
        "funny": ["funny"], "light": ["funny", "quick"], "laugh": ["funny"], "humour": ["funny"], "humor": ["funny"], "fun": ["funny"],
        "hopeful": ["hopeful"], "uplifting": ["hopeful"], "happy": ["hopeful"], "feel-good": ["hopeful"], "feel good": ["hopeful"],
        "sad": ["moving"], "cry": ["moving"], "moving": ["moving"], "emotional": ["moving"], "dark": ["dark"], "creepy": ["dark", "tense"],
        "tense": ["tense"], "thriller": ["tense", "mystery"], "page-turner": ["tense"], "gripping": ["tense"], "romance": ["romance"],
        "love": ["romance"], "romantic": ["romance"], "mystery": ["mystery"], "crime": ["mystery"], "detective": ["mystery"],
        "murder": ["mystery"], "fantasy": ["fantasy"], "magic": ["magical"], "magical": ["magical"], "dragon": ["fantasy"],
        "science fiction": ["scifi"], "sci-fi": ["scifi"], "sci fi": ["scifi"], "space": ["scifi"], "robot": ["scifi"],
        "classic": ["classic"], "classics": ["classic"], "historical": ["historical"], "history": ["historical"],
        "literary": ["literary"], "beautiful": ["literary"], "thoughtful": ["thoughtful"], "slow": ["thoughtful", "gentle"],
        "non-fiction": ["nonfiction"], "nonfiction": ["nonfiction"], "memoir": ["nonfiction"], "true story": ["nonfiction"],
        "nature": ["nature"], "family": ["family"], "friendship": ["friendship"], "found family": ["foundfamily"],
        "adventure": ["adventure"], "holiday": ["funny", "adventure", "hopeful"], "beach": ["funny", "romance"],
        "short": ["quick"], "quick": ["quick"], "novella": ["quick"], "winter": ["cosy"], "autumn": ["cosy"], "rainy": ["cosy"],
    ]

    /// Reader's finish moods → tags.
    static let moodTags: [String: [String]] = [
        "cozy": ["cosy"], "cosy": ["cosy"], "hopeful": ["hopeful"], "heartwarming": ["hopeful", "cosy"], "funny": ["funny"],
        "romantic": ["romance"], "moving": ["moving"], "sad": ["moving"], "dark": ["dark"], "tense": ["tense"],
        "mysterious": ["mystery"], "adventurous": ["adventure"], "thoughtful": ["thoughtful"], "inspiring": ["hopeful"],
        "slow": ["gentle", "thoughtful"], "comforting": ["cosy", "gentle"], "fast-paced": ["tense"],
    ]

    /// Human words for a tag, used in the lead and reasons ("cosy", "found-family").
    static let tagWords: [String: String] = [
        "cosy": "cosy", "hopeful": "hopeful", "funny": "funny", "moving": "moving", "dark": "dark", "tense": "gripping",
        "thoughtful": "thoughtful", "romance": "romantic", "mystery": "mystery", "fantasy": "fantasy", "scifi": "science-fiction",
        "classic": "classic", "historical": "historical", "literary": "literary", "nonfiction": "non-fiction", "nature": "nature",
        "family": "family", "friendship": "friendship", "foundfamily": "found-family", "adventure": "adventurous",
        "magical": "magical", "gentle": "gentle", "quick": "short",
    ]

    static func entry(titled title: String) -> Entry? {
        let k = CompanionContext.key(title)
        return all.first { CompanionContext.key($0.title) == k }
    }

    static func tags(in text: String) -> Set<String> {
        let lower = " " + text.lowercased() + " "
        var out = Set<String>()
        for (w, t) in words where lower.contains(w) { out.formUnion(t) }
        return out
    }
}
