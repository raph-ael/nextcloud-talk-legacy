package org.wolkenfunk.app.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.Instant
import java.time.ZonedDateTime
import kotlinx.coroutines.launch
import org.wolkenfunk.app.SessionManager
import org.wolkenfunk.app.UiState
import uniffi.talk_ffi.DndScheduleView
import uniffi.talk_ffi.DndView
import uniffi.talk_ffi.TalkSession

// „Nicht stören“ (docs/do-not-disturb.md): the page in the settings.

/** „8:00“, „18:05“. */
private fun time(at: ZonedDateTime) = "${at.hour}:%02d".format(at.minute)

/** „Aus“, „Bis 18:00“, „Bis morgen, 8:00“, „Bis 12.12., 8:00“, „Bis zur Arbeitszeit“, „An“. */
fun dndLabel(dnd: DndView, now: ZonedDateTime = ZonedDateTime.now()): String {
    if (!dnd.on) return "Aus"
    val until = dnd.until ?: return if (dnd.bySchedule) "Bis zur Arbeitszeit" else "An"
    val at = Instant.ofEpochSecond(until).atZone(now.zone)
    val day = at.toLocalDate()
    val today = now.toLocalDate()
    return when {
        day <= today -> "Bis ${time(at)}"
        day == today.plusDays(1) -> "Bis morgen, ${time(at)}"
        else -> "Bis ${day.dayOfMonth}.${day.monthValue}., ${time(at)}"
    }
}

/** The next 8:00: after midnight that is today. */
private fun morning(now: ZonedDateTime = ZonedDateTime.now()): Pair<String, ZonedDateTime> {
    val today = now.hour < 8
    val day = if (today) now.toLocalDate() else now.toLocalDate().plusDays(1)
    return (if (today) "Bis 8:00" else "Bis morgen, 8:00") to day.atTime(8, 0).atZone(now.zone)
}

@Composable
internal fun DndPage(sessions: SessionManager, state: UiState, onBack: () -> Unit) {
    val dnd = state.dnd
    val colors = LocalTalkColors.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }

    // One change at a time. It belongs to the account shown at the tap and ends there.
    fun change(action: suspend (TalkSession) -> String?) {
        if (busy) return
        busy = true
        scope.launch {
            try {
                sessions.dndAction(action)
            } finally {
                busy = false
            }
        }
    }
    fun until(at: ZonedDateTime?) = change { it.setDnd(at?.toEpochSecond()) }

    SettingsScaffold("Nicht stören", onBack) {
        if (!dnd.supported) {
            Note("Dieser Server kennt keinen Status „Nicht stören“.", Modifier.padding(top = 8.dp))
            return@SettingsScaffold
        }
        Row(
            Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 24.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite }) {
                Text(if (dnd.on) "Nicht stören ist an" else "Nicht stören ist aus", style = ListType.title)
                if (dnd.on && (dnd.until != null || dnd.bySchedule)) {
                    Text(dndLabel(dnd), style = ListType.body, color = colors.muted)
                }
            }
            if (dnd.on) {
                Spacer(Modifier.width(16.dp))
                Button(onClick = { change { it.clearDnd() } }, enabled = !busy) { Text("Ausschalten") }
            }
        }
        SectionTitle(if (dnd.on) "Dauer ändern" else "Einschalten", Modifier.semantics { heading() })
        TextRow("1 Stunde", !busy) { until(ZonedDateTime.now().plusHours(1)) }
        TextRow("4 Stunden", !busy) { until(ZonedDateTime.now().plusHours(4)) }
        TextRow(morning().first, !busy) { until(morning().second) }
        TextRow("Bis ich es ausschalte", !busy) { until(null) }
        Note(
            "Keine Benachrichtigungen und keine Anrufe, auf allen Geräten. Andere sehen den Status „Nicht stören“." +
                (if (dnd.importantSupported) " Ausnahmen: Chat in der Liste lange gedrückt halten, „Benachrichtigungen“." else "") +
                // docs/status.md: the server knows one status at a time.
                if (state.ownStatus.kind == "invisible") " „Als offline anzeigen“ endet damit." else "",
        )
        SectionDivider()
        // What it shows and what is still on its way belongs to this account alone.
        key(state.accountId) { Schedule(sessions, state.accountId) }
    }
}

/** A row with nothing but its text; a tap applies at once. */
@Composable
private fun TextRow(label: String, enabled: Boolean, onClick: () -> Unit) {
    Box(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 24.dp, vertical = 8.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Text(label, style = ListType.title)
    }
}

@Composable
private fun Note(text: String, modifier: Modifier = Modifier, color: Color = LocalTalkColors.current.muted) {
    Text(text, style = ListType.body, color = color, modifier = modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp))
}

// --- „Nur in der Arbeitszeit benachrichtigen“ --------------------------------------------

private val DAYS = listOf(
    Triple("MO", "Mo", "Montag"),
    Triple("TU", "Di", "Dienstag"),
    Triple("WE", "Mi", "Mittwoch"),
    Triple("TH", "Do", "Donnerstag"),
    Triple("FR", "Fr", "Freitag"),
    Triple("SA", "Sa", "Samstag"),
    Triple("SU", "So", "Sonntag"),
)

/** „08:30“ from minutes since midnight. */
private fun clock(minutes: Int) = "%02d:%02d".format(minutes / 60, minutes % 60)

/**
 * The working hours Nextcloud keeps, for one account. Loading and saving go to that account
 * by its id, never to „the one shown“: after a switch nothing lands in the other one.
 */
private class ScheduleState(private val sessions: SessionManager, private val account: String) {
    var plan by mutableStateOf<DndScheduleView?>(null)
        private set
    var failed by mutableStateOf(false)
        private set
    /** As shown, in minutes; they are saved only while „Von“ lies before „Bis“. */
    var from by mutableIntStateOf(0)
        private set
    var to by mutableIntStateOf(0)
        private set
    /** What the server has; a failed change goes back to it. */
    private var saved: DndScheduleView? = null

    private fun show(p: DndScheduleView) {
        plan = p
        from = p.from.toInt()
        to = p.to.toInt()
    }

    suspend fun load() {
        failed = false
        val p = sessions.dndSchedule(account)
        if (p == null) {
            failed = true
        } else {
            saved = p
            show(p)
        }
    }

    /** Applies at once. The save outlives the page; of several only the newest reaches the server. */
    fun change(p: DndScheduleView) {
        plan = p
        sessions.saveDndSchedule(account, p) { error, newest ->
            if (error == null) saved = p else if (newest) saved?.let(::show)
        }
    }

    fun setTimes(a: Int, b: Int) {
        from = a
        to = b
        val p = plan ?: return
        if (a < b) change(p.copy(from = a.toUShort(), to = b.toUShort()))
    }
}

@Composable
private fun Schedule(sessions: SessionManager, account: String) {
    val colors = LocalTalkColors.current
    val s = remember { ScheduleState(sessions, account) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(s) { s.load() }

    if (s.failed) {
        Box(
            Modifier.fillMaxWidth().heightIn(min = 56.dp).clickable(role = Role.Button) { scope.launch { s.load() } },
            contentAlignment = Alignment.Center,
        ) {
            Text("Arbeitszeit laden", style = ListType.title, color = colors.accent)
        }
        return
    }
    val plan = s.plan
    // The server does not tell whether it is on: only the way to its own page.
    if (plan != null && plan.on == null) {
        ScheduleLink(plan)
        return
    }
    val on = plan?.on == true
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .toggleable(value = on, enabled = plan != null, role = Role.Switch) { plan?.let { s.change(it.copy(on = !on)) } }
            .padding(horizontal = 24.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text("Nur in der Arbeitszeit benachrichtigen", style = ListType.title)
            Text(
                "Außerhalb davon schaltet der Server „Nicht stören“ ein, mit ein paar Minuten Verzug",
                style = ListType.body,
                color = colors.muted,
            )
        }
        Spacer(Modifier.width(16.dp))
        Switch(checked = on, onCheckedChange = null, enabled = plan != null)
    }
    if (plan == null || !on) return
    if (plan.custom) {
        ScheduleLink(plan)
        return
    }

    Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp).semantics { contentDescription = "Arbeitstage" }) {
        for ((id, short, name) in DAYS) {
            val chosen = id in plan.days
            Box(
                Modifier
                    .weight(1f)
                    .heightIn(min = 48.dp)
                    // At least one day stays.
                    .toggleable(value = chosen, enabled = !(chosen && plan.days.size == 1), role = Role.Checkbox) {
                        s.change(plan.copy(days = DAYS.map { it.first }.filter { d -> if (d == id) !chosen else d in plan.days }))
                    }
                    .clearAndSetSemantics { contentDescription = name },
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    Modifier
                        .widthIn(max = 40.dp)
                        .fillMaxWidth()
                        .aspectRatio(1f)
                        .clip(CircleShape)
                        .background(if (chosen) colors.accent else colors.chip),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        short,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold,
                        color = if (chosen) Color.White else MaterialTheme.colorScheme.onSurface,
                    )
                }
            }
        }
    }
    var picking by remember { mutableStateOf<Boolean?>(null) }   // true: „Von“, false: „Bis“
    TimeRow("Von", s.from) { picking = true }
    TimeRow("Bis", s.to) { picking = false }
    if (s.from >= s.to) {
        Note("„Von“ muss vor „Bis“ liegen.", Modifier.semantics { liveRegion = LiveRegionMode.Polite }, colors.danger)
    }
    Note("Diese Zeiten nutzt auch der Nextcloud-Kalender, wenn andere Termine mit dir planen.")

    picking?.let { start ->
        TimeDialog(if (start) "Von" else "Bis", if (start) s.from else s.to, onDismiss = { picking = null }) { minutes ->
            picking = null
            if (start) s.setTimes(minutes, s.to) else s.setTimes(s.from, minutes)
        }
    }
}

/** „Von“ or „Bis“ with its time on the right; a tap opens the clock. */
@Composable
private fun TimeRow(label: String, minutes: Int, onClick: () -> Unit) {
    val value = clock(minutes)
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clickable(onClick = onClick)
            .clearAndSetSemantics {
                contentDescription = "$label, $value"
                role = Role.Button
            }
            .padding(horizontal = 24.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, style = ListType.title, modifier = Modifier.weight(1f))
        Text(value, style = ListType.title, color = LocalTalkColors.current.accent, textAlign = TextAlign.End)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TimeDialog(title: String, minutes: Int, onDismiss: () -> Unit, onPick: (Int) -> Unit) {
    val state = rememberTimePickerState(initialHour = minutes / 60, initialMinute = minutes % 60, is24Hour = true)
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title) },
        // Scrolls where the clock is higher than the screen (landscape).
        text = { Box(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), contentAlignment = Alignment.Center) { TimePicker(state) } },
        confirmButton = { TextButton(onClick = { onPick(state.hour * 60 + state.minute) }) { Text("OK") } },
        dismissButton = { TextButton(onClick = onDismiss) { Text("Abbrechen") } },
    )
}

/** The page of Nextcloud with the working hours: where the app cannot show or tell them. */
@Composable
private fun ScheduleLink(plan: DndScheduleView) {
    val context = LocalContext.current
    val colors = LocalTalkColors.current
    Column(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 56.dp)
            .clickable(role = Role.Button) {
                runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(plan.url))) }
            }
            .padding(horizontal = 24.dp, vertical = 12.dp),
    ) {
        Text("Arbeitszeit in Nextcloud einstellen", style = ListType.title, color = colors.accent)
        if (plan.custom) {
            Text("In Nextcloud eingestellt, mit genaueren Zeiten als hier möglich", style = ListType.body, color = colors.muted)
        }
    }
}
