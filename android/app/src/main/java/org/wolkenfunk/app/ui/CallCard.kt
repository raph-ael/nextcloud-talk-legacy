package org.wolkenfunk.app.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import org.wolkenfunk.app.SessionManager
import uniffi.talk_ffi.CallTexts
import uniffi.talk_ffi.FileAttachment
import uniffi.talk_ffi.MessageView

/** What the page of a call shows; [load] fetches its summary and transcript (an error text on failure). */
class CallPageTarget(
    val title: String,
    val recorded: String,
    val recording: FileAttachment?,
    /** Asks for the recording when the entry came without one (docs/media.md). */
    val loadRecording: (suspend () -> FileAttachment?)? = null,
    val load: suspend () -> Result<CallTexts>,
)

/** A text that works as a button: „Transkript“, „Kopieren“, „Video ansehen“. */
@Composable
fun LinkButton(text: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Text(
        text,
        color = LocalTalkColors.current.accent,
        fontSize = 13.sp,
        lineHeight = 18.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = modifier
            .clip(RoundedCornerShape(4.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(vertical = 6.dp),
    )
}

/** The recording of a call: the player, or for a video the way to Nextcloud. */
@Composable
fun CallRecording(sessions: SessionManager, file: FileAttachment, textColor: Color, onLongPress: () -> Unit = {}) {
    if (file.mimetype.startsWith("video/")) {
        val context = LocalContext.current
        LinkButton("Video ansehen") {
            runCatching {
                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(file.link)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            }
        }
    } else {
        FilePlayer(sessions.voice, file, textColor, onLongPress = onLongPress)
    }
}

private val SummaryHeight = 120.dp

/**
 * A recorded call in the chat (docs/calls.md „Anruf im Chat“): in the middle, without sender.
 * A tap on the summary or on „Transkript“ opens the page of the call; a long press offers
 * „Löschen“ when the user posted something of it ([onDelete] not null).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun CallCardRow(
    sessions: SessionManager,
    token: String,
    msg: MessageView,
    /** 0..1 while a jump lights the card up. */
    lit: () -> Float,
    onOpen: (CallPageTarget) -> Unit,
    onDelete: (() -> Unit)?,
) {
    val call = msg.call ?: return
    val colors = LocalTalkColors.current
    val haptics = LocalHapticFeedback.current
    val textColor = colors.bubbleOtherText
    var menu by remember { mutableStateOf(false) }
    val openMenu = {
        if (onDelete != null) {
            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
            menu = true
        }
    }
    // Posted as a file: its first lines belong on the card as well.
    val fetch = call.hasSummary && call.summary.isEmpty()
    val loaded by produceState("", token, msg.id, fetch) {
        if (fetch) value = sessions.callTexts(token, msg.id).getOrNull()?.summary.orEmpty()
    }
    val summary = call.summary.ifEmpty { loaded }
    val open = {
        onOpen(CallPageTarget(call.title, call.recorded, call.recording) { sessions.callTexts(token, msg.id) })
    }
    Box(Modifier.fillMaxWidth().padding(vertical = 8.dp), contentAlignment = Alignment.Center) {
        Box {
            Column(
                Modifier
                    .widthIn(max = 380.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(colors.bubbleOther)
                    .drawBehind {
                        val l = lit()
                        if (l > 0f) drawRect(colors.searchMark.copy(alpha = colors.searchMark.alpha * l))
                    }
                    .pointerInput(onDelete != null) { detectTapGestures(onLongPress = { openMenu() }) }
                    .semantics {
                        if (onDelete != null) customActions = listOf(CustomAccessibilityAction("Löschen") { onDelete(); true })
                    }
                    .padding(horizontal = 14.dp, vertical = 12.dp),
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(TalkIcons.Call, null, tint = textColor, modifier = Modifier.size(16.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(call.title, color = textColor, style = TextStyle(fontSize = 15.sp, lineHeight = 21.sp), fontWeight = FontWeight.SemiBold)
                }
                if (call.recorded.isNotEmpty()) {
                    Text(call.recorded, color = colors.muted, fontSize = 12.sp, lineHeight = 16.sp, modifier = Modifier.padding(start = 24.dp))
                }
                if (summary.isNotEmpty()) {
                    val shown = remember(summary, textColor) { renderMessage(summary, true, textColor) }
                    var cut by remember(summary) { mutableStateOf(false) }
                    Box(
                        Modifier
                            .padding(top = 6.dp)
                            .fillMaxWidth()
                            .heightIn(max = SummaryHeight)
                            .clip(RoundedCornerShape(4.dp))
                            .combinedClickable(onClickLabel = "Anruf öffnen", onClick = open, onLongClick = openMenu)
                            .clipToBounds()
                            // Faded out towards the lower edge when there is more.
                            .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                            .drawWithContent {
                                drawContent()
                                if (cut) {
                                    drawRect(
                                        Brush.verticalGradient(0f to Color.Black, 0.73f to Color.Black, 1f to Color.Transparent),
                                        blendMode = BlendMode.DstIn,
                                    )
                                }
                            },
                    ) {
                        Text(
                            shown,
                            color = textColor,
                            style = TextStyle(fontSize = 13.sp, lineHeight = 18.sp),
                            overflow = TextOverflow.Clip,
                            onTextLayout = { cut = it.didOverflowHeight },
                        )
                    }
                }
                call.recording?.let {
                    Box(Modifier.padding(top = 6.dp)) { CallRecording(sessions, it, textColor, openMenu) }
                }
                if (call.hasTranscript || call.hasSummary) {
                    LinkButton(if (call.hasTranscript) "Transkript" else "Ganze Zusammenfassung", Modifier.padding(top = 2.dp), open)
                }
            }
            if (menu && onDelete != null) {
                MessageMenu(
                    own = false,
                    mine = null,
                    actions = listOf(MenuAction("Löschen", danger = true) { onDelete() }),
                    onReact = {},
                    onMoreReactions = {},
                    onDismiss = { menu = false },
                )
            }
        }
    }
}

/**
 * The page of a call: player, summary and the whole transcript, each with „Kopieren“. Lies
 * over the chat. [below] comes under the player (the media overview's „Die Aufnahme hast nur du.“).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CallPage(
    sessions: SessionManager,
    target: CallPageTarget,
    below: @Composable ColumnScope.() -> Unit = {},
    onClose: () -> Unit,
) {
    val colors = LocalTalkColors.current
    val onSurface = MaterialTheme.colorScheme.onSurface
    val keyboard = LocalSoftwareKeyboardController.current
    var texts by remember(target) { mutableStateOf<Result<CallTexts>?>(null) }
    var found by remember(target) { mutableStateOf<FileAttachment?>(null) }
    LaunchedEffect(target) {
        keyboard?.hide()
        target.loadRecording?.let { load -> launch { found = load() } }
        texts = target.load()
    }
    BackHandler(onBack = onClose)
    Column(
        Modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.surface)
            // Nothing below reacts while this page is up.
            .pointerInput(Unit) { detectTapGestures {} },
    ) {
        TopAppBar(
            navigationIcon = { IconButton(onClick = onClose) { Icon(TalkIcons.Close, "Schließen") } },
            title = {
                Column {
                    Text(
                        target.title,
                        fontSize = 18.sp,
                        lineHeight = 22.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.semantics { heading() },
                    )
                    if (target.recorded.isNotEmpty()) Text(target.recorded, fontSize = 13.sp, lineHeight = 16.sp, color = colors.muted, maxLines = 1)
                }
            },
        )
        Column(
            Modifier
                .weight(1f)
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .navigationBarsPadding()
                .padding(start = 20.dp, end = 20.dp, top = 4.dp, bottom = 20.dp),
        ) {
            (target.recording ?: found)?.let { CallRecording(sessions, it, onSurface) }
            below()
            val result = texts
            val loaded = result?.getOrNull()
            when {
                result == null -> Box(Modifier.fillMaxWidth().padding(24.dp), Alignment.Center) { CircularProgressIndicator(Modifier.size(24.dp)) }
                loaded == null -> Text(
                    result.exceptionOrNull()?.message.orEmpty(),
                    color = colors.muted,
                    fontSize = 14.sp,
                    modifier = Modifier.padding(top = 14.dp),
                )
                else -> {
                    if (loaded.summary.isNotEmpty()) TextSection("Zusammenfassung", loaded.summary, markdown = true)
                    if (loaded.transcript.isNotEmpty()) TextSection("Transkript", loaded.transcript, markdown = false)
                }
            }
        }
    }
}

@Composable
private fun TextSection(title: String, text: String, markdown: Boolean) {
    val clipboard = LocalClipboardManager.current
    val onSurface = MaterialTheme.colorScheme.onSurface
    val accent = LocalTalkColors.current.accent
    var copied by remember(text) { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().padding(top = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(title, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = onSurface, modifier = Modifier.weight(1f).semantics { heading() })
        LinkButton(if (copied) "Kopiert" else "Kopieren") {
            clipboard.setText(AnnotatedString(text))
            copied = true
        }
    }
    val shown = remember(text, markdown, accent) { if (markdown) renderMessage(text, true, accent) else AnnotatedString(text) }
    SelectionContainer {
        Text(shown, color = onSurface, style = TextStyle(fontSize = 14.sp, lineHeight = 21.sp))
    }
}
