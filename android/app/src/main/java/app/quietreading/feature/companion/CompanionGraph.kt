package app.quietreading.feature.companion

import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.draw.scale
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import app.quietreading.designsystem.QsTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.navigation.NavGraphBuilder
import androidx.navigation.compose.composable
import app.quietreading.app.AppNav
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace

object CompanionRoutes {
    const val CHAT = "companion"
    const val SETTINGS = "companion/settings"
}

/** Flow 12 · Astrid: the chat (consent first) and Astrid & privacy. */
fun NavGraphBuilder.companionGraph(nav: AppNav) {
    composable(CompanionRoutes.CHAT) { CompanionScreen(nav) }
    composable(CompanionRoutes.SETTINGS) { CompanionSettingsScreen(nav) }
}

/**
 * Floating Astrid button over the tab screens: bottom-right, 20 dp from the edge and 16 dp above the tab bar.
 * In the rail (unfolded foldables) it docks above the navigation at 48 dp.
 */
@Composable
fun CompanionButtonSlot(nav: AppNav, modifier: Modifier = Modifier, inRail: Boolean = false, floating: Boolean = false) {
    // Astrid is part of Plus (7 Dec 2026): without it (or after the free week) the button opens the Plus screen.
    val (plus, _) = app.quietreading.data.rememberPref(app.quietreading.data.Keys.plusUnlocked, false)
    val open = {
        nav.controller.navigate(if (plus) CompanionRoutes.CHAT else app.quietreading.feature.plus.PlusRoutes.PLUS) { launchSingleTop = true }
    }
    if (inRail) CompanionButton(QsSize.button, modifier.padding(bottom = QsSpace.s12), onClick = open)
    else if (floating) CompanionButton(modifier = modifier, onClick = open)
    else CompanionButton(modifier = modifier.padding(end = QsSpace.s20, bottom = QsSpace.s16), onClick = open)
}


/** In-app camera screens currently open; Astrid's button stays out of the camera. */
object AstridCamera {
    var open by androidx.compose.runtime.mutableIntStateOf(0)
}

/** Hides Astrid's button while this screen (a camera) is showing. */
@Composable
fun HidesAstrid() {
    androidx.compose.runtime.DisposableEffect(Unit) {
        AstridCamera.open++
        onDispose { AstridCamera.open = (AstridCamera.open - 1).coerceAtLeast(0) }
    }
}

/**
 * Astrid's button on every screen of a phone or closed foldable (Kaja, 12 Dec 2026), same as iOS.
 * Starts bottom-right (20 dp from the side, 16 dp above the tab bar or the screen's bottom). The reader can drag it
 * anywhere; on release it glides to the nearest side at the height they chose, and the spot is remembered.
 * TalkBack: "Move to the left/right side" and "Move back to the corner" actions. Not over the camera.
 * Open foldables keep it docked in the rail (CompanionButtonSlot inRail).
 */
@Composable
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
fun FloatingAstrid(nav: AppNav, modifier: Modifier = Modifier) {
    if (AstridCamera.open > 0) return
    // The button never sits on the keyboard: it steps aside while typing.
    if (androidx.compose.foundation.layout.WindowInsets.Companion.isImeVisible) return
    val (savedSide, setSide) = app.quietreading.data.rememberPref(app.quietreading.data.Keys.astridSide, "right")
    val (savedHeight, setHeight) = app.quietreading.data.rememberPref(app.quietreading.data.Keys.astridHeight, 1f)
    // Local copies so the button settles at once; the stored values follow.
    var side by remember(savedSide) { mutableStateOf(savedSide) }
    var height by remember(savedHeight) { mutableStateOf(savedHeight) }
    val reduce = QsTheme.reduceMotion
    val density = androidx.compose.ui.platform.LocalDensity.current
    val top = androidx.compose.foundation.layout.WindowInsets.Companion.statusBars.getTop(density)
    androidx.compose.foundation.layout.BoxWithConstraints(modifier.fillMaxSize()) {
        val size = with(density) { 56.dp.toPx() }
        val side20 = with(density) { QsSpace.s20.toPx() }
        val gap = with(density) { QsSpace.s16.toPx() }
        val w = constraints.maxWidth.toFloat()
        val h = constraints.maxHeight.toFloat()
        val minY = top + gap
        val maxY = (h - gap - size).coerceAtLeast(minY)
        val restX = if (side == "left") side20 else w - side20 - size
        val restY = minY + height.coerceIn(0f, 1f) * (maxY - minY)
        var drag by remember { mutableStateOf(androidx.compose.ui.geometry.Offset.Zero) }
        var dragging by remember { mutableStateOf(false) }
        val spec = if (reduce) androidx.compose.animation.core.snap() else androidx.compose.animation.core.spring<Float>(dampingRatio = 0.8f, stiffness = 400f)
        val x by androidx.compose.animation.core.animateFloatAsState(restX, spec, label = "astridX")
        val y by androidx.compose.animation.core.animateFloatAsState(restY, spec, label = "astridY")
        val haptics = androidx.compose.ui.platform.LocalHapticFeedback.current
        val toOther = if (side == "right") "left" else "right"
        CompanionButtonSlot(
            nav,
            Modifier
                .offset { androidx.compose.ui.unit.IntOffset((if (dragging) restX + drag.x else x).toInt(), (if (dragging) restY + drag.y else y).toInt()) }
                .scale(if (dragging && !reduce) 1.08f else 1f)
                .pointerInput(Unit) {
                    detectDragGestures(
                        onDragStart = { dragging = true; drag = androidx.compose.ui.geometry.Offset.Zero
                            haptics.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.LongPress) },
                        onDrag = { change, amount -> change.consume(); drag += amount },
                        onDragEnd = {
                            val cx = restX + drag.x + size / 2
                            val ny = (restY + drag.y).coerceIn(minY, maxY)
                            side = if (cx < w / 2) "left" else "right"
                            height = if (maxY > minY) (ny - minY) / (maxY - minY) else 1f
                            setSide(side); setHeight(height)
                            dragging = false; drag = androidx.compose.ui.geometry.Offset.Zero
                        },
                        onDragCancel = { dragging = false; drag = androidx.compose.ui.geometry.Offset.Zero },
                    )
                }
                .semantics {
                    customActions = listOf(
                        CustomAccessibilityAction("Move to the $toOther side") { side = toOther; setSide(toOther); true },
                        CustomAccessibilityAction("Move back to the corner") { side = "right"; height = 1f; setSide(null); setHeight(null); true },
                    )
                },
            floating = true,
        )
    }
}
