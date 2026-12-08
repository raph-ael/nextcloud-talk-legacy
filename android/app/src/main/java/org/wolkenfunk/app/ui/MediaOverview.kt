package org.wolkenfunk.app.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.Toast
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import org.wolkenfunk.app.SessionManager
import uniffi.talk_ffi.FileAttachment
import uniffi.talk_ffi.MediaItem
import uniffi.talk_ffi.MediaPage
import uniffi.talk_ffi.MediaSummary
import uniffi.talk_ffi.MediaTab
import uniffi.talk_ffi.RoomView

// What was shared in a chat (docs/media.md): the strip on the info page and the overview
// with its tabs.

private class TabSpec(val tab: MediaTab, val label: String, val empty: String)

private val TABS = listOf(
    TabSpec(MediaTab.MEDIA, "Medien", "Keine Bilder oder Videos"),
    TabSpec(MediaTab.FILES, "Dateien", "Keine Dateien"),
    TabSpec(MediaTab.AUDIO, "Audio", "Keine Sprachnachrichten oder Audiodateien"),
    TabSpec(MediaTab.LINKS, "Links", "Keine Links"),
    TabSpec(MediaTab.RECORDINGS, "Aufnahmen", "Keine Aufnahmen"),
)

/** Pictures the viewer can show; a video or a picture without preview opens in Nextcloud. */
private fun isImage(i: MediaItem) = i.attachment?.let { it.mimetype.startsWith("image/") && it.previewAvailable } == true

private fun openLink(context: Context, url: String) {
    if (url.isEmpty()) return
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}

/** Where the viewer starts: the pictures of a list and the one that was tapped. */
class ViewedImages(val fileIds: List<String>, val index: Int)

private fun viewed(items: List<MediaItem>, tapped: MediaItem): ViewedImages {
    val images = items.filter(::isImage)
    return ViewedImages(images.map { it.attachment!!.id }, images.indexOfFirst { it.key == tapped.key })
}

/** A square preview; a video or a picture without one shows its name. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun MediaTile(sessions: SessionManager, item: MediaItem, modifier: Modifier, onOpen: () -> Unit, onMenu: (() -> Unit)? = null) {
    val a = item.attachment ?: return
    val colors = LocalTalkColors.current
    val video = a.mimetype.startsWith("video/")
    val image by produceState(sessions.cachedThumbnail(a.id), a.id) {
        if (value == null && a.previewAvailable) value = sessions.thumbnail(a.id)
    }
    Box(
        modifier
            .aspectRatio(1f)
            .background(colors.chip)
            .combinedClickable(onClick = onOpen, onLongClick = onMenu)
            .semantics { contentDescription = "${if (video) "Video" else "Bild"} ${a.name}" },
        contentAlignment = Alignment.Center,
    ) {
        val img = image
        if (img != null) {
            Image(img, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
        } else if (!a.previewAvailable) {
            // Below the ▶ of a video, else in the middle.
            Text(
                a.name,
                color = colors.muted,
                fontSize = 11.sp,
                lineHeight = 14.sp,
                maxLines = if (video) 1 else 3,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
                modifier = Modifier.align(if (video) Alignment.BottomCenter else Alignment.Center).padding(6.dp),
            )
        }
        if (video) {
            Box(Modifier.size(32.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.5f)), contentAlignment = Alignment.Center) {
                Icon(TalkIcons.Play, null, tint = Color.White, modifier = Modifier.size(20.dp))
            }
        }
    }
}

private const val STRIP_TILES = 4

/**
 * On the info page of a chat: the newest pictures and „Alle anzeigen“. [onView] opens the
 * viewer over the page.
 */
@Composable
fun MediaSection(sessions: SessionManager, token: String, onAll: () -> Unit, onView: (ViewedImages) -> Unit) {
    val context = LocalContext.current
    val summary by produceState<MediaSummary?>(null, token) { value = sessions.mediaSummary(token) }
    val recent = summary?.recent.orEmpty().take(STRIP_TILES)
    SectionTitle("Medien, Dateien und Links")
    if (recent.isNotEmpty()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            for (slot in 0 until STRIP_TILES) {
                val item = recent.getOrNull(slot)
                if (item == null) Spacer(Modifier.weight(1f))
                else MediaTile(sessions, item, Modifier.weight(1f).clip(RoundedCornerShape(6.dp)), onOpen = {
                    if (isImage(item)) onView(viewed(recent, item)) else openLink(context, item.attachment?.link.orEmpty())
                })
            }
        }
    }
    Text(
        "Alle anzeigen",
        color = LocalTalkColors.current.accent,
        style = ListType.title,
        modifier = Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = onAll).padding(horizontal = 24.dp, vertical = 16.dp),
    )
}

/** One tab of the overview as it is loaded: pages follow each other until the cursor is empty. */
private class MediaList(private val sessions: SessionManager, private val token: String, val tab: MediaTab, private val scope: CoroutineScope) {
    var page by mutableStateOf<MediaPage?>(null)
        private set
    var failed by mutableStateOf(false)
        private set
    var loading by mutableStateOf(false)
        private set
    /** Counts the pages that came, so the next one is asked for even when the cursor stayed. */
    var rounds by mutableIntStateOf(0)
        private set

    /** Loads the page after [cursor]; without one the list starts over. */
    fun load(cursor: Long?) {
        if (loading) return
        loading = true
        failed = false
        scope.launch {
            val next = sessions.mediaPage(token, tab, cursor)
            val old = page
            when {
                next == null -> failed = true
                cursor == null || old == null -> page = next
                else -> page = MediaPage((old.items + next.items).distinctBy { it.key }, next.cursor, next.incomplete)
            }
            if (next != null) rounds++
            loading = false
        }
    }

    fun drop(key: String) {
        page = page?.let { MediaPage(it.items.filter { i -> i.key != key }, it.cursor, it.incomplete) }
    }
}

/**
 * The overview of a chat: its name, the tabs, and below them what was shared, newest first
 * under headings. [onShowInChat] leaves it for the message in the chat.
 */
@Composable
fun MediaOverviewScreen(sessions: SessionManager, room: RoomView, onBack: () -> Unit, onShowInChat: (Long) -> Unit) {
    val context = LocalContext.current
    val token = room.token
    val scope = rememberCoroutineScope()
    var tab by rememberSaveable(token) { mutableStateOf(MediaTab.MEDIA) }
    val hasRecordings by produceState(false, token) { value = sessions.mediaSummary(token)?.hasRecordings == true }
    val tabs = TABS.filter { it.tab != MediaTab.RECORDINGS || hasRecordings }
    val list = remember(token, tab) { MediaList(sessions, token, tab, scope) }
    LaunchedEffect(list) { list.load(null) }

    var viewer by remember { mutableStateOf<ViewedImages?>(null) }
    var call by remember { mutableStateOf<MediaItem?>(null) }
    var menu by remember { mutableStateOf<MediaItem?>(null) }
    var deleting by remember { mutableStateOf<MediaItem?>(null) }
    var busy by remember { mutableStateOf(false) }
    // The first lines of summaries that were asked for one by one, by entry.
    val summaries = remember(token) { mutableStateMapOf<String, String>() }

    fun toast(text: String) = Toast.makeText(context, text, Toast.LENGTH_SHORT).show()

    fun share(item: MediaItem) {
        if (busy) return
        busy = true
        scope.launch {
            val error = sessions.shareOwnRecording(token, item.key)
            busy = false
            if (error != null) return@launch toast(error)
            toast("Die Aufnahme steht jetzt im Chat")
            call = null
            list.load(null)
        }
    }

    fun remove(item: MediaItem) {
        if (busy) return
        busy = true
        scope.launch {
            val error = sessions.deleteOwn(token, item.ownIds)
            busy = false
            deleting = null
            error?.let(::toast)
            // A recording stays with the user: only the server knows what is left of the entry.
            if (item.call != null) list.load(null) else if (error == null) list.drop(item.key)
        }
    }

    fun entries(item: MediaItem): List<MenuEntry> = buildList {
        if (item.messageId > 0) add(MenuEntry(TalkIcons.Chat, "Im Chat anzeigen") { onShowInChat(item.messageId) })
        if (item.url.isNotEmpty()) add(MenuEntry(TalkIcons.Copy, "Link kopieren") {
            context.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Link", item.url))
            toast("Link kopiert")
        })
        item.attachment?.takeIf { it.path.isNotEmpty() }?.let { a -> add(MenuEntry(Icons.Filled.Share, "Teilen") { sessions.shareFile(a) }) }
        if (item.call?.`private` == true && room.canChat) add(MenuEntry(TalkIcons.Send, "Für alle in den Chat stellen") { share(item) })
        if (item.ownIds.isNotEmpty() && room.canChat) add(MenuEntry(TalkIcons.Delete, "Löschen", danger = true) { deleting = item })
    }

    val haptics = LocalHapticFeedback.current
    val gridState = remember(list) { LazyGridState() }
    Scaffold(
        topBar = {
            Column {
                ListTopBar(
                    gridState.canScrollBackward,
                    title = { Text(room.name, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                    navigationIcon = { IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Zurück") } },
                )
                MediaTabs(tabs, tab, gridState.canScrollBackward) { tab = it }
            }
        },
    ) { padding ->
        MediaGrid(
            sessions, token, list, gridState,
            empty = TABS.first { it.tab == tab }.empty,
            summaries = summaries,
            modifier = Modifier.padding(padding).fillMaxSize(),
            onOpen = { item ->
                val a = item.attachment
                when {
                    item.call != null -> call = item
                    item.url.isNotEmpty() -> openLink(context, item.url)
                    a == null -> Unit
                    isImage(item) -> viewer = viewed(list.page?.items.orEmpty(), item)
                    // A video plays in Nextcloud; a file opens as in the chat.
                    tab != MediaTab.MEDIA && a.path.isNotEmpty() -> sessions.openFile(a)
                    else -> openLink(context, a.link)
                }
            },
            onMenu = { item ->
                if (entries(item).isNotEmpty()) {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    menu = item
                }
            },
        )
    }

    menu?.let { item -> EntryMenu(entries(item)) { menu = null } }
    viewer?.let { v -> ImagePager(sessions, v.fileIds, v.index) { viewer = null } }
    call?.let { item ->
        val c = item.call ?: return@let
        val target = remember(item.key) {
            CallPageTarget(
                c.title,
                c.recorded,
                item.attachment,
                loadRecording = if (item.attachment == null) ({ sessions.mediaCallRecording(token, item.key) }) else null,
            ) { sessions.mediaCallTexts(token, item.key) }
        }
        CallPage(
            sessions,
            target,
            below = {
                // An own recording that was kept (docs/media.md „Eigene Aufnahmen“).
                if (c.`private`) {
                    Text("Die Aufnahme hast nur du.", color = LocalTalkColors.current.muted, fontSize = 14.sp, modifier = Modifier.padding(top = 12.dp))
                    if (room.canChat) {
                        Button(onClick = { share(item) }, enabled = !busy, modifier = Modifier.padding(top = 8.dp)) {
                            Text("Für alle in den Chat stellen")
                        }
                    }
                }
            },
        ) { call = null }
    }
    deleting?.let { item ->
        // The same questions as in the chat.
        if (item.call != null) {
            ConfirmDialog(
                "Aus dem Chat löschen?",
                "Was du von diesem Anruf in den Chat gestellt hast, wird für alle gelöscht. Die Dateien bleiben in deiner Nextcloud.",
                "Löschen",
                onDismiss = { if (!busy) deleting = null },
            ) { remove(item) }
        } else {
            val text = "Sie wird für alle im Chat gelöscht." + if (item.attachment != null) " Die Datei selbst bleibt erhalten." else ""
            ConfirmDialog("Nachricht löschen?", text, "Löschen", onDismiss = { if (!busy) deleting = null }) { remove(item) }
        }
    }
}

/** The tabs in one line that scrolls sideways, with the looks of the folders above the chat list. */
@Composable
private fun MediaTabs(tabs: List<TabSpec>, chosen: MediaTab, scrolled: Boolean, onPick: (MediaTab) -> Unit) {
    val colors = LocalTalkColors.current
    val fill = barColor(scrolled, counter = true)
    Row(
        Modifier
            .fillMaxWidth()
            .background(barColor(scrolled))
            .horizontalScroll(rememberScrollState())
            .selectableGroup()
            .padding(horizontal = 8.dp),
    ) {
        for (t in tabs) {
            val selected = t.tab == chosen
            val place = remember { BringIntoViewRequester() }
            LaunchedEffect(selected) { if (selected) place.bringIntoView() }
            Box(
                Modifier
                    .bringIntoViewRequester(place)
                    .heightIn(min = 48.dp)
                    .selectable(selected = selected, role = Role.Tab) { onPick(t.tab) },
                contentAlignment = Alignment.Center,
            ) {
                Box(
                    Modifier
                        .heightIn(min = 36.dp)
                        .clip(RoundedCornerShape(18.dp))
                        .background(if (selected) fill else Color.Transparent)
                        .padding(horizontal = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        t.label,
                        style = ListType.body,
                        fontWeight = if (selected) FontWeight.Medium else FontWeight.Normal,
                        color = if (selected) MaterialTheme.colorScheme.onSurface else colors.muted,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

private class Section(val label: String, val items: List<MediaItem>)

/** What the headings go by: for a recorded call when it began, else when it was sent. */
private fun sectionTime(item: MediaItem): Long =
    item.call?.started?.takeIf { it.isNotEmpty() }?.let(::localSeconds) ?: item.timestamp

private fun sections(items: List<MediaItem>): List<Section> {
    val out = mutableListOf<Pair<String, MutableList<MediaItem>>>()
    val today = java.time.LocalDate.now()
    for (item in items) {
        val label = mediaSection(sectionTime(item), today)
        if (out.lastOrNull()?.first == label) out.last().second += item else out += label to mutableListOf(item)
    }
    return out.map { Section(it.first, it.second) }
}

@Composable
private fun MediaGrid(
    sessions: SessionManager,
    token: String,
    list: MediaList,
    state: LazyGridState,
    empty: String,
    summaries: MutableMap<String, String>,
    modifier: Modifier,
    onOpen: (MediaItem) -> Unit,
    onMenu: (MediaItem) -> Unit,
) {
    val colors = LocalTalkColors.current
    val page = list.page
    val items = page?.items.orEmpty()
    val cursor = page?.cursor
    val tiles = list.tab == MediaTab.MEDIA
    val groups = remember(items) { sections(items) }

    // The next page when the end comes near.
    LaunchedEffect(list, cursor, list.failed, list.rounds) {
        if (cursor == null || list.failed) return@LaunchedEffect
        snapshotFlow {
            val info = state.layoutInfo
            (info.visibleItemsInfo.lastOrNull()?.index ?: 0) >= info.totalItemsCount - 12
        }.first { it }
        list.load(cursor)
    }

    if (page == null) {
        // Not part of the list: it would keep its place at the end once the entries come.
        Box(modifier, contentAlignment = Alignment.TopCenter) {
            if (list.failed) RetryRow("Konnte nicht geladen werden") { list.load(null) }
            else CircularProgressIndicator(Modifier.padding(24.dp).size(24.dp), strokeWidth = 2.dp)
        }
        return
    }
    LazyVerticalGrid(
        columns = if (tiles) GridCells.Adaptive(88.dp) else GridCells.Fixed(1),
        state = state,
        modifier = modifier,
        contentPadding = PaddingValues(horizontal = if (tiles) 2.dp else 0.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
        verticalArrangement = Arrangement.spacedBy(if (tiles) 2.dp else 0.dp),
    ) {
        groups.forEachIndexed { n, group ->
            item(key = "heading-$n", span = { GridItemSpan(maxLineSpan) }, contentType = "heading") { SectionTitle(group.label) }
            items(group.items.size, key = { group.items[it].key }, contentType = { if (tiles) "tile" else "row" }) { i ->
                val item = group.items[i]
                if (tiles) MediaTile(sessions, item, Modifier, onOpen = { onOpen(item) }, onMenu = { onMenu(item) })
                else MediaRow(sessions, token, item, summaries, onOpen = { onOpen(item) }, onMenu = { onMenu(item) })
            }
        }
        item(key = "end", span = { GridItemSpan(maxLineSpan) }, contentType = "end") {
            Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                val note: @Composable (String) -> Unit = {
                    Text(it, color = colors.muted, style = ListType.body, textAlign = TextAlign.Center, modifier = Modifier.padding(24.dp))
                }
                if (items.isEmpty() && cursor == null && !list.failed) note(empty)
                if (page.incomplete && cursor == null) note("Ältere Links fehlen vielleicht noch.")
                if (list.failed) RetryRow("Konnte nicht geladen werden") { list.load(cursor) }
                else if (cursor != null) CircularProgressIndicator(Modifier.padding(24.dp).size(24.dp), strokeWidth = 2.dp)
            }
        }
    }
}

/** One entry of a list: files, audio, links and recorded calls. */
@Composable
private fun MediaRow(
    sessions: SessionManager,
    token: String,
    item: MediaItem,
    summaries: MutableMap<String, String>,
    onOpen: () -> Unit,
    onMenu: () -> Unit,
) {
    val colors = LocalTalkColors.current
    val who = "${if (item.isOwn) "Du" else item.author} · ${listTime(item.timestamp)}"
    val call = item.call
    val a = item.attachment
    when {
        call != null -> {
            // Only what is looked at: every summary is a file of its own.
            val missing = call.hasSummary && call.summary.isEmpty()
            LaunchedEffect(item.key, missing) {
                if (missing && item.key !in summaries) {
                    sessions.mediaCallTexts(token, item.key).getOrNull()?.let { summaries[item.key] = it.summary }
                }
            }
            val what = when {
                call.`private` -> if (item.messageId > 0) "Aufnahme nur bei dir" else "Nur du"
                item.isOwn -> "Von dir geteilt"
                else -> ""
            }
            Entry(
                icon = { EntryIcon(TalkIcons.Call) },
                title = call.recorded.ifEmpty { call.title },
                sub = summaryLine(call.summary.ifEmpty { summaries[item.key].orEmpty() }),
                who = listOf(if (call.recorded.isNotEmpty()) call.title else "", what).filter { it.isNotEmpty() }.joinToString(" · "),
                onOpen = onOpen,
                onMenu = onMenu,
            )
        }
        item.url.isNotEmpty() -> Entry(
            icon = { EntryIcon(TalkIcons.Link) },
            title = item.url.replace(Regex("^https?://(www\\.)?"), "").removeSuffix("/"),
            sub = item.text,
            who = who,
            onOpen = onOpen,
            onMenu = onMenu,
        )
        a == null -> Unit
        a.voiceMessage || a.mimetype.startsWith("audio/") -> AudioEntry(sessions, item, a, who, onMenu)
        else -> {
            val contact = a.contactName.isNotEmpty()
            Entry(
                icon = {
                    when {
                        sessions.isOpening(a.id) -> CircularProgressIndicator(Modifier.size(26.dp), strokeWidth = 3.dp)
                        contact -> Avatar(a.contactName, 40.dp)
                        else -> EntryIcon(TalkIcons.File)
                    }
                },
                title = if (contact) a.contactName else a.name,
                sub = item.text,
                who = "${if (contact) "Kontakt" else fileSize(a.size)} · $who",
                onOpen = onOpen,
                onMenu = onMenu,
            )
        }
    }
}

@Composable
private fun EntryIcon(icon: ImageVector) {
    val colors = LocalTalkColors.current
    Box(Modifier.size(40.dp).clip(CircleShape).background(colors.chip), contentAlignment = Alignment.Center) {
        Icon(icon, null, tint = colors.muted, modifier = Modifier.size(22.dp))
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Entry(icon: @Composable () -> Unit, title: String, sub: String, who: String, onOpen: () -> Unit, onMenu: () -> Unit) {
    val muted = LocalTalkColors.current.muted
    Row(
        Modifier
            .fillMaxWidth()
            .heightIn(min = 64.dp)
            .combinedClickable(onClick = onOpen, onLongClickLabel = "Menü", onLongClick = onMenu)
            .padding(horizontal = 24.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(40.dp), contentAlignment = Alignment.Center) { icon() }
        Spacer(Modifier.width(16.dp))
        Column(Modifier.weight(1f)) {
            Text(title, style = ListType.title, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (sub.isNotEmpty()) Text(sub, style = ListType.body, color = muted, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (who.isNotEmpty()) Text(who, style = ListType.body, color = muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** A voice message or an audio file: the player, below it what it is, what was said, who and when. */
@Composable
private fun AudioEntry(sessions: SessionManager, item: MediaItem, a: FileAttachment, who: String, onMenu: () -> Unit) {
    val muted = LocalTalkColors.current.muted
    val title = if (a.voiceMessage) "Sprachnachricht" else a.name
    val menu by rememberUpdatedState(onMenu)
    Column(
        Modifier
            .fillMaxWidth()
            .pointerInput(Unit) { detectTapGestures(onLongPress = { menu() }) }
            .padding(horizontal = 24.dp, vertical = 10.dp),
    ) {
        FilePlayer(
            sessions.voice,
            a,
            MaterialTheme.colorScheme.onSurface,
            what = title,
            from = if (item.isOwn) "Du" else item.author,
            onLongPress = onMenu,
        )
        Text(title, style = ListType.title, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 6.dp))
        if (item.text.isNotEmpty()) Text(item.text, style = ListType.body, color = muted, maxLines = 3, overflow = TextOverflow.Ellipsis)
        Text(who, style = ListType.body, color = muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private class MenuEntry(val icon: ImageVector, val label: String, val danger: Boolean = false, val run: () -> Unit)

/** What a long press on an entry offers, as a sheet like the chat menu. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EntryMenu(entries: List<MenuEntry>, onDismiss: () -> Unit) {
    val danger = LocalTalkColors.current.danger
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxWidth().padding(bottom = 16.dp)) {
            for (e in entries) {
                SettingRow(e.icon, e.label, tint = if (e.danger) danger else null, onClick = {
                    onDismiss()
                    e.run()
                })
            }
        }
    }
}
