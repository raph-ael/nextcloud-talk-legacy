package org.wolkenfunk.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.layout
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import org.wolkenfunk.app.SessionManager
import uniffi.talk_ffi.RecordingNotice

/** The hint after „Nur für mich behalten“. */
const val RECORDING_KEPT = "Die Aufnahme bleibt in deinen Nextcloud-Dateien, im Talk-Ordner unter „Recording“."

/**
 * Recordings of the user that nobody else sees yet (docs/calls.md „Nach dem Anruf“): one card
 * per recording at the top of its chat, first only the newest. [onOpen] shows the page of the
 * call, [onKept] the hint where the recording stays.
 */
@Composable
fun RecordingCards(sessions: SessionManager, token: String, onKept: () -> Unit, onOpen: (CallPageTarget) -> Unit) {
    val all by sessions.recordings.collectAsStateWithLifecycle()
    val busy by sessions.recordingsBusy.collectAsStateWithLifecycle()
    val items = all.filter { it.token == token }
    if (items.isEmpty()) return
    var showAll by remember(token) { mutableStateOf(false) }
    val more = items.size - 1
    Column(
        Modifier
            .fillMaxWidth()
            // The chat keeps more than half of what the keyboard leaves, so a message stays in sight.
            .layout { measurable, constraints ->
                val max = if (constraints.hasBoundedHeight) (constraints.maxHeight * 0.45f).toInt() else constraints.maxHeight
                val placeable = measurable.measure(constraints.copy(minHeight = 0, maxHeight = max))
                layout(placeable.width, placeable.height) { placeable.place(0, 0) }
            }
            .verticalScroll(rememberScrollState())
            .padding(start = 12.dp, end = 12.dp, top = 8.dp, bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        for (n in if (showAll) items else items.take(1)) {
            key(n.id) { Card(n, busy = n.id in busy, sessions, onKept, onOpen) }
        }
        if (more > 0) {
            LinkButton(
                when {
                    showAll -> "Weniger anzeigen"
                    more == 1 -> "1 weitere Aufnahme"
                    else -> "$more weitere Aufnahmen"
                },
            ) { showAll = !showAll }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Card(n: RecordingNotice, busy: Boolean, sessions: SessionManager, onKept: () -> Unit, onOpen: (CallPageTarget) -> Unit) {
    val colors = LocalTalkColors.current
    val textColor = colors.bubbleOtherText
    val body = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
    Column(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            // Lighter than a bubble (darker in the dark design), so the card does not read as a message.
            .background(colors.chip)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (!n.canShare) {
            // Nothing to post: what went wrong, and a way to put the notice away.
            Column {
                Text(n.failure.ifEmpty { "Aufnahme" }, color = textColor, style = body, fontWeight = FontWeight.SemiBold)
                if (n.recorded.isNotEmpty()) Text("Anruf vom ${n.recorded}", color = colors.muted, style = body)
            }
            FlowRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                OutlinedButton(onClick = { sessions.dismissRecording(n.id) }, enabled = !busy) { Text("OK") }
            }
            return@Column
        }
        val what = when {
            n.recording != null -> "Aufnahme"
            n.hasTranscript -> "Transkript"
            else -> "Zusammenfassung"
        }
        Column {
            Text(if (n.recorded.isEmpty()) what else "$what vom ${n.recorded}", color = textColor, style = body, fontWeight = FontWeight.SemiBold)
            Text(
                buildString {
                    append(if (n.textsPosted) "Die Aufnahme siehst nur du. Der Text steht schon im Chat." else "Nur du siehst sie.")
                    if (n.failure.isNotEmpty()) append(" ${n.failure}.")
                },
                color = colors.muted,
                style = body,
            )
        }
        n.recording?.let { CallRecording(sessions, it, textColor) }
        // The way to the texts on the left, the two answers on the right; on a phone the second one wraps.
        FlowRow(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
            itemVerticalAlignment = Alignment.CenterVertically,
        ) {
            if (n.hasTranscript || n.hasSummary) {
                Row(Modifier.weight(1f)) {
                    LinkButton(if (n.hasTranscript) "Transkript" else "Zusammenfassung") {
                        onOpen(CallPageTarget("Anruf", n.recorded, n.recording) { sessions.recordingTexts(n.id) })
                    }
                }
            }
            OutlinedButton(onClick = { sessions.dismissRecording(n.id, onKept) }, enabled = !busy) { Text("Nur für mich behalten") }
            Button(onClick = { sessions.shareRecording(n.id) }, enabled = !busy) { Text("Für alle in den Chat stellen") }
        }
    }
}
