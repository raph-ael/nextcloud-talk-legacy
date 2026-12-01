package org.wolkenfunk.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExtendedFloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import org.wolkenfunk.app.SessionManager
import org.wolkenfunk.app.UiState
import uniffi.talk_ffi.FolderView
import uniffi.talk_ffi.RoomView

/** `id` of „Alle Chats“: chosen after the start and whenever the chosen folder is gone. */
const val FOLDER_ALL = "all"

/** What opens a folder's settings: „Ordner bearbeiten“ for an own one, else „Ordner-Einstellungen“. */
private fun settingsLabel(folder: FolderView) = if (folder.kind == "custom") "Ordner bearbeiten" else "Ordner-Einstellungen"

private fun chatCount(chats: Int) = if (chats == 1) "1 Chat" else "$chats Chats"

// --- the row above the chat list -------------------------------------------------------

/**
 * The folders above the chat list (docs/folders.md „Die Leiste“): pills in one line that
 * scrolls sideways. A tap chooses, a long press opens the folder's menu.
 * [hasUnread]: a chat of the folder has unread messages, also one that is switched off.
 */
@Composable
fun FolderBar(
    folders: List<FolderView>,
    chosen: String,
    /** The list below has left its start: the row is grey with the header, the chosen pill the other way round. */
    scrolled: Boolean,
    hasUnread: (String) -> Boolean,
    onPick: (String) -> Unit,
    onMarkRead: (String) -> Unit,
    onSettings: (FolderView) -> Unit,
) {
    val fill = barColor(scrolled, counter = true)
    Row(
        Modifier
            .fillMaxWidth()
            .background(barColor(scrolled))
            .horizontalScroll(rememberScrollState())
            .selectableGroup()
            .padding(horizontal = 8.dp),
    ) {
        for (folder in folders) {
            key(folder.id) {
                FolderPill(
                    folder,
                    selected = folder.id == chosen,
                    fill = if (folder.id == chosen) fill else Color.Transparent,
                    hasUnread = { hasUnread(folder.id) },
                    onPick = { onPick(folder.id) },
                    onMarkRead = { onMarkRead(folder.id) },
                    onSettings = { onSettings(folder) },
                )
            }
        }
    }
}

/**
 * One folder: the name, behind it what is new in its chats, with the parts of a chat row.
 * The pill is 36dp high, the touch target around it 48dp.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun FolderPill(
    folder: FolderView,
    selected: Boolean,
    fill: Color,
    hasUnread: () -> Boolean,
    onPick: () -> Unit,
    onMarkRead: () -> Unit,
    onSettings: () -> Unit,
) {
    val colors = LocalTalkColors.current
    val haptics = LocalHapticFeedback.current
    var menu by remember { mutableStateOf(false) }
    val touch = remember { MutableInteractionSource() }
    val unread = folder.unread.toInt()
    val label = buildString {
        append(folder.name).append(", Ordner")
        if (unread > 0) append(if (unread == 1) ", 1 ungelesene Nachricht" else ", $unread ungelesene Nachrichten")
        if (folder.unreadMention) append(", Erwähnung")
        if (folder.hasCall) append(", laufender Anruf")
    }
    // The chosen folder stays in view: also when it was chosen from elsewhere („Alle Chats“
    // once the chosen one is gone) and when a counter makes it wider.
    val place = remember { BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    LaunchedEffect(selected, label) { if (selected) place.bringIntoView() }
    Box(
        Modifier
            .bringIntoViewRequester(place)
            .heightIn(min = 48.dp)
            .combinedClickable(
                interactionSource = touch,
                indication = null,
                // A tap on the chosen folder brings it back as well, after the row was moved by hand.
                onClick = {
                    onPick()
                    scope.launch { place.bringIntoView() }
                },
                onLongClickLabel = "Ordner-Menü",
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    menu = true
                },
            )
            .clearAndSetSemantics {
                contentDescription = label
                role = Role.Tab
                this.selected = selected
                customActions = listOf(CustomAccessibilityAction("Ordner-Menü") { menu = true; true })
            },
        contentAlignment = Alignment.Center,
    ) {
        Row(
            Modifier
                .heightIn(min = 36.dp)
                .clip(RoundedCornerShape(18.dp))
                .background(fill)
                .indication(touch, LocalIndication.current)
                .padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                folder.name,
                style = ListType.body,
                fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                color = if (selected) MaterialTheme.colorScheme.onSurface else colors.muted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 220.dp),
            )
            if (folder.hasCall || folder.unreadMention || unread > 0) {
                Row(
                    Modifier.padding(start = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    if (folder.hasCall) Box(Modifier.size(8.dp).clip(CircleShape).background(Color(0xFF2FB35A)))
                    if (folder.unreadMention) Badge("@", colors.accent, top = 0.dp)
                    if (unread > 0) {
                        Badge(if (unread > 99) "99+" else unread.toString(), if (folder.unreadQuiet) mutedBadge() else colors.accent, top = 0.dp)
                    }
                }
            }
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            // Asked when the menu opens: the counter leaves out chats that are switched off.
            if (remember { hasUnread() }) {
                DropdownMenuItem(text = { Text("Alle als gelesen markieren") }, onClick = { menu = false; onMarkRead() })
            }
            DropdownMenuItem(text = { Text(settingsLabel(folder)) }, onClick = { menu = false; onSettings() })
        }
    }
}

/** An empty folder: a line in the middle and the way to change that. */
@Composable
fun FolderEmpty(folder: FolderView, modifier: Modifier = Modifier, onSettings: () -> Unit) {
    Column(
        modifier.padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            if (folder.kind == "unread") "Keine ungelesenen Chats" else "Keine Chats in diesem Ordner",
            color = LocalTalkColors.current.muted,
            textAlign = TextAlign.Center,
        )
        TextButton(onClick = onSettings) { Text(settingsLabel(folder)) }
    }
}

/**
 * „Ordner erstellen“: the name of a new folder. [onConfirm] gets the trimmed name and
 * returns once it is done; the caller closes the dialog.
 */
@Composable
fun FolderNameDialog(initial: String, confirm: String, onCancel: () -> Unit, onConfirm: suspend (String) -> Unit) {
    var name by remember { mutableStateOf(initial) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    val valid = name.isNotBlank() && !busy
    val submit = {
        if (valid) {
            busy = true
            scope.launch {
                onConfirm(name.trim())
                busy = false
            }
        }
    }
    AlertDialog(
        onDismissRequest = onCancel,
        title = { Text("Ordner erstellen") },
        text = {
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(250) },
                label = { Text("Name des Ordners") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { submit() }),
                modifier = Modifier.fillMaxWidth().focusRequester(focus),
            )
        },
        confirmButton = { TextButton(onClick = { submit() }, enabled = valid) { Text(confirm) } },
        dismissButton = { TextButton(onClick = onCancel) { Text("Abbrechen") } },
    )
}

// --- page „Chat-Ordner“ ------------------------------------------------------------------

/** What [FoldersScreen] shows: the page, one own folder, or „Chats auswählen“ ([id] null: for a new folder). */
private data class FolderPage(val depth: Int, val id: String?)

/**
 * „Chat-Ordner“ (docs/folders.md): the folders of the row, the suggestions, and own folders
 * to create, fill, rename, move and delete. With [start] it opens that own folder for
 * editing right away, and back leaves from there.
 */
@Composable
fun FoldersScreen(sessions: SessionManager, state: UiState, start: String? = null, onBack: () -> Unit) {
    var editId by rememberSaveable { mutableStateOf(start) }
    var picking by rememberSaveable { mutableStateOf(false) }
    // A new folder: first its name (dialog over the page), then its chats.
    var naming by rememberSaveable { mutableStateOf(false) }
    var newName by rememberSaveable { mutableStateOf("") }
    val newChats = remember { mutableStateListOf<String>() }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    val folders = remember(state.roomsRev) { sessions.folderSettings() }
    val supported = remember(state.roomsRev) { sessions.foldersSupported() }
    // One step back; a new folder goes from its chats back to its name.
    val back: () -> Unit = {
        if (busy) {
            // The server is being asked: stay.
        } else if (picking) {
            picking = false
            if (editId == null) naming = true
        } else if (editId != null && start == null) {
            editId = null
        } else {
            onBack()
        }
    }
    BackHandler(onBack = back)
    // The folder being edited is gone: deleted here or on another device.
    val gone = editId != null && folders.isNotEmpty() && folders.none { it.id == editId && it.kind == "custom" }
    LaunchedEffect(gone) {
        if (!gone) return@LaunchedEffect
        picking = false
        if (start == null) editId = null else onBack()
    }

    val page = FolderPage(if (picking) 2 else if (editId != null) 1 else 0, editId)
    AnimatedContent(
        targetState = page,
        transitionSpec = {
            if (targetState.depth > initialState.depth) {
                slideInHorizontally { it } togetherWith slideOutHorizontally { -it / 4 }
            } else {
                slideInHorizontally { -it / 4 } togetherWith slideOutHorizontally { it }
            }
        },
        label = "folders",
    ) { p ->
        val id = p.id
        when {
            p.depth == 0 -> FolderListPage(
                sessions, folders, supported,
                onBack = back,
                onCreate = { naming = true },
                onEdit = { editId = it },
            )
            p.depth == 1 -> FolderEditPage(sessions, folders.find { it.id == id }, onBack = back, onChats = { picking = true })
            id == null -> ChatPicker(sessions, state, newChats, "Erstellen", busy, onBack = back) {
                busy = true
                scope.launch {
                    if (sessions.createFolder(newName, newChats.toList())) {
                        picking = false
                        newName = ""
                        newChats.clear()
                    }
                    busy = false
                }
            }
            else -> {
                // Archived chats are not listed; they keep the folder because they stay selected.
                val chosen = remember(id) { state.rooms.filter { id in it.tagIds }.map { it.token }.toMutableStateList() }
                ChatPicker(sessions, state, chosen, "Speichern", busy, onBack = back) {
                    busy = true
                    scope.launch {
                        if (sessions.groupAction { it.setFolderRooms(id, chosen.toList()) }) picking = false
                        busy = false
                    }
                }
            }
        }
    }
    if (naming) {
        FolderNameDialog(
            initial = newName,
            confirm = "Weiter",
            onCancel = { naming = false; newName = ""; newChats.clear() },
        ) { name ->
            newName = name
            naming = false
            picking = true
        }
    }
}

@Composable
private fun FolderListPage(
    sessions: SessionManager,
    folders: List<FolderView>,
    supported: Boolean,
    onBack: () -> Unit,
    onCreate: () -> Unit,
    onEdit: (String) -> Unit,
) {
    val muted = LocalTalkColors.current.muted
    val shown = folders.filter { it.enabled }
    val suggested = folders.filter { !it.enabled }
    val own = shown.filter { it.kind == "custom" }
    SettingsScaffold("Chat-Ordner", onBack) {
        Text(
            "Ordne deine Chats in Ordner und wechsle über der Chatliste zwischen ihnen.",
            style = ListType.body,
            color = muted,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp),
        )
        SectionTitle("Ordner", Modifier.semantics { heading() })
        if (supported) SettingRow(Icons.Filled.Add, "Ordner erstellen", onClick = onCreate)
        for (f in shown) {
            when (f.kind) {
                "all" -> FolderRow(f.name, null)
                "custom" -> {
                    val at = own.indexOf(f)
                    FolderRow(f.name, chatCount(f.chats.toInt()), onClick = { onEdit(f.id) }) {
                        IconButton(onClick = { sessions.chatAction { it.moveFolder(f.id, -1) } }, enabled = at > 0) {
                            Icon(Icons.Filled.KeyboardArrowUp, "${f.name} nach oben")
                        }
                        IconButton(onClick = { sessions.chatAction { it.moveFolder(f.id, 1) } }, enabled = at < own.lastIndex) {
                            Icon(Icons.Filled.KeyboardArrowDown, "${f.name} nach unten")
                        }
                    }
                }
                else -> FolderRow(f.name, f.hint) {
                    TextButton(
                        onClick = { sessions.setFolderEnabled(f.id, false) },
                        modifier = Modifier.semantics { contentDescription = "${f.name} entfernen" },
                    ) { Text("Entfernen") }
                }
            }
        }
        if (!supported) {
            Text(
                "Eigene Ordner gibt es ab Nextcloud Talk 24.",
                style = ListType.body,
                color = muted,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 16.dp),
            )
        }
        if (suggested.isNotEmpty()) {
            SectionDivider()
            SectionTitle("Vorgeschlagene Ordner", Modifier.semantics { heading() })
            for (f in suggested) {
                FolderRow(f.name, f.hint) {
                    TextButton(
                        onClick = { sessions.setFolderEnabled(f.id, true) },
                        modifier = Modifier.semantics { contentDescription = "${f.name} hinzufügen" },
                    ) { Text("Hinzufügen") }
                }
            }
        }
    }
}

/** A folder on the page „Chat-Ordner“: name, a muted line below it, its actions on the right. */
@Composable
private fun FolderRow(name: String, sub: String?, onClick: (() -> Unit)? = null, trailing: @Composable () -> Unit = {}) {
    val muted = LocalTalkColors.current.muted
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
            .padding(start = 24.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(TalkIcons.Folder, null, tint = muted, modifier = Modifier.size(24.dp))
        Spacer(Modifier.width(24.dp))
        Column(Modifier.weight(1f).padding(vertical = 8.dp)) {
            Text(name, style = ListType.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (!sub.isNullOrEmpty()) Text(sub, style = ListType.body, color = muted, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        trailing()
    }
}

/** An own folder: its name, its chats, and deleting it. [folder] is null once it is gone. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FolderEditPage(sessions: SessionManager, folder: FolderView?, onBack: () -> Unit, onChats: () -> Unit) {
    val colors = LocalTalkColors.current
    var name by rememberSaveable(folder?.id) { mutableStateOf(folder?.name.orEmpty()) }
    var busy by remember { mutableStateOf(false) }
    var deleting by rememberSaveable { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val changed = folder != null && name.trim() != folder.name
    val canSave = changed && name.isNotBlank() && !busy
    val save = {
        if (folder != null && canSave) {
            busy = true
            focus.clearFocus()
            scope.launch {
                sessions.groupAction { it.renameFolder(folder.id, name.trim()) }
                busy = false
            }
        }
    }
    val scroll = rememberScrollState()
    Scaffold(
        topBar = {
            ListTopBar(
                scroll.scrolled(),
                title = { Text("Ordner bearbeiten") },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück") } },
                actions = {
                    if (busy) CircularProgressIndicator(Modifier.padding(end = 16.dp).size(20.dp), strokeWidth = 2.dp)
                    else if (changed) TextButton(onClick = { save() }, enabled = canSave) { Text("Speichern") }
                },
            )
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize().imePadding().verticalScroll(scroll)) {
            if (folder == null) return@Column
            OutlinedTextField(
                value = name,
                onValueChange = { name = it.take(250) },
                label = { Text("Name des Ordners") },
                singleLine = true,
                enabled = !busy,
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { if (changed) save() else focus.clearFocus() }),
                modifier = Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 16.dp),
            )
            SettingRow(
                TalkIcons.Chat, "Chats auswählen", chatCount(folder.chats.toInt()),
                onClick = onChats,
                trailing = { Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = colors.muted) },
            )
            SectionDivider()
            SettingRow(TalkIcons.Delete, "Ordner löschen", tint = colors.danger, onClick = { deleting = true })
        }
    }
    if (deleting && folder != null) {
        ConfirmDialog(
            title = "Diesen Chat-Ordner löschen?",
            text = "Die Chats bleiben erhalten.",
            confirm = "Löschen",
            onDismiss = { deleting = false },
        ) {
            deleting = false
            // The page closes once the folder is gone from the list.
            sessions.chatAction { it.deleteFolder(folder.id) }
        }
    }
}

/**
 * „Chats auswählen“: a search and every chat that is not archived, with round checks, as
 * in „Mitglieder hinzufügen“. [selected] holds tokens; ones that are not listed stay in it.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ChatPicker(
    sessions: SessionManager,
    state: UiState,
    selected: SnapshotStateList<String>,
    confirmLabel: String,
    busy: Boolean,
    onBack: () -> Unit,
    onConfirm: () -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    val rooms: List<RoomView> = remember(state.roomsRev, query) {
        sessions.folderRooms(FOLDER_ALL, query.trim(), null).flatMap { it.rooms }.filter { !it.isArchived }
    }
    val list = rememberLazyListState()
    val scrolled = list.scrolled()
    Scaffold(
        topBar = {
            ListTopBar(
                scrolled,
                title = { Text("Chats auswählen") },
                navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück") } },
            )
        },
        floatingActionButton = {
            ExtendedFloatingActionButton(
                onClick = { if (!busy) onConfirm() },
                containerColor = LocalTalkColors.current.accent,
                contentColor = Color.White,
                modifier = Modifier.imePadding(),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(20.dp), color = Color.White, strokeWidth = 2.dp)
                else Text(confirmLabel)
            }
        },
    ) { padding ->
        Column(Modifier.padding(padding).fillMaxSize()) {
            NameSearchField(query, { query = it }, placeholder = "Suchen", scrolled = scrolled)
            LazyColumn(Modifier.fillMaxSize().imePadding(), state = list) {
                items(rooms, key = { it.token }) { room ->
                    val on = room.token in selected
                    Row(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(min = 64.dp)
                            .clickable {
                                if (busy) return@clickable
                                if (on) selected.remove(room.token) else selected.add(room.token)
                            }
                            .semantics(mergeDescendants = true) {
                                contentDescription = "${room.name}, " + if (on) "ausgewählt" else "nicht ausgewählt"
                            }
                            .padding(horizontal = 24.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Avatar(room.name, 40.dp, room.token, room.avatarVersion, sessions)
                        Spacer(Modifier.width(16.dp))
                        Text(room.name, style = ListType.title, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                        Spacer(Modifier.width(16.dp))
                        RoundCheck(on)
                    }
                }
                if (rooms.isEmpty() && query.isNotBlank()) {
                    item(key = "none") {
                        Text("Keine Treffer", color = LocalTalkColors.current.muted, modifier = Modifier.fillMaxWidth().padding(24.dp))
                    }
                }
                item(key = "end") { Spacer(Modifier.height(88.dp)) }
            }
        }
    }
}
