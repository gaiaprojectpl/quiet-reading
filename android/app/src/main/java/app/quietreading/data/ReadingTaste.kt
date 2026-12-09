package app.quietreading.data

import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import app.quietreading.feature.explore.ExploreGenre

/**
 * What the reader likes, in their own words (Profile › Your reading taste, or Astrid's first chat; same as iOS
 * `ReadingTaste`). Kept on this phone; Astrid uses it to suggest better books. Every part is optional.
 */
object ReadingTaste {
    val genresKey = stringPreferencesKey("tasteGenres")          // ExploreGenre names, comma-separated
    val favouritesKey = stringPreferencesKey("tasteFavourites")  // books and authors they love
    val avoidKey = stringPreferencesKey("tasteAvoid")            // what they'd rather not read
    val worldsKey = stringPreferencesKey("tasteWorlds")          // places they'd love to visit, films and series they love
    /** Astrid has asked once (answered or skipped), so she doesn't ask again. */
    val askedKey = booleanPreferencesKey("tasteAsked")

    data class Snapshot(
        val genres: List<ExploreGenre> = emptyList(),
        val favourites: String? = null,
        val avoid: String? = null,
        val worlds: String? = null,
    ) {
        val isEmpty: Boolean get() = genres.isEmpty() && favourites == null && avoid == null && worlds == null

        /** One short paragraph for Astrid's instructions. */
        val summary: String?
            get() {
                val parts = buildList {
                    if (genres.isNotEmpty()) add("Genres they enjoy: " + genres.joinToString(", ") { it.title.lowercase() } + ".")
                    favourites?.let { add("Books and authors they love: $it.") }
                    avoid?.let { add("They'd rather not read: $it. Never suggest books like that.") }
                    worlds?.let { add("Places, films and series they love: $it. Books set there or with that feeling may suit them.") }
                }
                return parts.ifEmpty { null }?.joinToString(" ")
            }
    }

    /** Genre names are stored like iOS raw values ("cosyMystery"), so a later sync reads the same text. */
    private fun raw(g: ExploreGenre) = g.name.replaceFirstChar { it.lowercase() }
    private fun parse(s: String) = s.split(",").mapNotNull { r -> ExploreGenre.entries.firstOrNull { raw(it) == r.trim() } }

    suspend fun load(prefs: Prefs): Snapshot {
        fun String.orNull() = trim().ifEmpty { null }
        return Snapshot(
            parse(prefs.get(genresKey, "")),
            prefs.get(favouritesKey, "").orNull(), prefs.get(avoidKey, "").orNull(), prefs.get(worldsKey, "").orNull(),
        )
    }

    suspend fun save(prefs: Prefs, s: Snapshot) {
        prefs.set(genresKey, ExploreGenre.entries.filter { it in s.genres }.joinToString(",", transform = ::raw))
        prefs.set(favouritesKey, s.favourites?.trim().orEmpty())
        prefs.set(avoidKey, s.avoid?.trim().orEmpty())
        prefs.set(worldsKey, s.worlds?.trim().orEmpty())
    }

    /** Genres named in free text ("I love fantasy and cosy mysteries"). */
    fun genres(text: String): List<ExploreGenre> {
        val l = text.lowercase()
        return ExploreGenre.entries.filter { g -> l.contains(g.title.lowercase()) || g.matchWords.any { l.contains(it) } }
    }
}
