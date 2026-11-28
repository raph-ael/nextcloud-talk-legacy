package org.wolkenfunk.app.share

import android.content.Intent
import android.content.res.Configuration
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Bundle
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.core.content.IntentCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.wolkenfunk.app.Appearance
import org.wolkenfunk.app.MainActivity
import org.wolkenfunk.app.Notifications
import org.wolkenfunk.app.SessionState
import org.wolkenfunk.app.TalkApplication
import org.wolkenfunk.app.ThemeMode
import org.wolkenfunk.app.media.decodableImage
import org.wolkenfunk.app.media.sendsAsImage
import org.wolkenfunk.app.ui.DarkSystemBars
import org.wolkenfunk.app.ui.FileSendScreen
import org.wolkenfunk.app.ui.MediaSendScreen
import org.wolkenfunk.app.ui.TalkTheme
import uniffi.talk_ffi.RoomView

/**
 * Sharing from other apps into a chat (docs/sharing.md): „Wolkenfunk“ in the share sheet opens
 * the chat picker, a chat there (`EXTRA_SHORTCUT_ID`) goes straight to the send screen. Text
 * lands in the chat's input field, files go out through the outbox like from the chat.
 *
 * Exported, and fed by other apps: only `content://` addresses are read, and none of the
 * app's own provider. The permission to read them belongs to this activity, so the files are
 * copied into the staging folder here, and it closes only after that.
 */
class ShareActivity : ComponentActivity() {
    private val sessions get() = (application as TalkApplication).sessions
    private val appearance get() = (application as TalkApplication).appearance

    /** What was shared, cleaned: [text] trimmed, [uris] only the readable kind, each once. */
    private class Shared(val text: String, val uris: List<Uri>, val shortcut: String?)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val systemDark = (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        applyDesign(appearance.state.value.isDark(systemDark))
        val shared = read(intent)
        if (shared == null) {
            Toast.makeText(this, "Das lässt sich nicht teilen", Toast.LENGTH_LONG).show()
            finish()
            return
        }
        // A chat of the share sheet skips the picker. One that is gone is said once (not again
        // after a rotation), then the picker opens.
        val direct = shared.shortcut?.takeIf { id -> split(id)?.let { (a, t) -> sessions.shareRoom(a, t) } != null }
        if (shared.shortcut != null && direct == null && savedInstanceState == null &&
            sessions.state.value.session == SessionState.READY
        ) {
            Toast.makeText(this, "Diesen Chat gibt es nicht mehr", Toast.LENGTH_LONG).show()
        }
        setContent {
            val look by appearance.state.collectAsStateWithLifecycle()
            val dark = look.isDark(isSystemInDarkTheme())
            LaunchedEffect(dark) { applyDesign(dark) }
            TalkTheme(dark = dark, accent = look.accent) { Flow(shared, direct) }
        }
    }

    private fun Appearance.isDark(systemDark: Boolean) = when (theme) {
        ThemeMode.SYSTEM -> systemDark
        ThemeMode.LIGHT -> false
        ThemeMode.DARK -> true
    }

    /** System bars and window background as in the app (MainActivity). */
    private fun applyDesign(dark: Boolean) {
        val transparent = android.graphics.Color.TRANSPARENT
        val lightScrim = android.graphics.Color.argb(0xe6, 0xFF, 0xFF, 0xFF)
        val darkScrim = android.graphics.Color.argb(0x80, 0x1b, 0x1b, 0x1b)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(transparent, transparent) { dark },
            navigationBarStyle = SystemBarStyle.auto(lightScrim, darkScrim) { dark },
        )
        window.setBackgroundDrawable(ColorDrawable(if (dark) 0xFF121212.toInt() else android.graphics.Color.WHITE))
    }

    /**
     * Reads `EXTRA_TEXT` and `EXTRA_STREAM` (one or a list); the subject is not used. `null`:
     * neither text nor an address that may be read. The extras come from a foreign app, so a
     * wrong type or a broken parcel counts as missing.
     */
    private fun read(intent: Intent?): Shared? {
        if (intent == null) return null
        val text = runCatching {
            intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
                ?: intent.getCharSequenceArrayListExtra(Intent.EXTRA_TEXT)?.joinToString("\n")
        }.getOrNull().orEmpty().trim()
        val streams: List<Uri> = runCatching {
            when (intent.action) {
                Intent.ACTION_SEND -> listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
                Intent.ACTION_SEND_MULTIPLE ->
                    IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty().filterNotNull()
                else -> emptyList()
            }
        }.getOrDefault(emptyList())
        val uris = streams.filter(::readable).distinct()
        if (text.isEmpty() && uris.isEmpty()) return null
        val shortcut = runCatching { intent.getStringExtra(Intent.EXTRA_SHORTCUT_ID) }.getOrNull()
        return Shared(text, uris, shortcut)
    }

    /**
     * Only `content://`, and not of a provider of this app: with `file://` or the own file
     * provider another app could slip the app's own files in for sending.
     */
    private fun readable(uri: Uri): Boolean {
        if (uri.scheme != "content") return false
        val authority = uri.authority?.substringAfterLast('@')?.takeIf { it.isNotEmpty() } ?: return false
        val owner = runCatching { packageManager.resolveContentProvider(authority, 0)?.packageName }.getOrNull()
        return owner != packageName
    }

    /** A chosen chat, by account and token (survives a rotation as two strings). */
    private fun split(id: String): Pair<String, String>? {
        val at = id.lastIndexOf('|')
        return if (at <= 0 || at == id.length - 1) null else id.substring(0, at) to id.substring(at + 1)
    }

    @Composable
    private fun Flow(shared: Shared, named: String?) {
        val state by sessions.state.collectAsStateWithLifecycle()
        // Chat lists of the other accounts change without the shown state changing.
        val tick by sessions.roomsTick.collectAsStateWithLifecycle()
        // The account whose chats the picker lists; the app's active one stays as it is.
        var account by rememberSaveable { mutableStateOf<String?>(null) }
        val listed = account?.takeIf { id -> state.accounts.any { it.id == id } } ?: state.accountId
        // The chat chosen (`<Konto>|<Token>`), and whether the share sheet named it.
        var chosen by rememberSaveable { mutableStateOf(named) }
        var direct by rememberSaveable { mutableStateOf(named != null) }
        val target = chosen?.let(::split)
        val room = target?.let { (a, t) -> remember(chosen, tick, state.roomsRev, state.accounts) { sessions.shareRoom(a, t) } }
        // Gone while the send screen stood (left, signed out): back to the picker.
        LaunchedEffect(chosen, room) {
            if (chosen != null && room == null) {
                chosen = null
                direct = false
            }
        }

        if (target == null || room == null) {
            DarkSystemBars(false)
            SharePicker(
                sessions,
                state,
                account = listed,
                onAccount = { account = it },
                onCancel = { finish() },
                onOpenApp = {
                    startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    finish()
                },
                onPick = { picked ->
                    if (shared.uris.isEmpty()) {
                        shareText(listed, picked, shared.text)
                    } else {
                        direct = false
                        chosen = Notifications.chatKey(listed, picked.token)
                    }
                },
            )
            return
        }
        val (toAccount, token) = target
        if (shared.uris.isEmpty()) {
            // A chat of the share sheet, text only: nothing to show.
            LaunchedEffect(chosen) { shareText(toAccount, room, shared.text) }
            return
        }
        // From the picker the way back leads there; a chat of the share sheet has none.
        val back = {
            if (direct) finish() else chosen = null
        }
        // Exactly one picture the device can decode gets the picture screen, all else the file list.
        val single = shared.uris.singleOrNull()
        val picture by produceState<Boolean?>(if (single == null) false else null, single) {
            if (single != null) {
                value = withContext(Dispatchers.IO) {
                    sendsAsImage(runCatching { contentResolver.getType(single) }.getOrNull()) &&
                        runCatching { decodableImage(this@ShareActivity, single) }.getOrDefault(false)
                }
            }
        }
        var sending by remember { mutableStateOf(false) }
        when (picture) {
            null -> Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background), Alignment.Center) {
                CircularProgressIndicator()
            }
            true -> {
                DarkSystemBars(true)
                MediaSendScreen(
                    uri = single!!,
                    roomName = room.name,
                    onClose = { if (!sending) back() },
                    initialCaption = shared.text,
                    onSend = { caption ->
                        if (!sending) {
                            sending = true
                            sessions.sendFiles(
                                token, listOf(org.wolkenfunk.app.media.PickedFile(single, "", -1)), caption, null,
                                onDone = { unreadable ->
                                    sending = false
                                    // „Datei konnte nicht gelesen werden“ is said; nothing is left to send.
                                    if (unreadable.isEmpty()) sent(toAccount, room) else finish()
                                },
                                account = toAccount,
                                images = true,
                            )
                        }
                    },
                )
            }
            false -> {
                DarkSystemBars(false)
                FileSendScreen(
                    uris = shared.uris,
                    onClose = back,
                    send = { files, caption, done ->
                        sessions.sendFiles(token, files, caption, null, done, account = toAccount, images = true)
                    },
                    onSent = { sent(toAccount, room) },
                    roomName = room.name,
                    initialCaption = shared.text,
                )
            }
        }
    }

    /** Text only: into the input field of the chat, which then opens; nothing is sent. */
    private fun shareText(account: String, room: RoomView, text: String) {
        sessions.shareText(account, room.token, text)
        open(account, room, "Als Entwurf in ${room.name} abgelegt")
    }

    /** Files are in the outbox: the chat opens with the pending bubbles. */
    private fun sent(account: String, room: RoomView) = open(account, room, "Gesendet an ${room.name}")

    /**
     * Closes the sharing and opens the chat in its account. If that would switch the account
     * while a call rings or runs, the app stays where it is and [locked] says what happened.
     */
    private fun open(account: String, room: RoomView, locked: String) {
        if (account != sessions.state.value.accountId && sessions.inCall()) {
            Toast.makeText(this, locked, Toast.LENGTH_LONG).show()
        } else {
            startActivity(
                Intent(this, MainActivity::class.java)
                    .setAction(Intent.ACTION_VIEW)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    .putExtra(Notifications.EXTRA_ACCOUNT, account)
                    .putExtra(Notifications.EXTRA_TOKEN, room.token),
            )
        }
        finish()
    }
}
