package app.quietreading.feature.onboarding

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import app.quietreading.data.Handle
import app.quietreading.data.Keys
import app.quietreading.data.rememberPref
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.ThemeId
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.semibold
import app.quietreading.feature.settings.QsTextField

/** Figma › 1.2 · Step 10 "Make it yours" (Kaja, 14 Dec 2026): name, @name, goal, and one of the two free themes,
 *  applied the moment it's tapped. Same as iOS `MakeItYoursView`. */
@Composable
fun MakeItYoursStep(onBack: () -> Unit, onContinue: () -> Unit) {
    val c = QsTheme.colors
    val (name, setName) = rememberPref(Keys.name, "")
    val (handle, setHandle) = rememberPref(Keys.handle, "")
    val (goal, setGoal) = rememberPref(Keys.goal, 0)
    val (themeRaw, setTheme) = rememberPref(Keys.theme, ThemeId.Lamplight.name)
    var nameDraft by rememberSaveable { mutableStateOf("") }
    var handleDraft by rememberSaveable { mutableStateOf("") }
    var touched by rememberSaveable { mutableStateOf(false) }
    var goalDraft by rememberSaveable { mutableStateOf("") }
    var loaded by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(name, handle, goal) {
        if (!loaded) {
            nameDraft = name; goalDraft = if (goal > 0) goal.toString() else ""
            if (handle.isEmpty()) handleDraft = Handle.make(name) else { handleDraft = handle; touched = true }
            loaded = true
        }
    }
    val free = listOf(ThemeId.Lamplight, ThemeId.MorningPages)
    LaunchedEffect(themeRaw) { if (free.none { it.name == themeRaw }) setTheme(ThemeId.Lamplight.name) }
    val problem = if (handleDraft.isEmpty()) null else Handle.problem(Handle.clean(handleDraft))

    FlowScreen(null, onBack = onBack, actions = {
        QsButton("Continue", {
            setName(nameDraft.trim())
            setHandle(Handle.clean(handleDraft).ifEmpty { Handle.make(nameDraft) })
            setGoal(goalDraft.filter { it.isDigit() }.toIntOrNull() ?: 0)
            onContinue()
        }, Modifier.fillMaxWidth(), enabled = problem == null)
    }) {
        Text("Make it yours", style = QsTheme.headline(32), color = c.ink, modifier = Modifier.semantics { heading() })
        QsTextField("Your name", nameDraft, { nameDraft = it; if (!touched) handleDraft = Handle.make(it) })
        Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
            QsTextField("Your @name", handleDraft, { handleDraft = it; touched = true }, error = problem != null)
            Text(problem ?: "Friends find you by it. Change it in Profile any time.", style = QsType.footnote, color = if (problem == null) c.ink2 else c.error)
        }
        Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s4)) {
            QsTextField("Yearly reading goal (optional)", goalDraft, { goalDraft = it.filter(Char::isDigit) },
                keyboard = KeyboardOptions(keyboardType = KeyboardType.Number))
            Text("You can change or turn it off any time.", style = QsType.footnote, color = c.ink2)
        }
        Text("Theme", style = QsType.subheadline.semibold(), color = c.ink, modifier = Modifier.semantics { heading() })
        free.forEach { t ->
            Row(Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid).pressable(label = t.displayName) { setTheme(t.name) },
                verticalAlignment = Alignment.CenterVertically) {
                RadioButton(themeRaw == t.name, { setTheme(t.name) }, colors = RadioButtonDefaults.colors(selectedColor = c.accent, unselectedColor = c.lineStrong))
                Text(t.displayName, style = QsType.body, color = c.ink)
            }
        }
        Text("It changes straight away, so you can see it. More themes come with Plus.", style = QsType.footnote, color = c.ink2)
    }
}
