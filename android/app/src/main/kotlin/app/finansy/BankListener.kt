package app.finansy

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.res.Resources
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.File
import java.util.UUID

/**
 * Складывает уведомления выбранных приложений в папку inbox. Разбирает их
 * само приложение; уведомления остальных приложений не читаются.
 */
class BankListener : NotificationListenerService() {
    companion object {
        /** Выбранные приложения: в памяти, чтобы не трогать диск каждый раз. */
        @Volatile
        private var apps: Set<String>? = null

        private fun prefs(c: Context) =
            c.getSharedPreferences("bank", Context.MODE_PRIVATE)

        fun apps(c: Context): Set<String> =
            apps ?: prefs(c).getStringSet("apps", emptySet())!!.toSet().also { apps = it }

        fun setApps(c: Context, list: Set<String>) {
            prefs(c).edit().putStringSet("apps", list).apply()
            apps = list
        }
    }

    /** Последний текст каждого уведомления: повторный показ не считаем. */
    private val last = LinkedHashMap<String, String>()

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName !in apps(this)) return
        val n = sbn.notification
        if (sbn.isOngoing || n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val e = n.extras
        val title = e.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = (e.getCharSequence(Notification.EXTRA_BIG_TEXT)?.takeIf { it.isNotBlank() }
            ?: e.getCharSequence(Notification.EXTRA_TEXT))?.toString().orEmpty()
        if (title.isBlank() && text.isBlank()) return
        val at = if (n.`when` > 0) n.`when` else sbn.postTime
        val seen = "$at|$title|$text"
        if (last.put(sbn.key, seen) == seen) return
        if (last.size > 50) last.remove(last.keys.first())
        save(
            JSONObject().put("title", title).put("text", text).put("at", at)
                .put("hidden", text == redacted()).put("app", sbn.packageName)
        )
    }

    /** Надпись, которой Android 15+ заменяет текст «секретных» уведомлений. */
    private fun redacted(): String? {
        val r = Resources.getSystem()
        val id = r.getIdentifier("redacted_notification_message", "string", "android")
        return if (id == 0) null else r.getString(id)
    }

    /** Готовый файл появляется сразу целиком: пишем рядом и переименовываем. */
    private fun save(j: JSONObject) {
        val dir = File(filesDir, "inbox").apply { mkdirs() }
        val name = "${System.currentTimeMillis()}-${UUID.randomUUID()}"
        val tmp = File(dir, "$name.tmp")
        tmp.writeText(j.toString())
        tmp.renameTo(File(dir, "$name.json"))
    }

    override fun onListenerDisconnected() {
        requestRebind(ComponentName(this, BankListener::class.java))
    }
}
