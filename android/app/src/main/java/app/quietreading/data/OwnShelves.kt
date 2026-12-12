package app.quietreading.data

/**
 * The reader's own shelves ("Favourites", "2024 reads"), shown as extra chips after the four status shelves
 * in the Library (Kaja, 12 Dec 2026). A book keeps its status and can be on several own shelves (`Book.shelves`).
 * The order, and shelves that are still empty, are kept in [Keys.ownShelves], one name per line. Same as iOS.
 */
object OwnShelves {
    fun names(stored: String): List<String> = stored.split("\n").filter { it.isNotBlank() }

    /** Every shelf: the saved order first, then any name found only on books. */
    fun all(stored: String, books: List<Book>): List<String> {
        val list = names(stored).toMutableList()
        books.flatMap { it.shelves }.forEach { n -> if (list.none { same(it, n) }) list += n }
        return list
    }

    /** Adds a shelf by name. Returns the name used (an existing one when it only differs in case), or null when empty. */
    suspend fun add(prefs: Prefs, raw: String): String? {
        val name = raw.trim().replace("\n", " ").ifEmpty { return null }
        val list = names(prefs.get(Keys.ownShelves, ""))
        list.firstOrNull { same(it, name) }?.let { return it }
        prefs.set(Keys.ownShelves, (list + name).joinToString("\n"))
        return name
    }

    suspend fun rename(env: AppEnvironment, old: String, raw: String, books: List<Book>) {
        val name = raw.trim()
        if (name.isEmpty() || name == old) return
        env.prefs.set(Keys.ownShelves, names(env.prefs.get(Keys.ownShelves, "")).map { if (it == old) name else it }.joinToString("\n"))
        books.filter { old in it.shelves }.forEach { b ->
            setShelves(env, b.entity, b.shelves.map { if (it == old) name else it }.distinctBy { it.lowercase() })
        }
    }

    /** Removes the shelf. The books stay in the Library. */
    suspend fun delete(env: AppEnvironment, name: String, books: List<Book>) {
        env.prefs.set(Keys.ownShelves, names(env.prefs.get(Keys.ownShelves, "")).filter { it != name }.joinToString("\n"))
        books.filter { name in it.shelves }.forEach { b -> setShelves(env, b.entity, b.shelves - name) }
    }

    /** Puts a book on these shelves. Doesn't count as an update (the Library's "Recently updated" order stays). */
    suspend fun setShelves(env: AppEnvironment, book: BookEntity, shelves: List<String>) {
        val fresh = env.library.dao.book(book.id) ?: book
        env.library.dao.update(fresh.copy(shelves = shelves.joinToString("|")))
    }

    fun same(a: String, b: String) = a.equals(b, ignoreCase = true)

    /** Goodreads writes shelf names like "2024-reads" or "book_club": make them read like words ("2024 reads"). */
    fun displayName(raw: String): String =
        raw.replace('-', ' ').replace('_', ' ').split(' ').filter { it.isNotEmpty() }.joinToString(" ")
            .replaceFirstChar { it.uppercaseChar() }
}
