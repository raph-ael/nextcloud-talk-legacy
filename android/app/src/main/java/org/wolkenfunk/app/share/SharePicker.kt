package org.wolkenfunk.app.share

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.wolkenfunk.app.SessionManager
import org.wolkenfunk.app.SessionState
import org.wolkenfunk.app.UiState
import org.wolkenfunk.app.ui.AccountRow
import org.wolkenfunk.app.ui.Avatar
import org.wolkenfunk.app.ui.ListTopBar
import org.wolkenfunk.app.ui.ListType
import org.wolkenfunk.app.ui.LocalAvatarAccount
import org.wolkenfunk.app.ui.LocalTalkColors
import org.wolkenfunk.app.ui.NameSearchField
import org.wolkenfunk.app.ui.TalkIcons
import org.wolkenfunk.app.ui.scrolled
import uniffi.talk_ffi.RoomView

/**
 * „Senden an“ (docs/sharing.md „Chat wählen“): the chats of one account to pick from, with a
 * search by name; from two accounts on their rows stand first. [account] is the chosen one,
 * which need not be the shown one; choosing another here switches nothing in the app.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SharePicker(
    sessions: SessionManager,
    state: UiState,
    account: String,
    onAccount: (String) -> Unit,
    onCancel: () -> Unit,
    onOpenApp: () -> Unit,
    onPick: (RoomView) -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    val tick by sessions.roomsTick.collectAsState()
    BackHandler(onBack = onCancel)
    // The header turns grey once the list has left its start, as on the app's list pages (docs/folders.md).
    val list = rememberLazyListState()
    val scrolled = list.scrolled()
    Scaffold(
        topBar = {
            ListTopBar(
                scrolled,
                navigationIcon = { IconButton(onClick = onCancel) { Icon(TalkIcons.Close, "Abbrechen") } },
                title = { Text("Senden an", fontSize = 18.sp, modifier = Modifier.semantics { heading() }) },
            )
        },
    ) { padding ->
        Column(Modifier.padding(padding).consumeWindowInsets(padding).imePadding().fillMaxSize()) {
            when (state.session) {
                SessionState.LOADING -> Column(
                    Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) { CircularProgressIndicator() }

                SessionState.LOGGED_OUT -> Column(
                    Modifier.fillMaxSize().padding(32.dp),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text("Melde dich zuerst in Wolkenfunk an", style = ListType.title, textAlign = TextAlign.Center)
                    Spacer(Modifier.height(20.dp))
                    Button(
                        onClick = onOpenApp,
                        colors = ButtonDefaults.buttonColors(containerColor = LocalTalkColors.current.accent, contentColor = Color.White),
                    ) { Text("Wolkenfunk öffnen") }
                }

                SessionState.READY -> {
                    // Again with every room list of any account and every keystroke.
                    val rooms = remember(account, query, tick, state.roomsRev) { sessions.shareRooms(account, query) }
                    NameSearchField(query, { query = it }, placeholder = "Suchen", scrolled = scrolled)
                    // The rows below draw the avatars of the chosen account.
                    CompositionLocalProvider(LocalAvatarAccount provides account) {
                        LazyColumn(Modifier.fillMaxSize(), state = list) {
                            if (state.accounts.size >= 2) {
                                items(state.accounts, key = { "a:${it.id}" }, contentType = { "account" }) { a ->
                                    AccountRow(sessions, a, active = a.id == account, locked = false) { onAccount(a.id) }
                                }
                                item(key = "divider", contentType = "divider") {
                                    HorizontalDivider(Modifier.padding(vertical = 4.dp), color = LocalTalkColors.current.chip)
                                }
                            }
                            items(rooms, key = { "r:${it.token}" }, contentType = { "room" }) { room ->
                                ChatRow(sessions, room) { onPick(room) }
                            }
                            if (rooms.isEmpty()) {
                                item(key = "empty", contentType = "empty") {
                                    Text(
                                        "Keine Chats gefunden",
                                        color = LocalTalkColors.current.muted,
                                        modifier = Modifier.fillMaxWidth().padding(32.dp),
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

/** A chat to pick: avatar and name, with the chat list's metrics. */
@Composable
private fun ChatRow(sessions: SessionManager, room: RoomView, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = 64.dp).clickable(onClick = onClick).padding(horizontal = 24.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Avatar(room.name, 48.dp, room.token, room.avatarVersion, sessions)
        Spacer(Modifier.width(20.dp))
        Text(room.name, style = ListType.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}
