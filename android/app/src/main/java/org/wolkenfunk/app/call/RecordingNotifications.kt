package org.wolkenfunk.app.call

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import org.wolkenfunk.app.Notifications
import org.wolkenfunk.app.R
import uniffi.talk_ffi.RecordingNotice

/**
 * „Aufnahme bereit“ (docs/calls.md „Nach dem Anruf“, docs/notifications.md „Nach einer
 * Aufnahme“): one quiet entry per chat in the channel „Aufnahmen“. It comes with the push
 * and, while the app runs, with the core's list; the next one replaces it. Once nothing of
 * the chat waits any more, it goes.
 */
object RecordingNotifications {
    private const val CHANNEL = "recordings"
    /** One id for all; account and chat go into the tag. */
    private const val ID = 3000
    /** Tag `recording:<account>|<token>`: tokens of different servers overlap. */
    private const val TAG_PREFIX = "recording:"
    /** The server's notification behind an entry that came by push, for „handled elsewhere“. */
    private const val EXTRA_NID = "org.wolkenfunk.app.RECORDING_NID"

    fun createChannel(context: Context) {
        context.getSystemService(NotificationManager::class.java)?.createNotificationChannel(
            NotificationChannel(CHANNEL, "Aufnahmen", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Aufnahmen, Transkripte und Zusammenfassungen von Anrufen"
            },
        )
    }

    /** In the chat list and in the notification: „Aufnahme bereit“, or what failed when nothing is there. */
    fun title(n: RecordingNotice): String = if (n.canShare) READY else n.failure.ifEmpty { READY }

    /**
     * The full current list: announces the chats of the notices in [fresh] (new since the
     * core's first list after start, which is the baseline and never announced) and withdraws
     * the entries of chats where nothing waits any more (handled here or elsewhere).
     */
    fun update(context: Context, account: String, label: String?, items: List<RecordingNotice>, fresh: Set<Long>) {
        val waiting = items.map { it.token }.toSet()
        // Only this account's entries: the others' lists are not known here.
        cancelWhere(context, account) { token, _ -> token !in waiting }
        // One per chat: the newest of the new ones speaks for it.
        for (n in items.filter { it.id in fresh }.sortedBy { it.timestamp }.associateBy { it.token }.values) {
            post(context, account, label, n.token, title(n), n.roomName, n.timestamp * 1000, 0)
        }
    }

    /** A push of the kind „Recording“, shown without the network. [nid]: the server's notification. */
    fun showPushed(context: Context, account: String, label: String?, token: String, roomName: String, nid: Long) =
        post(context, account, label, token, READY, roomName, System.currentTimeMillis(), nid)

    /** Handled on another device: the server took these notifications back. */
    fun removeIds(context: Context, account: String, ids: Collection<Long>) =
        cancelWhere(context, account) { _, nid -> nid != 0L && nid in ids }

    fun clear(context: Context, account: String) = cancelWhere(context, account) { _, _ -> true }

    private fun tag(account: String, token: String) = TAG_PREFIX + Notifications.chatKey(account, token)

    private fun cancelWhere(context: Context, account: String, predicate: (token: String, nid: Long) -> Boolean) {
        val nm = context.getSystemService(NotificationManager::class.java) ?: return
        val prefix = tag(account, "")
        for (sbn in runCatching { nm.activeNotifications }.getOrDefault(emptyArray())) {
            val token = sbn.tag?.takeIf { sbn.id == ID && it.startsWith(prefix) }?.removePrefix(prefix) ?: continue
            if (predicate(token, sbn.notification.extras.getLong(EXTRA_NID))) nm.cancel(sbn.tag, ID)
        }
    }

    @SuppressLint("MissingPermission") // checked by allowed()
    private fun post(context: Context, account: String, label: String?, token: String, title: String, roomName: String, whenMs: Long, nid: Long) {
        if (!allowed(context)) return
        val n = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_wolkenfunk)
            .setColor(Notifications.ACCENT)
            .setContentTitle(title)
            .setContentText(roomName.ifEmpty { null })
            .setSubText(label)
            .setWhen(whenMs)
            .setShowWhen(true)
            .setSilent(true)
            .setAutoCancel(true)
            .addExtras(android.os.Bundle().apply { putLong(EXTRA_NID, nid) })
            .setContentIntent(Notifications.openChat(context, account, token, tag(account, token).hashCode()))
            .build()
        runCatching { NotificationManagerCompat.from(context).notify(tag(account, token), ID, n) }
    }

    private fun allowed(context: Context) = Build.VERSION.SDK_INT < 33 ||
        ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private const val READY = "Aufnahme bereit"
}
