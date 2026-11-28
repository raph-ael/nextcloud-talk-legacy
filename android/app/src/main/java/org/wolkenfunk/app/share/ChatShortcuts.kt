package org.wolkenfunk.app.share

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.util.Log
import androidx.compose.ui.graphics.toArgb
import androidx.core.app.Person
import androidx.core.content.LocusIdCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.wolkenfunk.app.MainActivity
import org.wolkenfunk.app.Notifications
import org.wolkenfunk.app.TalkApplication
import org.wolkenfunk.app.ui.accentById
import org.wolkenfunk.app.ui.colorFor
import org.wolkenfunk.app.ui.initials
import uniffi.talk_ffi.RoomView
import java.security.MessageDigest
import kotlin.math.max
import kotlin.math.roundToInt

/** A chat as a share target: [activity] is its latest activity in unix seconds, own sends included. */
class ShareTarget(val account: String, val room: RoomView, val activity: Long) {
    /** `<Konto>|<Token>`, as for the notifications. */
    val id: String get() = Notifications.chatKey(account, room.token)
}

/**
 * Hands the system the chats with the latest activity (docs/sharing.md „Chats im Teilen-Menü“)
 * as dynamic, long-lived shortcuts: they are the direct targets of the share sheet and the
 * shortcuts at the app icon. Names and pictures go to the device's system, to no server.
 *
 * The system limits how often an app may set its shortcuts, in the background strictly. So
 * updates are collected for a moment, and only a list that differs from the one published
 * last is set (choice, order, a name, a picture); what was published survives the process.
 */
class ChatShortcuts(
    private val context: Context,
    private val scope: CoroutineScope,
    /** The chat's picture; `null`: none, draw the initials (or the notes sign). */
    private val avatar: suspend (account: String, room: RoomView, dark: Boolean) -> Bitmap?,
) {
    private val prefs = context.getSharedPreferences("share", Context.MODE_PRIVATE)
    private val limit = minOf(runCatching { ShortcutManagerCompat.getMaxShortcutCountPerActivity(context) }.getOrDefault(MAX), MAX)
    private var job: Job? = null
    private var wanted: List<ShareTarget> = emptyList()
    private var alive: Set<String> = emptySet()
    /** An update arrived that no run has taken yet. */
    private var dirty = false
    /** Hash of what was published last, before pictures; kept over restarts unless a picture was missing. */
    private var seen: String? = prefs.getString(KEY_SEEN, null)
    private var missing = false
    private var missingTriedAt = 0L

    /**
     * [targets]: every chat one can share into, newest activity first; the first ten are
     * published. [existing]: the ids of all chats there are, so a shortcut pinned to the home
     * screen only goes dead when its chat or account is gone. [now]: without the pause
     * (signing out). Main thread.
     */
    fun update(targets: List<ShareTarget>, existing: Set<String>, now: Boolean = false) {
        wanted = targets.take(limit)
        alive = existing
        dirty = true
        if (now) {
            job?.cancel()
            job = null
        }
        if (job?.isActive == true) return
        job = scope.launch {
            var pause = !now
            while (dirty) {
                if (pause) delay(PAUSE_MS)
                pause = true
                // Whatever arrived during the pause is in `wanted` by now.
                dirty = false
                runCatching { publish(wanted, alive) }.onFailure {
                    if (it is kotlinx.coroutines.CancellationException) throw it
                    Log.w(TAG, "shortcuts not updated", it)
                }
            }
        }
    }

    private suspend fun publish(targets: List<ShareTarget>, existing: Set<String>) {
        val dark = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        val accent = accentById((context.applicationContext as? TalkApplication)?.appearance?.state?.value?.accent)
            .let { if (dark) it.dark else it.light }.accent.toArgb()
        val before = sha256(
            targets.joinToString("\u0001") { t ->
                listOf(t.id, t.room.name, t.room.avatarVersion, t.room.roomType.toString()).joinToString("\u0000")
            } + "\u0001$dark\u0001$accent\u0001$LOOK",
        )
        val nowMs = System.currentTimeMillis()
        // Nothing new, and no picture to try again (a failed download, at most every few minutes).
        if (before == seen && !(missing && nowMs - missingTriedAt > RETRY_PICTURE_MS)) return

        missingTriedAt = nowMs
        val pictures = targets.map { t -> runCatching { avatar(t.account, t.room, dark) }.getOrNull() }
        val signature = sha256(before + pictures.joinToString("") { if (it == null) "0" else "1" })
        val infos = withContext(Dispatchers.Default) {
            targets.mapIndexed { rank, t -> info(t, rank, pictures[rank], accent) }
        }
        val done = withContext(Dispatchers.IO) {
            val ids = targets.mapTo(HashSet()) { it.id }
            // What the system still holds from before (also from an earlier run of the app).
            val held = runCatching {
                ShortcutManagerCompat.getShortcuts(context, ShortcutManagerCompat.FLAG_MATCH_DYNAMIC or ShortcutManagerCompat.FLAG_MATCH_CACHED)
            }.getOrDefault(emptyList()).map { it.id }
            val stale = held.filter { it !in ids }
            if (signature == prefs.getString(KEY_PUBLISHED, null) && stale.isEmpty() && held.size == ids.size) return@withContext true
            // Refused (too many updates in the background): the next change or the next time in front tries again.
            if (!ShortcutManagerCompat.setDynamicShortcuts(context, infos)) return@withContext false
            if (stale.isNotEmpty()) ShortcutManagerCompat.removeLongLivedShortcuts(context, stale)
            // Left, deleted or signed out: a shortcut pinned to the home screen says so when tapped.
            val gone = stale.filter { it !in existing }
            if (gone.isNotEmpty()) ShortcutManagerCompat.disableShortcuts(context, gone, "Diesen Chat gibt es nicht mehr")
            prefs.edit().putString(KEY_PUBLISHED, signature).apply()
            true
        }
        if (!done) return
        seen = before
        missing = targets.indices.any { pictures[it] == null && targets[it].room.roomType.toInt() != NOTES }
        // With a picture missing the next start looks again.
        prefs.edit().putString(KEY_SEEN, if (missing) null else before).apply()
    }

    private fun info(t: ShareTarget, rank: Int, picture: Bitmap?, accent: Int): ShortcutInfoCompat {
        val name = t.room.name.ifBlank { "Chat" }
        val icon = IconCompat.createWithAdaptiveBitmap(draw(name, picture, t.room.roomType.toInt() == NOTES, accent))
        // A tap opens the chat in its account, like a tap on a notification (MainActivity.openFromIntent).
        val open = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .putExtra(Notifications.EXTRA_ACCOUNT, t.account)
            .putExtra(Notifications.EXTRA_TOKEN, t.room.token)
        return ShortcutInfoCompat.Builder(context, t.id)
            .setShortLabel(name)
            .setLongLabel(name)
            .setIcon(icon)
            .setIntent(open)
            .setActivity(ComponentName(context, MainActivity::class.java))
            .setCategories(setOf(CATEGORY))
            .setLongLived(true)
            .setRank(rank)
            .setLocusId(LocusIdCompat(t.id))
            .setPerson(Person.Builder().setName(name).setKey(t.id).setIcon(icon).build())
            .build()
    }

    /**
     * The avatar as an adaptive icon. The area is 108 dp; launchers show the inner 72 dp at most
     * and cut their own shape out of it: a circle on most devices, a rounded square on others.
     * So the picture fills exactly those 72 dp and the colour reaches to the edge. A circle drawn
     * into it would stand on black corners wherever the shape is not a circle.
     */
    private fun draw(name: String, picture: Bitmap?, notes: Boolean, accent: Int): Bitmap {
        val size = (108 * context.resources.displayMetrics.density).roundToInt().coerceIn(108, 432)
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val c = size / 2f
        val d = size * 72f / 108f
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        when {
            picture != null -> {
                val soft = if (picture.config == Bitmap.Config.HARDWARE) picture.copy(Bitmap.Config.ARGB_8888, false) else picture
                val edge = max(1, minOf(soft.width, soft.height))
                /** The picture's middle square, [side] px wide, in the middle of the icon. */
                fun square(side: Float) {
                    val scale = side / edge
                    val m = Matrix().apply {
                        setScale(scale, scale)
                        postTranslate(c - soft.width * scale / 2f, c - soft.height * scale / 2f)
                    }
                    canvas.save()
                    canvas.clipRect(c - side / 2f, c - side / 2f, c + side / 2f, c + side / 2f)
                    canvas.drawBitmap(soft, m, paint)
                    canvas.restore()
                }
                // Behind it the same picture larger: the rim only shows while a launcher moves the icon.
                square(size.toFloat())
                square(d)
            }
            notes -> {
                // „Notizen an mich“ as in the app (ui/Avatar.kt): a sheet with three lines, white on the accent colour.
                canvas.drawColor(accent)
                val u = d / 48f
                val o = c - d / 4f
                val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = android.graphics.Color.WHITE
                    style = Paint.Style.STROKE
                    strokeWidth = 1.8f * u
                    strokeCap = Paint.Cap.ROUND
                }
                canvas.drawRoundRect(RectF(o + 5f * u, o + 3.5f * u, o + 19f * u, o + 20.5f * u), 2.5f * u, 2.5f * u, line)
                for ((y, end) in listOf(8.5f to 15.5f, 12f to 15.5f, 15.5f to 12.5f)) {
                    canvas.drawLine(o + 8.5f * u, o + y * u, o + end * u, o + y * u, line)
                }
            }
            else -> {
                canvas.drawColor(colorFor(name).toArgb())
                val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = android.graphics.Color.WHITE
                    textAlign = Paint.Align.CENTER
                    textSize = d * 0.38f
                    typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
                }
                canvas.drawText(initials(name), c, c - (text.ascent() + text.descent()) / 2f, text)
            }
        }
        return out
    }

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }

    companion object {
        /** Category of the `share-target` in `res/xml/shortcuts.xml`. */
        const val CATEGORY = "org.wolkenfunk.app.category.SHARE_TARGET"
        private const val MAX = 10
        /** Counts changes in how the icons are drawn: a new look is published once. */
        private const val LOOK = 2
        private const val NOTES = 6
        private const val PAUSE_MS = 2_000L
        private const val RETRY_PICTURE_MS = 5 * 60_000L
        private const val KEY_PUBLISHED = "shortcuts"
        private const val KEY_SEEN = "shortcuts_seen"
        private const val TAG = "TalkShare"
    }
}
