package app.quietreading.app

import app.quietreading.feature.friends.friendsGraph
import android.content.res.Configuration
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.navigation.compose.NavHost
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.compose.runtime.rememberCoroutineScope
import kotlinx.coroutines.launch
import app.quietreading.feature.plus.TrialBar
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import app.quietreading.data.Keys
import app.quietreading.data.WorkBackfill
import app.quietreading.data.ReadingTimer
import app.quietreading.feature.book.BookRoutes
import app.quietreading.data.LocalApp
import app.quietreading.data.current
import app.quietreading.data.rememberPref
import app.quietreading.designsystem.QsMotion
import app.quietreading.designsystem.QsTheme
import app.quietreading.designsystem.QuietReadingTheme
import app.quietreading.designsystem.ThemeId
import app.quietreading.designsystem.components.AppTab
import app.quietreading.designsystem.components.LocalNotifier
import app.quietreading.designsystem.components.NotificationHost
import app.quietreading.designsystem.components.Notifier
import app.quietreading.designsystem.components.QsTabBar
import app.quietreading.designsystem.components.QsTabRail
import app.quietreading.feature.add.AddSheet
import app.quietreading.feature.add.addGraph
import app.quietreading.feature.book.bookGraph
import app.quietreading.feature.home.homeGraph
import app.quietreading.feature.explore.exploreGraph
import app.quietreading.widget.WidgetRefresher
import app.quietreading.widget.Widgets
import app.quietreading.feature.plus.PlusAccess
import app.quietreading.feature.plus.PlusPreview
import app.quietreading.feature.plus.PlusPreviewBar
import app.quietreading.feature.plus.PlusRoutes
import app.quietreading.feature.plus.plusGraph
import app.quietreading.feature.companion.companionGraph
import app.quietreading.feature.companion.CompanionButtonSlot
import app.quietreading.feature.companion.CompanionRoutes
import app.quietreading.feature.companion.FloatingAstrid
import app.quietreading.feature.quotes.quotesGraph
import app.quietreading.feature.library.libraryGraph
import app.quietreading.feature.onboarding.OnboardingFlow
import app.quietreading.feature.onboarding.onboardingGraph
import app.quietreading.feature.settings.settingsGraph
import app.quietreading.feature.stats.statsGraph

/** Resolves the theme, shows Flow 1 on first launch, then the one navigation used everywhere. */
@Composable
fun QuietReadingApp(link: String? = null, onLinkHandled: () -> Unit = {}) {
    val app = LocalApp.current
    val context = LocalContext.current
    val (themeRaw, _) = rememberPref(Keys.theme, ThemeId.Lamplight.name)
    val (forceHC, _) = rememberPref(Keys.forceHighContrast, false)
    val (plus, _) = rememberPref(Keys.plusUnlocked, false)
    val (_, setOnboardingDone) = rememberPref(Keys.onboardingDone, true)
    // Read the real value once before deciding, so nothing flashes.
    var loaded by remember { mutableStateOf(false) }
    var firstRun by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        firstRun = !app.prefs.get(Keys.onboardingDone, false)
        loaded = true
    }
    // 30 Nov 2026 redesign: the four themes were renamed; a saved old name keeps its place.
    val renamed = mapOf("PeachSage" to "Lamplight", "ClayCream" to "MorningPages", "BlushIvory" to "SeaGlass", "LavenderMist" to "StoneInk")
    val chosen = ThemeId.entries.firstOrNull { it.name == (renamed[themeRaw] ?: themeRaw) || it.name.equals(themeRaw, true) } ?: ThemeId.Lamplight
    val notifier = remember { Notifier() }

    // Flow 5 › Live preview: a Plus theme being tried on; a locked theme never sticks.
    val preview = PlusPreview.theme?.takeIf { !plus }
    LaunchedEffect(plus) { if (plus) PlusPreview.theme = null }
    LaunchedEffect(Unit) { PlusAccess.get(context).refreshEntitlement() }

    QuietReadingTheme(preview ?: chosen, forceHighContrast = forceHC, isPlus = plus || preview != null) {
        CompositionLocalProvider(LocalNotifier provides notifier) {
            NotificationHost(notifier) {
                Box(Modifier.fillMaxSize().background(QsTheme.colors.bg)) {
                    if (loaded) {
                        if (firstRun) {
                            OnboardingFlow(onFinish = { setOnboardingDone(true); firstRun = false })
                        } else {
                            MainTabs(link, onLinkHandled)
                        }
                    }
                }
            }
        }
    }
    WidgetRefresher()
    // Widget picker previews (Android 15+): drawn once per app version from sample books.
    LaunchedEffect(Unit) { runCatching { Widgets.publishPreviews(context) } }
    // Covers fill in by themselves: at launch and whenever books arrive (import, add).
    LaunchedEffect(Unit) {
        app.library.books.map { b -> b.count() }.distinctUntilChanged().collectLatest {
            app.covers.backfill(app.library, app.library.books.first())
            // Editions and series fill in quietly too (Open Library work + Wikidata).
            WorkBackfill.run(context, app.library)
        }
    }
}

@Composable
private fun MainTabs(link: String?, onLinkHandled: () -> Unit) {
    val controller = rememberNavController()
    var showAdd by rememberSaveable { mutableStateOf(false) }
    val nav = remember(controller) { AppNav(controller) { showAdd = true } }
    val entry by controller.currentBackStackEntryAsState()
    val route = entry?.destination?.route
    // Profile & Settings opens over the current tab, which stays highlighted.
    val tabRoute = if (route == Routes.SETTINGS) controller.previousBackStackEntry?.destination?.route else route
    val tab = when (tabRoute) {
        Routes.EXPLORE -> AppTab.Explore
        Routes.LIBRARY -> AppTab.Library
        Routes.STATS -> AppTab.Stats
        else -> AppTab.Home
    }
    val showNav = route == null || route in Routes.withNav
    val wide = LocalConfiguration.current.screenWidthDp >= 600 || LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE && LocalConfiguration.current.screenHeightDp >= 480
    val select: (AppTab) -> Unit = { t ->
        nav.openTab(when (t) { AppTab.Explore -> Routes.EXPLORE; AppTab.Library -> Routes.LIBRARY; AppTab.Stats -> Routes.STATS; else -> Routes.HOME })
    }
    val fade = if (QsTheme.reduceMotion) 0 else QsMotion.base

    val host: @Composable (Modifier) -> Unit = { m ->
        NavHost(
            controller, startDestination = Routes.HOME, modifier = m,
            enterTransition = { fadeIn(tween(fade)) }, exitTransition = { fadeOut(tween(fade)) },
        ) {
            homeGraph(nav)
            exploreGraph(nav)
            libraryGraph(nav)
            addGraph(nav)
            statsGraph(nav)
            settingsGraph(nav)
            friendsGraph(nav)
            onboardingGraph(nav)
            bookGraph(nav)
            quotesGraph(nav)
            plusGraph(nav)
            companionGraph(nav)
        }
    }

    val app = LocalApp.current
    // 5.2 › Free week: it ends on time when the app comes back, and "Your free week has ended" shows once.
    val ctxPlus = LocalContext.current
    val plusAccess = remember { PlusAccess.get(ctxPlus) }
    val resumeScope = rememberCoroutineScope()
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        resumeScope.launch { if (plusAccess.checkTrialEnded()) controller.navigate(PlusRoutes.PLUS) { launchSingleTop = true } }
    }
    // 5.2 › Last 2 days: a small bar on Home, never a pop-up.
    var trialBarHidden by rememberSaveable { mutableStateOf(false) }
    val trialDays = (plusAccess.trial as? PlusAccess.Trial.Active)?.daysLeft?.takeIf {
        it <= 2 && !plusAccess.isPurchased && !trialBarHidden && PlusPreview.theme == null && (route == null || route == Routes.HOME)
    }
    val openPlus = { controller.navigate(PlusRoutes.PLUS) { launchSingleTop = true } }
    // Trying on a theme shows it where it matters most: Home.
    LaunchedEffect(PlusPreview.theme) { if (PlusPreview.theme != null) nav.openTab(Routes.HOME) }
    // Reading timer stopped (book page or notification): open the page update with the minutes read.
    val ctx = LocalContext.current
    LaunchedEffect(Unit) { ReadingTimer.load(ctx) }
    val timerDone = ReadingTimer.finished
    LaunchedEffect(timerDone) {
        val (bookId, minutes) = timerDone ?: return@LaunchedEffect
        ReadingTimer.finished = null
        nav.openBook(bookId)
        nav.controller.navigate(BookRoutes.update(bookId, minutes))
    }
    LaunchedEffect(link) {
        val url = link ?: return@LaunchedEffect
        onLinkHandled()
        val current = app.library.books.first().current
        DeepLinks.open(url, nav, current?.id)
    }

    CompositionLocalProvider(LocalAppNav provides nav) {
    if (wide && showNav) {
        Row(Modifier.fillMaxSize()) {
            QsTabRail(tab, select, onAdd = { showAdd = true }, top = { CompanionButtonSlot(nav, inRail = true) })
            Column(Modifier.weight(1f)) {
                host(Modifier.weight(1f))
                PlusPreviewBar(onGetPlus = { controller.navigate(PlusRoutes.PLUS) })
                if (trialDays != null) TrialBar(trialDays, onKeepPlus = openPlus, onClose = { trialBarHidden = true })
            }
        }
    } else {
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.weight(1f)) {
                host(Modifier.fillMaxSize())
                // Astrid's button on every screen except her own chat; the reader can drag it out of the way.
                if (route != CompanionRoutes.CHAT) FloatingAstrid(nav)
            }
            if (showNav) PlusPreviewBar(onGetPlus = { controller.navigate(PlusRoutes.PLUS) })
            if (showNav && trialDays != null) TrialBar(trialDays, onKeepPlus = openPlus, onClose = { trialBarHidden = true })
            if (showNav) QsTabBar(tab, select, onAdd = { showAdd = true })
        }
    }
    }
    if (showAdd) AddSheet(nav, onDismiss = { showAdd = false })
}
