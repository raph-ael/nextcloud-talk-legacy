package org.wolkenfunk.app.ui

import android.widget.Toast
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.DayOfWeek
import java.time.Instant
import java.time.ZonedDateTime
import java.time.temporal.TemporalAdjusters
import kotlinx.coroutines.launch
import org.wolkenfunk.app.SessionManager
import org.wolkenfunk.app.UiState
import uniffi.talk_ffi.OwnStatusView
import uniffi.talk_ffi.StatusPreset

// „Status“ (docs/status.md): the own message and „Als offline anzeigen“, a page of the settings.

/** The server takes no more. */
private const val STATUS_MAX = 80

private val ENDS = listOf(
    "never" to "Nie",
    "m15" to "Nach 15 Minuten",
    "m30" to "Nach 30 Minuten",
    "h1" to "Nach 1 Stunde",
    "h4" to "Nach 4 Stunden",
    "day" to "Heute um Mitternacht",
    "week" to "Am Ende der Woche",
)

/** Unix seconds; `day` and `week` end at midnight here, the week with Sunday. */
private fun endOf(key: String, now: ZonedDateTime = ZonedDateTime.now()): Long? {
    val minutes = mapOf("m15" to 15L, "m30" to 30L, "h1" to 60L, "h4" to 240L)[key]
    if (minutes != null) return now.plusMinutes(minutes).toEpochSecond()
    val day = when (key) {
        "day" -> now.toLocalDate().plusDays(1)
        "week" -> now.toLocalDate().with(TemporalAdjusters.next(DayOfWeek.MONDAY))
        else -> return null
    }
    return day.atStartOfDay(now.zone).toEpochSecond()
}

/** „Um 14:30“, „Um Mitternacht“, „Am 12.12. um 14:30“. */
private fun endLabel(at: Long, now: ZonedDateTime = ZonedDateTime.now()): String {
    val d = Instant.ofEpochSecond(at).atZone(now.zone)
    val time = "${d.hour}:%02d".format(d.minute)
    val midnight = now.toLocalDate().plusDays(1).atStartOfDay(now.zone)
    return when {
        d < midnight -> "Um $time"
        d.isEqual(midnight) -> "Um Mitternacht"
        else -> "Am ${d.dayOfMonth}.${d.monthValue}. um $time"
    }
}

/** The value of the row „Status“ on the start page. */
fun statusLabel(s: OwnStatusView): String = s.text.ifEmpty { if (s.kind == "invisible") "Offline angezeigt" else "" }

@Composable
internal fun StatusPage(sessions: SessionManager, state: UiState, onBack: () -> Unit) {
    val status = state.ownStatus
    SettingsScaffold("Status", onBack) {
        if (!status.supported) {
            StatusNote("Dieser Server kennt keinen Status.", Modifier.padding(top = 8.dp))
            return@SettingsScaffold
        }
        // A message of the server („In einem Anruf“) is not the user's to edit: the fields stay empty.
        val own = status.byServer == null
        val icon = if (own) status.icon else ""
        val message = if (own) status.message else ""
        // What is typed belongs to this account and this saved message.
        key(state.accountId, icon, message) { MessageEditor(sessions, status, icon, message) }
        SectionDivider()
        Visibility(sessions, status)
    }
}

@Composable
private fun MessageEditor(sessions: SessionManager, status: OwnStatusView, savedIcon: String, savedMessage: String) {
    val colors = LocalTalkColors.current
    val context = LocalContext.current
    val focus = LocalFocusManager.current
    val scope = rememberCoroutineScope()
    var icon by rememberSaveable { mutableStateOf(savedIcon) }
    var text by rememberSaveable { mutableStateOf(savedMessage) }
    /** A key of [ENDS]; `null`: „Löschen“ untouched. */
    var end by rememberSaveable { mutableStateOf<String?>(null) }
    var presets by remember { mutableStateOf<List<StatusPreset>>(emptyList()) }
    var picking by remember { mutableStateOf(false) }
    var choosingEnd by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { presets = sessions.statusPresets() }

    val empty = icon.isEmpty() && text.isBlank()
    val changed = icon != savedIcon || text.trim() != savedMessage || (end != null && !empty)
    val keeps = status.clearAt.takeIf { status.byServer == null }

    fun save() {
        if (!changed || busy) return
        busy = true
        focus.clearFocus()
        scope.launch {
            try {
                val wasEmpty = empty
                // Untouched „Löschen“: an edited message keeps its end.
                val at = end?.let { endOf(it) } ?: keeps.takeIf { end == null }
                if (sessions.statusAction { it.setStatus(icon, text.trim(), at) }) {
                    end = null
                    Toast.makeText(context, if (wasEmpty) "Status gelöscht" else "Status gespeichert", Toast.LENGTH_SHORT).show()
                }
            } finally {
                busy = false
            }
        }
    }

    TextField(
        value = text,
        onValueChange = { typed ->
            // Never half an emoji.
            val cut = typed.replace("\n", " ").take(STATUS_MAX)
            text = if (cut.lastOrNull()?.isHighSurrogate() == true) cut.dropLast(1) else cut
        },
        placeholder = { Text("Was machst du gerade?", maxLines = 1, overflow = TextOverflow.Ellipsis) },
        singleLine = true,
        leadingIcon = {
            IconButton(onClick = { picking = true }, modifier = Modifier.semantics { contentDescription = if (icon.isEmpty()) "Emoji wählen" else "Emoji $icon ändern" }) {
                if (icon.isEmpty()) Icon(TalkIcons.Mood, null, tint = colors.muted) else Text(icon, fontSize = 22.sp)
            }
        },
        trailingIcon = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (text.length > STATUS_MAX / 2) {
                    Text(
                        (STATUS_MAX - text.length).toString(),
                        style = ListType.body,
                        color = colors.muted,
                        modifier = Modifier.semantics { contentDescription = "Noch ${STATUS_MAX - text.length} Zeichen" },
                    )
                }
                if (!empty) {
                    IconButton(onClick = {
                        icon = ""
                        text = ""
                        end = null
                    }) { Icon(Icons.Filled.Close, "Eingabe löschen") }
                } else {
                    Spacer(Modifier.width(12.dp))
                }
            }
        },
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { if (changed) save() else focus.clearFocus() }),
        shape = RoundedCornerShape(24.dp),
        colors = TextFieldDefaults.colors(
            focusedContainerColor = colors.chip,
            unfocusedContainerColor = colors.chip,
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
        ),
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
    )
    // Tapping fills emoji, text and end, and saves nothing.
    for (p in presets) {
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .clickable(role = Role.Button) {
                    icon = p.icon
                    text = p.message.take(STATUS_MAX)
                    end = p.end
                }
                .clearAndSetSemantics {
                    contentDescription = p.message
                    role = Role.Button
                }
                .padding(horizontal = 24.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Box(Modifier.size(24.dp), contentAlignment = Alignment.Center) { Text(p.icon, fontSize = 20.sp) }
            Spacer(Modifier.width(24.dp))
            Text(p.message, style = ListType.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
    if (status.end == "free" && !empty) {
        val value = end?.let { e -> ENDS.first { it.first == e }.second } ?: keeps?.let { endLabel(it) } ?: "Nie"
        Row(
            Modifier
                .fillMaxWidth()
                .heightIn(min = 56.dp)
                .clickable { choosingEnd = true }
                .clearAndSetSemantics {
                    contentDescription = "Löschen, $value"
                    role = Role.Button
                }
                .padding(horizontal = 24.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text("Löschen", style = ListType.title, modifier = Modifier.weight(1f))
            Text(value, style = ListType.title, color = colors.accent, textAlign = TextAlign.End)
        }
    }
    if (!empty && status.end == "dnd") StatusNote("Die Meldung wird gelöscht, wenn „Nicht stören“ endet.")
    if (changed && status.kind == "dnd" && status.byServer == "hours") {
        StatusNote("Speichern beendet „Nicht stören“ bis zum nächsten Feierabend.", live = true)
    }
    if (changed && status.byServer == "absence") {
        StatusNote("Speichern beendet „Nicht stören“ und die Abwesenheit, die andere als deinen Status sehen.", live = true)
    }
    Box(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp), contentAlignment = Alignment.CenterEnd) {
        Button(onClick = { save() }, enabled = changed && !busy) { Text("Speichern") }
    }

    if (picking) {
        ReactionPickerSheet(
            onPick = {
                icon = it
                picking = false
            },
            onDismiss = { picking = false },
        )
    }
    if (choosingEnd) {
        AlertDialog(
            onDismissRequest = { choosingEnd = false },
            title = { Text("Löschen") },
            text = {
                Column {
                    for ((id, label) in ENDS) {
                        // Untouched and without an end of its own it stands on „Nie“.
                        val selected = end == id || (end == null && keeps == null && id == "never")
                        Row(
                            Modifier
                                .fillMaxWidth()
                                .heightIn(min = 48.dp)
                                .selectable(selected = selected, role = Role.RadioButton) {
                                    end = id
                                    choosingEnd = false
                                },
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            RadioButton(selected = selected, onClick = null)
                            Spacer(Modifier.width(16.dp))
                            Text(label, style = ListType.title)
                        }
                    }
                }
            },
            confirmButton = {},
            dismissButton = { TextButton(onClick = { choosingEnd = false }) { Text("Abbrechen") } },
        )
    }
}

/** „Als offline anzeigen“, and a way out of a status that is stuck. */
@Composable
private fun Visibility(sessions: SessionManager, status: OwnStatusView) {
    val colors = LocalTalkColors.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    val on = status.kind == "invisible"
    fun set(invisible: Boolean) {
        if (busy) return
        busy = true
        scope.launch {
            try {
                sessions.statusAction { it.setInvisible(invisible) }
            } finally {
                busy = false
            }
        }
    }
    if (status.stuck) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 24.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f)) {
                Text("Du stehst fest auf „${if (status.kind == "busy") "Beschäftigt" else "Abwesend"}“", style = ListType.title)
                Text("In Nextcloud eingestellt oder nach einem Anruf stehen geblieben", style = ListType.body, color = colors.muted)
            }
            Spacer(Modifier.width(16.dp))
            Button(onClick = { set(false) }, enabled = !busy) { Text("Zurücksetzen") }
        }
    }
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .toggleable(value = on, enabled = !busy, role = Role.Switch) { set(!on) }
            .padding(horizontal = 24.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text("Als offline anzeigen", style = ListType.title)
            Text(
                if (status.kind == "dnd") "Beendet „Nicht stören“. Andere sehen nicht, dass du online bist"
                else "Andere sehen nicht, dass du online bist. Benachrichtigungen kommen weiter",
                style = ListType.body,
                color = colors.muted,
            )
        }
        Spacer(Modifier.width(16.dp))
        Switch(checked = on, onCheckedChange = null, enabled = !busy)
    }
    StatusNote("Sonst sehen andere einen grünen Punkt, solange du am Rechner bist oder die App am Handy offen ist. Deine Statusmeldung sehen sie immer.")
}

@Composable
private fun StatusNote(text: String, modifier: Modifier = Modifier, live: Boolean = false) {
    Text(
        text,
        style = ListType.body,
        color = LocalTalkColors.current.muted,
        modifier = modifier
            .fillMaxWidth()
            .then(if (live) Modifier.semantics { liveRegion = LiveRegionMode.Polite } else Modifier)
            .padding(horizontal = 24.dp, vertical = 8.dp),
    )
}
