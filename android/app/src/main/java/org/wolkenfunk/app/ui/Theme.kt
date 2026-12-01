package org.wolkenfunk.app.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/** Design tokens shared with desktop (styles.css) and iOS. */
@Immutable
data class TalkColors(
    val accent: Color,
    val bubbleOwn: Color,
    val bubbleOwnText: Color,
    val bubbleOther: Color,
    val bubbleOtherText: Color,
    val muted: Color,
    val chip: Color,
    val danger: Color,
    /** Floating surfaces (jump button), like --floating on desktop. */
    val floating: Color,
    /** Reaction pill under a bubble, and the one holding the own reaction (docs/chat.md). */
    val reaction: Color,
    val reactionMine: Color,
    /** Behind search words in a bubble, and over the whole bubble a jump lights up (docs/search.md „Farbe“). */
    val searchMark: Color,
    /** Behind a mention of the user in somebody else's bubble (docs/mentions.md „Farben“); follows the accent. */
    val mentionSelf: Color,
)

private fun mentionSelfColor(accent: Color, dark: Boolean) = accent.copy(alpha = if (dark) 0.32f else 0.22f)

private val LightTalk = TalkColors(
    accent = accentById(DEFAULT_ACCENT).light.accent,
    bubbleOwn = accentById(DEFAULT_ACCENT).light.bubble,
    bubbleOwnText = Color.White,
    bubbleOther = Color(0xFFE9E9EB),
    bubbleOtherText = Color(0xFF1B1B1D),
    muted = Color(0xFF6B6B70),
    chip = Color(0xFFF1F1F3),
    danger = Color(0xFFD6342C),
    floating = Color(0xFFFFFFFF),
    reaction = Color(0xFFE9E9E9),
    reactionMine = Color(0xFFB9B9B9),
    searchMark = Color(0xFFFFD60A).copy(alpha = 0.45f),
    mentionSelf = mentionSelfColor(accentById(DEFAULT_ACCENT).light.accent, dark = false),
)

private val DarkTalk = TalkColors(
    accent = accentById(DEFAULT_ACCENT).dark.accent,
    bubbleOwn = accentById(DEFAULT_ACCENT).dark.bubble,
    bubbleOwnText = Color.White,
    bubbleOther = Color(0xFF2C2C2E),
    bubbleOtherText = Color(0xFFE9E9EB),
    muted = Color(0xFF9A9AA0),
    chip = Color(0xFF232325),
    danger = Color(0xFFFF6B63),
    floating = Color(0xFF2E2E2E),
    reaction = Color(0xFF1B1B1B),
    reactionMine = Color(0xFF5E5E5E),
    searchMark = Color(0xFFFFD60A).copy(alpha = 0.35f),
    mentionSelf = mentionSelfColor(accentById(DEFAULT_ACCENT).dark.accent, dark = true),
)

/** Conversation-list typography (Signal: BodyLarge/BodyMedium with tighter line spacing). */
object ListType {
    val title = TextStyle(fontSize = 16.sp, lineHeight = 24.sp, letterSpacing = 0.5.sp, fontWeight = FontWeight.Normal)
    val body = TextStyle(fontSize = 14.sp, lineHeight = 20.sp, letterSpacing = 0.25.sp)
    val section = TextStyle(fontSize = 16.sp, lineHeight = 22.sp, fontWeight = FontWeight.Medium)
}

val LocalTalkColors = staticCompositionLocalOf { LightTalk }

/** The design in effect (the chosen one, not necessarily the system's); see [TalkTheme]. */
val LocalDarkTheme = staticCompositionLocalOf { false }

/** Whether the app is drawn dark: follows the design chosen in „Darstellung“. */
@Composable
fun isDarkTheme(): Boolean = LocalDarkTheme.current

/**
 * [dark] is the design in effect, [accent] a palette id (docs/settings.md): it colours
 * `primary` (buttons, switches, radio buttons), [TalkColors.accent] and the own bubble.
 */
@Composable
fun TalkTheme(dark: Boolean = isSystemInDarkTheme(), accent: String = DEFAULT_ACCENT, content: @Composable () -> Unit) {
    val palette = accentById(accent).let { if (dark) it.dark else it.light }
    val talk = (if (dark) DarkTalk else LightTalk).copy(
        accent = palette.accent,
        bubbleOwn = palette.bubble,
        mentionSelf = mentionSelfColor(palette.accent, dark),
    )
    val scheme = if (dark) {
        darkColorScheme(
            primary = talk.accent,
            onPrimary = Color.White,
            background = Color(0xFF121212),
            surface = Color(0xFF121212),
            surfaceContainer = Color(0xFF1B1B1C),
            surfaceVariant = Color(0xFF2C2C2E),
        )
    } else {
        lightColorScheme(
            primary = talk.accent,
            onPrimary = Color.White,
            background = Color.White,
            surface = Color.White,
            surfaceContainer = Color(0xFFF6F6F7),
            surfaceVariant = Color(0xFFE9E9EB),
        )
    }
    androidx.compose.runtime.CompositionLocalProvider(LocalTalkColors provides talk, LocalDarkTheme provides dark) {
        MaterialTheme(colorScheme = scheme, typography = Typography(), content = content)
    }
}

/**
 * Colour of the header of a list page (docs/folders.md „Hintergrund der Leiste und der Kopf
 * beim Scrollen“): the background colour while the list stands at its start, `chip` once it
 * can scroll back, blended in 200 ms. Only the change counts, not every pixel. With [counter]
 * the other one of the two, for what is filled inside the header (the chosen folder, a search field).
 */
@Composable
fun barColor(scrolled: Boolean, counter: Boolean = false): Color {
    val grey by animateFloatAsState(
        if (scrolled) 1f else 0f,
        if (rememberReduceMotion()) snap<Float>() else tween<Float>(200),
        label = "bar",
    )
    val top = MaterialTheme.colorScheme.surface
    val chip = LocalTalkColors.current.chip
    return if (counter) lerp(chip, top, grey) else lerp(top, chip, grey)
}

/** Whether the list has left its start: what [barColor] and [ListTopBar] ask for. */
@Composable
fun LazyListState.scrolled(): Boolean = remember(this) { derivedStateOf { canScrollBackward } }.value

@Composable
fun ScrollState.scrolled(): Boolean = remember(this) { derivedStateOf { canScrollBackward } }.value

/**
 * Top bar of a list page in [barColor], status bar included. The library's bar follows a new
 * colour with a spring of its own; so it stays clear and the colour lies behind it.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ListTopBar(
    scrolled: Boolean,
    title: @Composable () -> Unit,
    navigationIcon: @Composable () -> Unit = {},
    actions: @Composable RowScope.() -> Unit = {},
) {
    TopAppBar(
        title = title,
        modifier = Modifier.background(barColor(scrolled)),
        navigationIcon = navigationIcon,
        actions = actions,
        colors = TopAppBarDefaults.topAppBarColors(containerColor = Color.Transparent),
    )
}
