package app.quietreading.feature.explore

import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import app.quietreading.R
import app.quietreading.app.AppNav
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.InfoBanner
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.components.rememberRemoteImage
import app.quietreading.designsystem.medium
import app.quietreading.feature.book.rememberAllBooks
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private enum class AuthorLoad { Loading, Slow, Loaded, Offline, Failed }

/**
 * Flow 12 · Author (same as iOS `ExploreAuthorView`): tap an author to see who they are and their books.
 * Photo, years and a short bio from Open Library; their books sorted by how many readers want to read them.
 */
@Composable
internal fun ExploreAuthorScreen(author: ExploreAuthor, nav: AppNav) {
    val c = QsTheme.colors
    val shelf = rememberAllBooks().orEmpty()
    val shelfByKey = remember(shelf) { shelf.associateBy { shelfKey(it.title, it.author) } }
    var info by remember { mutableStateOf<ExploreAuthorInfo?>(null) }
    var books by remember { mutableStateOf<List<ExploreBook>>(emptyList()) }
    var state by remember { mutableStateOf(AuthorLoad.Loading) }
    var attempt by remember { mutableIntStateOf(0) }
    var expanded by remember { mutableStateOf(false) }
    var menuBook by remember { mutableStateOf<ExploreBook?>(null) }
    menuBook?.let { b -> ExploreAddMenu(b, onOpen = { nav.openExploreBook(b, author.name) }, onDismiss = { menuBook = null }) }

    LaunchedEffect(author.key) { info = ExploreCatalog.authorInfo(author) }
    LaunchedEffect(author.key, attempt) {
        state = AuthorLoad.Loading
        val slow = launch { delay(8_000); if (state == AuthorLoad.Loading) state = AuthorLoad.Slow }
        state = try {
            books = ExploreCatalog.books(author).books
            AuthorLoad.Loaded
        } catch (e: ExploreOffline) { AuthorLoad.Offline } catch (e: CancellationException) { throw e } catch (e: Exception) { AuthorLoad.Failed }
        slow.cancel()
    }

    FlowScreen(title = null, onBack = nav::back, backLabel = "Back") {
        Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s16), verticalAlignment = Alignment.CenterVertically) {
            val photo = rememberRemoteImage(info?.photoUrl)
            Box(Modifier.size(QsSpace.s80).clip(CircleShape).background(c.soft).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
                if (photo != null) Image(photo, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
                else {
                    val words = author.name.split(" ").filter { it.firstOrNull()?.isLetter() == true }
                    val initials = listOfNotNull(words.firstOrNull()?.take(1), words.drop(1).lastOrNull()?.take(1)).joinToString("")
                    Text(initials, style = QsTheme.headline(26), color = c.ink)
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
                Text(author.name, style = QsTheme.headline(28), color = c.ink, modifier = Modifier.semantics { heading() })
                info?.years?.let { Text(it, style = QsType.subheadline, color = c.ink2) }
                if (state == AuthorLoad.Loaded && books.isNotEmpty()) {
                    Text(if (books.size == 1) "1 book in the catalogue" else "${books.size} books in the catalogue", style = QsType.footnote, color = c.ink2)
                }
            }
        }
        info?.bio?.let { bio ->
            Column(Modifier.animateContentSize(), verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
                Text(bio, style = QsType.subheadline, color = c.ink, maxLines = if (expanded) Int.MAX_VALUE else 4)
                if (!expanded && bio.length > 220) Box(
                    Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "More") { expanded = true },
                    contentAlignment = Alignment.CenterStart,
                ) { Text("More", style = QsType.subheadline.medium(), color = c.accentInk) }
            }
        }
        Text("Books by ${author.name}", style = QsTheme.headline(20), color = c.ink,
            modifier = Modifier.padding(top = QsSpace.s8).semantics { heading() })
        when (state) {
            AuthorLoad.Loading, AuthorLoad.Slow -> Column(
                Modifier.semantics { contentDescription = "Loading their books" }, verticalArrangement = Arrangement.spacedBy(QsSpace.s12),
            ) {
                if (state == AuthorLoad.Slow) InfoBanner("This is taking longer than usual. Open Library can be slow at busy times.")
                repeat(5) { RowSkeleton() }
            }
            AuthorLoad.Offline -> {
                EmptyState(R.drawable.ic_qs_cloudoff, "Explore needs a connection", "Your own books are all here. Try again when you’re back online.")
                Retry { attempt++ }
            }
            AuthorLoad.Failed -> {
                EmptyState(R.drawable.ic_qs_alert, "The catalogue isn’t answering", "Open Library is busy right now. Nothing is lost. Try again in a moment.")
                Retry { attempt++ }
            }
            AuthorLoad.Loaded -> if (books.isEmpty()) {
                EmptyState(R.drawable.ic_qs_book, "No books found yet", "Open Library is a shared catalogue, so their books may fill in over time.")
            } else Column(Modifier.fillMaxWidth()) {
                books.forEach { b ->
                    ResultRow(b, shelfByKey[shelfKey(b.title, b.author)]?.let(::shelfLabel), onLongClick = { menuBook = b }) { nav.openExploreBook(b, author.name) }
                }
            }
        }
    }
}
