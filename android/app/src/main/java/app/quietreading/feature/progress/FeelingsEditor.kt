package app.quietreading.feature.progress

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.core.content.edit
import app.quietreading.R
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.ChipFlow
import app.quietreading.designsystem.components.QsChip
import app.quietreading.designsystem.semibold
import app.quietreading.feature.book.QsTextField

/**
 * Feelings a reader can tag a book with (same as iOS `Feelings`): a wide, calm range;
 * feelings the reader adds are kept and offered next time.
 */
object Feelings {
    val suggested = listOf("Cozy", "Hopeful", "Heartwarming", "Funny", "Romantic", "Moving", "Sad",
        "Dark", "Tense", "Mysterious", "Adventurous", "Thoughtful", "Inspiring",
        "Challenging", "Slow", "Fast-paced", "Comforting", "Re-read")
    private const val PREFS = "quiet_reading"
    private const val KEY = "customFeelings"

    fun custom(context: Context): List<String> =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, "").orEmpty().split("|").filter { it.isNotBlank() }

    /** Adds a feeling to the saved options (case-insensitive, no duplicates). */
    fun remember(context: Context, feeling: String) {
        val all = suggested + custom(context)
        if (all.any { it.equals(feeling, ignoreCase = true) }) return
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit { putString(KEY, (custom(context) + feeling).joinToString("|")) }
    }
}

/** "How did it feel?" chips with "+ Add" for your own. Used by the Finished moment and Moods in a book's details. */
@Composable
fun FeelingsChips(moods: SnapshotStateList<String>, extra: List<String> = emptyList()) {
    val c = QsTheme.colors
    val context = LocalContext.current
    val custom = remember { mutableStateListOf<String>().apply { addAll(Feelings.custom(context)) } }
    var adding by remember { mutableStateOf(false) }
    var newFeeling by remember { mutableStateOf("") }
    val seen = mutableSetOf<String>()
    val options = (Feelings.suggested + custom + extra).filter { seen.add(it.lowercase()) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
        Text("How did it feel?", style = QsType.subheadline.semibold(), color = c.ink, modifier = Modifier.semantics { heading() })
        ChipFlow {
            options.forEach { m -> QsChip(m, selected = m in moods) { if (m in moods) moods.remove(m) else moods.add(m) } }
            QsChip("Add", icon = R.drawable.ic_qs_plus, modifier = Modifier.semantics { contentDescription = "Add a feeling" }) { adding = true }
        }
    }
    if (adding) AlertDialog(
        onDismissRequest = { adding = false; newFeeling = "" },
        containerColor = c.surface,
        title = { Text("Add a feeling", style = QsTheme.headline(22), color = c.ink) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
                Text("It’s saved for your next books too.", style = QsType.subheadline, color = c.ink2)
                QsTextField(newFeeling, { newFeeling = it.take(30) }, placeholder = "For example: Nostalgic")
            }
        },
        confirmButton = {
            TextButton({
                val f = newFeeling.trim()
                if (f.isNotEmpty()) {
                    val existing = options.firstOrNull { it.equals(f, ignoreCase = true) }
                    if (existing == null) { Feelings.remember(context, f); custom.clear(); custom.addAll(Feelings.custom(context)) }
                    val pick = existing ?: f
                    if (pick !in moods) moods.add(pick)
                }
                newFeeling = ""; adding = false
            }) { Text("Add", color = c.accentInk, style = QsType.body.semibold()) }
        },
        dismissButton = { TextButton({ adding = false; newFeeling = "" }) { Text("Cancel", color = c.accentInk, style = QsType.body) } },
    )
}
