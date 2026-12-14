package app.quietreading.feature.onboarding

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.verticalScroll
import app.quietreading.designsystem.components.pressable
import app.quietreading.designsystem.medium
import kotlinx.coroutines.launch
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.quietreading.R
import app.quietreading.data.LocalApp
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QsType
import app.quietreading.designsystem.components.BookCover
import app.quietreading.designsystem.components.CoverFrame
import app.quietreading.designsystem.components.EmptyState
import app.quietreading.designsystem.components.FlowScreen
import app.quietreading.designsystem.components.InfoBanner
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.QsButton
import app.quietreading.designsystem.components.QsButtonKind
import app.quietreading.designsystem.components.QsListCard
import app.quietreading.designsystem.components.QsListRow
import app.quietreading.designsystem.components.QsLogo
import app.quietreading.designsystem.components.QsProgressBar
import app.quietreading.designsystem.semibold

/** File types the system picker offers for a Goodreads / StoryGraph export. */
val CsvTypes = arrayOf("text/csv", "text/comma-separated-values", "text/plain", "application/csv", "application/vnd.ms-excel", "text/*")

private enum class Step { MakeItYours, Sources, Importing, Widget, NotReady }

/** Flow 1 · First launch & import: Landing → Make it yours → Bring your books → Importing → Add your widget → Home. */
@Composable
fun OnboardingFlow(onFinish: () -> Unit) {
    val path = remember { mutableStateListOf<Step>() }
    BackHandler(enabled = path.isNotEmpty()) { path.removeAt(path.lastIndex) }
    val back = { path.removeAt(path.lastIndex); Unit }

    when (path.lastOrNull()) {
        null -> LandingStep(onGetStarted = { path.add(Step.MakeItYours) }, onHaveAccount = { path.add(Step.NotReady) })
        Step.MakeItYours -> MakeItYoursStep(onBack = back, onContinue = { path.add(Step.Sources) })
        Step.Sources -> SourcesStep(
            onBack = back,
            onImportStarted = { path.add(Step.Importing) },
            onStartFresh = { path.add(Step.Widget) },
            onNotReady = { path.add(Step.NotReady) },
        )
        Step.Importing -> ImportingStep(onBack = back, onContinue = { if (path.lastOrNull() == Step.Importing) path.add(Step.Widget) })
        Step.Widget -> WidgetStep(onBack = back, onDone = onFinish)
        Step.NotReady -> FlowScreen(null, onBack = back, actions = { QsButton("Go back", back) }) {
            EmptyState(R.drawable.ic_qs_info, "This comes in a later update", "For now you can import a CSV file or start fresh.")
        }
    }
}

/** Screen title in the heading font (30 in Figma). */
@Composable
fun OnboardingTitle(text: String) {
    Text(text, style = QsTheme.headline(30), color = QsTheme.colors.ink, modifier = Modifier.semantics { heading() })
}

// Step 1 · Intro (onboarding v3, same as iOS LandingView)

private data class IntroPage(@androidx.annotation.DrawableRes val image: Int, val title: String, val body: String, val picture: String)

/** Five short pages before the reader starts. Skip jumps to the last page; the last page starts the app. */
private val introPages = listOf(
    IntroPage(R.drawable.onboarding_widget, "Your bookshelf, right on your home screen",
        "A widget shows the book you’re reading. Update your page with one tap.",
        "A reading widget with A Court of Thorns and Roses, and The Way of Kings, Dungeon Crawler Carl and The Women up next."),
    IntroPage(R.drawable.onboarding_shelf, "Photograph your shelf, add it all at once",
        "Point the camera at the spines, check the list, and add every book to your library in one go.",
        "A photo of a bookshelf and a card saying 12 new books found, with an Add all to library button."),
    IntroPage(R.drawable.onboarding_astrid, "Let Astrid help with your next pick",
        "Tell her what you’re in the mood for. She picks real books and tells you why. Her button is on every screen, and you can drag it out of the way. Astrid is an AI.",
        "A chat where a reader asks for something like A Court of Thorns and Roses, and Astrid suggests Throne of Glass."),
    IntroPage(R.drawable.onboarding_rate, "Track your books and rate them",
        "Reading, finished or saved for later. Half stars, moods and a note when you finish.",
        "Books marked Reading, Finished and Want to read, and a rating card with four and a half stars."),
    IntroPage(R.drawable.onboarding_stats, "Stats and stamps make it more fun",
        "See your reading year, keep a weekly rhythm and collect stamps. No streaks, rest days are fine.",
        "A yearly goal ring at 18 of 30 books, reading stamps and a new stamp: Night owl."),
)

@Composable
private fun LandingStep(onGetStarted: () -> Unit, onHaveAccount: () -> Unit) {
    val c = QsTheme.colors
    val pager = androidx.compose.foundation.pager.rememberPagerState { introPages.size }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
    val reduce = QsTheme.reduceMotion
    val isLast = pager.currentPage == introPages.lastIndex
    fun go(i: Int) = scope.launch { if (reduce) pager.scrollToPage(i) else pager.animateScrollToPage(i) }
    LaunchedEffect(pager.currentPage) { haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.SegmentTick) }

    Column(Modifier.fillMaxSize().background(c.bg).statusBarsPadding()) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = QsSize.touchAndroid).padding(start = QsSpace.s20, end = QsSpace.s8, top = QsSpace.s8),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            QsLogo()
            Box(Modifier.weight(1f))
            if (!isLast) Box(Modifier.heightIn(min = QsSize.touchAndroid).pressable(label = "Skip") { go(introPages.lastIndex) }
                .padding(horizontal = QsSpace.s12), contentAlignment = Alignment.Center) {
                Text("Skip", style = QsType.body.medium(), color = c.accentInk)
            }
        }
        androidx.compose.foundation.pager.HorizontalPager(pager, Modifier.weight(1f).fillMaxWidth(), verticalAlignment = Alignment.Top) { i ->
            val page = introPages[i]
            Column(
                Modifier.fillMaxSize().verticalScroll(androidx.compose.foundation.rememberScrollState())
                    .padding(horizontal = QsSpace.s20).padding(top = QsSpace.s16, bottom = QsSpace.s24),
                verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
            ) {
                // Transparent illustration with its own soft glow, so it blends into the page background.
                androidx.compose.foundation.Image(
                    androidx.compose.ui.res.painterResource(page.image), page.picture,
                    Modifier.fillMaxWidth().aspectRatio(351f / 340f), contentScale = androidx.compose.ui.layout.ContentScale.Fit,
                )
                Text(page.title, style = QsTheme.headline(30), color = c.ink, modifier = Modifier.semantics { heading() })
                Text(page.body, style = QsType.body, color = c.ink2)
            }
        }
        Column(
            Modifier.fillMaxWidth().background(c.bg).navigationBarsPadding()
                .padding(horizontal = QsSpace.s20).padding(top = QsSpace.s12, bottom = QsSpace.s24),
            verticalArrangement = Arrangement.spacedBy(QsSpace.s16),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            PageDots(introPages.size, pager.currentPage)
            Column(verticalArrangement = Arrangement.spacedBy(QsSpace.s12)) {
                if (isLast) {
                    QsButton("Get started", onGetStarted)
                    QsButton("I already have an account", onHaveAccount, kind = QsButtonKind.Secondary)
                } else {
                    QsButton("Next", { go(pager.currentPage + 1) })
                }
            }
        }
    }
}

/** Page dots (Figma › Onboarding v2): the current page is a short accent bar, the others lineStrong dots. */
@Composable
private fun PageDots(count: Int, index: Int) {
    val c = QsTheme.colors
    Row(
        Modifier.clearAndSetSemantics { contentDescription = "Page ${index + 1} of $count" },
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s8),
    ) {
        repeat(count) { i ->
            val w by androidx.compose.animation.core.animateDpAsState(if (i == index) QsSpace.s20 + QsSpace.s2 else QsSpace.s8, label = "dot")
            Box(Modifier.size(w, QsSpace.s8).background(if (i == index) c.accent else c.lineStrong, CircleShape))
        }
    }
}

/** The four sample covers fanned over a soft circle (Figma: Landing › Covers). Illustration geometry from the design. */
@Composable
fun CoverFan(modifier: Modifier = Modifier) {
    val covers = listOf(
        Triple(R.drawable.cover_quiet_orchard, -115 to 12, 8f),
        Triple(R.drawable.cover_salt_pages, -18 to -36, -5f),
        Triple(R.drawable.cover_north_library, 52 to -4, 3f),
        Triple(R.drawable.cover_winter_tea, 126 to -46, -9f),
    )
    Box(modifier.fillMaxWidth().height(300.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
        Box(Modifier.size(250.dp).background(QsTheme.colors.soft, CircleShape))
        covers.forEach { (res, xy, angle) ->
            CoverFrame(ImageBitmap.imageResource(res), "", Modifier.offset(xy.first.dp, xy.second.dp).rotate(angle), width = 96.dp)
        }
    }
}

// Step 2 · Bring your books

@Composable
private fun SourcesStep(onBack: () -> Unit, onImportStarted: () -> Unit, onStartFresh: () -> Unit, onNotReady: () -> Unit) {
    val context = LocalContext.current
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) {
            ImportSession.start(context, uri, env, notifier)
            onImportStarted()
        }
    }
    var showLink by remember { mutableStateOf(false) }
    if (showLink) GoodreadsLinkSheet(onStarted = onImportStarted, onDismiss = { showLink = false })
    var showKindle by remember { mutableStateOf(false) }
    if (showKindle) KindleNotebookScreen(onStarted = onImportStarted, onClose = { showKindle = false })
    FlowScreen(null, onBack = onBack) {
        OnboardingTitle("Bring your books")
        Text("Choose where your reading lives today. You can add more later.", style = QsType.subheadline, color = QsTheme.colors.ink2)
        // Figma › Flow 1 › Bring your books (33:29, 7 Dec): CSV, Goodreads link, Kindle, Start fresh.
        QsListCard(rows = listOfNotNull(
            { QsListRow(R.drawable.ic_qs_file, "Import CSV file", "From Goodreads or StoryGraph") { picker.launch(CsvTypes) } },
            if (GoodreadsLink.isOffered) { { QsListRow(R.drawable.ic_qs_link, "Goodreads profile link", "Reads your public shelves") { showLink = true } } } else null,
            { QsListRow(R.drawable.ic_qs_book, "Kindle · one-time sync", "Sign in to Amazon to fetch your books and highlights") { showKindle = true } },
            { QsListRow(R.drawable.ic_qs_plus, "Start fresh", "Add books by photo or search", onClick = onStartFresh) },
        ))
        InfoBanner("We never ask for your Goodreads password.")
    }
}

// Step 3 · Importing your books

@Composable
private fun ImportingStep(onBack: () -> Unit, onContinue: () -> Unit) {
    val c = QsTheme.colors
    val s = ImportSession
    val context = LocalContext.current
    val env = LocalApp.current
    val notifier = LocalNotifier.current
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri: Uri? ->
        if (uri != null) ImportSession.start(context, uri, env, notifier)
    }
    LaunchedEffect(s.phase, s.asksAboutShelves) { if (s.phase == ImportSession.Phase.Finished && !s.asksAboutShelves) onContinue() }
    app.quietreading.feature.library.OwnShelvesPrompt()

    FlowScreen(null, onBack = onBack, actions = {
        QsButton("Continue in the background", onContinue, kind = QsButtonKind.Secondary)
    }) {
        OnboardingTitle("Importing your books")
        Text(
            "${s.done} of ${s.total}", style = QsTheme.headline(40), color = c.accentInk,
            modifier = Modifier.semantics { contentDescription = "${s.done} of ${s.total} books matched" },
        )
        QsProgressBar(s.fraction)
        Text("Matching editions and covers…", style = QsType.subheadline, color = c.ink2)
        if (s.recentCovers.isNotEmpty()) {
            Row(horizontalArrangement = Arrangement.spacedBy(QsSpace.s20)) {
                s.recentCovers.forEach { BookCover(it, "", width = QsSize.coverM) }
            }
        }
        if (s.missingCovers > 0) InfoBanner("${s.missingCovers} books have no cover yet. You can add your own photo later.")
    }
    if (s.phase == ImportSession.Phase.Failed) CouldNotReadDialog(onTryAgain = { s.reset(); picker.launch(CsvTypes) }, onDismiss = { s.reset(); onBack() })
}

/** "We couldn’t read this file" with Help and Try again. */
@Composable
fun CouldNotReadDialog(onTryAgain: () -> Unit, onDismiss: () -> Unit) {
    val c = QsTheme.colors
    val uri = LocalUriHandler.current
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = c.surface,
        title = { Text("We couldn’t read this file", style = QsTheme.headline(22), color = c.ink) },
        text = { Text("Make sure it’s the CSV from Goodreads › My Books › Import and export, or from StoryGraph › Manage account.", style = QsType.body, color = c.ink2) },
        confirmButton = { TextButton(onTryAgain) { Text("Try again", style = QsType.body.semibold(), color = c.accentInk) } },
        dismissButton = { TextButton({ uri.openUri("https://www.goodreads.com/review/import") }) { Text("Help", style = QsType.body, color = c.accentInk) } },
    )
}

// Step 4 · Add your reading widget

@Composable
private fun WidgetStep(onBack: () -> Unit, onDone: () -> Unit) {
    val c = QsTheme.colors
    FlowScreen(null, onBack = onBack, actions = {
        QsButton("Done", onDone)
        QsButton("Remind me later", onDone, kind = QsButtonKind.Text)
    }) {
        OnboardingTitle("Add your reading widget")
        Box(Modifier.fillMaxWidth().background(c.soft, RoundedCornerShape(QsTheme.shapes.card)).padding(QsSpace.s20), contentAlignment = Alignment.Center) {
            WidgetPreview()
        }
        StepRow(1, "Touch and hold an empty spot on your Home screen")
        StepRow(2, "Tap Widgets")
        StepRow(3, "Find Quiet Reading and drag a widget into place")
    }
}

@Composable
private fun StepRow(number: Int, text: String) {
    val c = QsTheme.colors
    Row(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) { contentDescription = "Step $number. $text" },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(QsSpace.s12),
    ) {
        Box(Modifier.size(QsSize.iconL + QsSpace.s4).background(c.accent, CircleShape), contentAlignment = Alignment.Center) {
            Text("$number", style = QsType.subheadline.semibold(), color = c.onAccent)
        }
        Text(text, style = QsType.subheadline, color = c.ink, modifier = Modifier.weight(1f))
    }
}

/** Small widget mock-up (Figma: Widget · small, 158 × 158). Illustration only. */
@Composable
private fun WidgetPreview() {
    val c = QsTheme.colors
    val shape = RoundedCornerShape(22.dp)
    Column(
        Modifier.size(158.dp).background(c.surface, shape).border(0.75.dp, c.line, shape).padding(QsSpace.s12)
            .clearAndSetSemantics { contentDescription = "Example of the reading widget, showing your current book with an Update button" },
        verticalArrangement = Arrangement.spacedBy(QsSpace.s8),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(QsSpace.s8)) {
            CoverFrame(ImageBitmap.imageResource(R.drawable.cover_quiet_orchard), "", width = QsSpace.s40)
            Box(Modifier.height(36.dp).background(c.accent, CircleShape).padding(horizontal = QsSpace.s12), contentAlignment = Alignment.Center) {
                Text("Update", style = QsType.subheadline.semibold(), color = c.onAccent)
            }
        }
        Text("The Quiet Orchard", style = QsTheme.headline(13), color = c.ink, maxLines = 1)
        QsProgressBar(0.46f)
        Text("p. 142 · 46%", style = QsType.caption2, color = c.ink2)
    }
}
