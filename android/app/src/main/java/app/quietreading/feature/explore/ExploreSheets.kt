package app.quietreading.feature.explore

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.sp
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.ChipFlow
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsChip
import app.quietreading.designsystem.components.QsSegmented
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import app.quietreading.designsystem.semibold
import app.quietreading.feature.add.QsTextField
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.NumberFormat

/**
 * Flow 12 › 2 · Filters: genre, length, published, author and language.
 * Changes apply with "Show 24 books" (the count is live); Clear resets everything.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ExploreFiltersSheet(filters: ExploreFilters, text: String, onApply: (ExploreFilters) -> Unit, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    var draft by remember { mutableStateOf(filters) }
    var authorText by remember { mutableStateOf(filters.author.orEmpty()) }
    var count by remember { mutableStateOf<Int?>(null) }
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val scope = rememberCoroutineScope()

    LaunchedEffect(draft) {
        count = null
        delay(350)
        count = ExploreCatalog.count(text, draft)
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss, sheetState = state, containerColor = c.surface,
        shape = RoundedCornerShape(topStart = QsTheme.shapes.sheet, topEnd = QsTheme.shapes.sheet),
    ) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = QsSpace.s20), verticalAlignment = Alignment.CenterVertically) {
                Text("Filters", style = QsTheme.headline(22), color = c.ink, modifier = Modifier.weight(1f).semantics { heading() })
                Box(
                    Modifier.heightIn(min = QsSize.touchAndroid)
                        .pressable(enabled = !draft.isEmpty, label = "Clear filters") { draft = ExploreFilters(); authorText = "" }
                        .padding(horizontal = QsSpace.s4),
                    contentAlignment = Alignment.Center,
                ) { Text("Clear", style = QsType.subheadline.medium(), color = if (draft.isEmpty) c.disabledInk else c.accentInk) }
            }
            Column(
                Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = QsSpace.s20, vertical = QsSpace.s16),
                verticalArrangement = Arrangement.spacedBy(QsSpace.s20),
            ) {
                Group("Genre") {
                    ChipFlow {
                        ExploreGenre.entries.forEach { g ->
                            QsChip(g.title, g in draft.genres) {
                                draft = draft.copy(genres = if (g in draft.genres) draft.genres - g else draft.genres + g)
                            }
                        }
                    }
                }
                Group("Length") {
                    QsSegmented(listOf(ExploreLength.Any to "Any", ExploreLength.Under300 to "Under 300", ExploreLength.Over300 to "300+"), draft.length) {
                        draft = draft.copy(length = it)
                    }
                }
                Group("Published") {
                    ChipFlow { ExplorePublished.entries.forEach { p -> QsChip(p.title, draft.published == p) { draft = draft.copy(published = p) } } }
                }
                Group("Author") {
                    QsTextField(authorText, { a ->
                        authorText = a
                        draft = draft.copy(author = a.trim().ifEmpty { null })
                    }, "Any author", capitalization = KeyboardCapitalization.Words)
                }
                Group("Language") {
                    QsSegmented(listOf(ExploreLanguage.English to "English", ExploreLanguage.Any to "All languages"), draft.language) {
                        draft = draft.copy(language = it)
                    }
                }
            }
            Box(Modifier.fillMaxWidth().padding(horizontal = QsSpace.s20).padding(top = QsSpace.s12, bottom = QsSpace.s24)) {
                val n = count
                val label = when (n) {
                    null -> "Show books"
                    0 -> "No books match"
                    1 -> "Show 1 book"
                    else -> "Show ${NumberFormat.getInstance().format(n)} books"
                }
                QsButton(label, { scope.launch { state.hide() }.invokeOnCompletion { onApply(draft) } }, enabled = n != 0)
            }
        }
    }
}

@Composable
private fun Group(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
        Text(title.uppercase(), style = QsType.caption.semibold().copy(letterSpacing = 0.72.sp), color = QsTheme.colors.ink2,
            modifier = Modifier.semantics { heading() })
        content()
    }
}
