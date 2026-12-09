package app.quietreading.feature.explore

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import app.quietreading.R
import app.quietreading.app.AppNav
import app.quietreading.data.SeriesCache
import app.quietreading.data.WorkIndex
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.QsIcon
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.feature.book.rememberAllBooks
import app.quietreading.feature.progress.gentleAppear
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.DecimalFormat

/**
 * A series, in order (Kaja, 30 Nov; same as iOS `SeriesView`): tap "Book 2 of The Expanse" under a title,
 * or Series on a book's page. Every book is a row with its cover; tap it for the book page (yours if it's on your shelf).
 * Order and titles come from Wikidata, covers and details from Open Library.
 */
@Composable
internal fun SeriesScreen(series: WorkIndex.Series, author: String, backTitle: String, nav: AppNav) {
    val c = QsTheme.colors
    val context = LocalContext.current
    val shelf = rememberAllBooks().orEmpty()
    val scope = rememberCoroutineScope()
    var members by remember { mutableStateOf<List<WorkIndex.Member>>(emptyList()) }
    var loaded by remember { mutableStateOf(false) }
    val found = remember { mutableStateMapOf<Double, ExploreBook>() }

    fun mine(title: String) = shelf.firstOrNull { shelfKey(it.title, it.author) == shelfKey(title, author) }

    LaunchedEffect(series.id) {
        members = SeriesCache.members(context, series.id)?.ifEmpty { null } ?: WorkIndex.members(series.id)
        loaded = true
        // Covers and details, a few at a time (Open Library is slow when busy).
        coroutineScope {
            members.mapIndexed { i, m ->
                async {
                    delay(200L * i)
                    ExploreCatalog.find(m.title, author)?.let { found[m.number] = it }
                }
            }.awaitAll()
        }
    }

    fun open(m: WorkIndex.Member) {
        mine(m.title)?.let { nav.openBook(it.id); return }
        found[m.number]?.let { nav.openExploreBook(it, series.name); return }
        scope.launch { ExploreCatalog.find(m.title, author)?.let { found[m.number] = it; nav.openExploreBook(it, series.name) } }
    }

    FlowScreen(title = null, onBack = nav::back, backLabel = "Back to $backTitle") {
        Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
            Text(series.name, style = QsTheme.headline(28), color = c.ink, modifier = Modifier.semantics { heading() })
            Text(
                when {
                    !loaded || members.isEmpty() -> author
                    members.size == 1 -> "1 book · $author"
                    else -> "${members.size} books · $author"
                },
                style = QsType.subheadline, color = c.ink2,
            )
        }
        when {
            !loaded -> Column(
                Modifier.clearAndSetSemantics { contentDescription = "Loading the series" },
                verticalArrangement = Arrangement.spacedBy(QsSpace.s12),
            ) { repeat(4) { RowSkeleton() } }
            members.isEmpty() -> EmptyState(R.drawable.ic_qs_library, "No book list yet",
                "Wikidata doesn’t list the books in this series yet. It’s a shared catalogue, so it may fill in over time.")
            else -> Column(Modifier.fillMaxWidth().gentleAppear()) {
                members.forEach { m ->
                    val label = "Book ${DecimalFormat("0.#").format(m.number)}"
                    Column(Modifier.padding(top = QsSpace.s12)) {
                        Text(label, style = QsType.caption.medium(), color = c.ink2)
                        val b = found[m.number]
                        if (b != null) {
                            ResultRow(b, mine(m.title)?.let(::shelfLabel)) { open(m) }
                        } else Row(
                            Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid)
                                .pressable(label = "Opens the book") { open(m) }
                                .semantics(mergeDescendants = true) {},
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(m.title, style = QsTheme.headline(17), color = c.ink, modifier = Modifier.weight(1f))
                            QsIcon(R.drawable.ic_qs_chevron, tint = c.ink2, size = QsSize.iconS)
                        }
                    }
                }
            }
        }
    }
}
