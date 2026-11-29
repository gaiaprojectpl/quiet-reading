package app.quietreading.designsystem.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import app.quietreading.R
import app.quietreading.app.LocalAppNav
import app.quietreading.data.Keys
import app.quietreading.data.rememberPref
import app.quietreading.designsystem.QsSize
import app.quietreading.designsystem.QsSpace
import app.quietreading.designsystem.QsTheme
import app.quietreading.feature.settings.Avatar
import app.quietreading.feature.settings.AvatarView

/**
 * 🧱 Components › Profile button (Figma 273:1393): opens Profile & Settings.
 * Trailing-most item of the title row on the root tab screens only (Home, Explore, Library, Stats);
 * never on pushed screens, sheets, onboarding, camera or paywall.
 * 40 dp photo (24 dp person icon) in a 48 dp touch target. No photo → initial on soft; no name yet → person icon.
 */
@Composable
fun QsProfileButton(modifier: Modifier = Modifier) {
    val nav = LocalAppNav.current
    val context = LocalContext.current
    val (name, _) = rememberPref(Keys.name, "")
    val photo = remember(name) { Avatar.load(context) }
    val c = QsTheme.colors
    Box(
        modifier.size(QsSize.touchAndroid).clip(CircleShape)
            .pressable(label = "Profile and settings") { nav?.openSettings() }
            .semantics { contentDescription = "Profile and settings" },
        contentAlignment = Alignment.Center,
    ) {
        if (photo == null && name.isBlank()) {
            Box(Modifier.size(QsSpace.s40).background(c.soft, CircleShape), contentAlignment = Alignment.Center) {
                QsIcon(R.drawable.ic_qs_user, tint = c.accentInk, size = QsSize.iconL)
            }
        } else {
            AvatarView(photo, name, QsSpace.s40)
        }
    }
}
