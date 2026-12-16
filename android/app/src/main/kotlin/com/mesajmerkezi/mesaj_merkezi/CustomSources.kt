package com.mesajmerkezi.mesaj_merkezi

import android.app.Notification
import android.content.Context
import android.content.Intent
import android.os.Process
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import org.json.JSONObject

/** Telefonun bu profilindeki, kullanıcının açıkça eklediği uygulamalar. */
object CustomSources {
    private const val PREFS = "onechat_notification_sources"
    const val PREFIX = "local:"
    const val MESSAGES = "messages"
    const val TEXT = "text"

    data class Source(val name: String, val mode: String, val since: Long, val channel: String?)

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun get(context: Context, pkg: String): Source? {
        if (pkg == context.packageName || pkg in SupportedApps.packages) return null
        val raw = prefs(context).getString(pkg, null) ?: return null
        return runCatching {
            val item = JSONObject(raw)
            val mode = item.getString("mode")
            require(mode == MESSAGES || mode == TEXT)
            Source(item.getString("name"), mode, item.getLong("since"), item.optString("channel").ifEmpty { null })
        }.getOrNull()
    }

    fun enabled(context: Context): Map<String, Source> = prefs(context).all.keys.mapNotNull { pkg ->
        get(context, pkg)?.let { pkg to it }
    }.toMap()

    // Yalnızca seçici açıldığında. Cihazdan dışarı gönderilmez.
    private fun candidates(context: Context): Map<String, String> {
        val pm = context.packageManager
        val query = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        return pm.queryIntentActivities(query, 0).map { it.activityInfo.applicationInfo }
            .distinctBy { it.packageName }
            .filter { it.packageName != context.packageName && it.packageName !in SupportedApps.packages }
            .associate { app ->
                val label = runCatching { Names.normalize(pm.getApplicationLabel(app)) }.getOrNull()
                app.packageName to (label?.take(64) ?: app.packageName)
            }
    }

    fun choices(context: Context): List<Map<String, Any?>> {
        val saved = enabled(context)
        val available = candidates(context)
        return (saved.keys + available.keys).map { pkg ->
            val source = saved[pkg]
            mapOf("package" to pkg, "name" to (available[pkg] ?: source!!.name),
                "installed" to (pkg in available), "mode" to source?.mode, "channel" to source?.channel)
        }
    }

    /** null kapatır. Uygulama artık kurulu değilse de erişimi geri almak mümkün. */
    fun set(context: Context, pkg: String, mode: String?, channel: String?): Boolean {
        if (pkg == context.packageName || pkg in SupportedApps.packages || pkg.isBlank()) return false
        if (mode == null) return prefs(context).edit().remove(pkg).commit()
        if (mode != MESSAGES && mode != TEXT) return false
        val name = candidates(context)[pkg] ?: return false
        val filter = channel?.trim()?.takeIf { it.isNotEmpty() }
        if (filter != null && (filter.length > 200 || android.os.Build.VERSION.SDK_INT < 26)) return false
        val previous = get(context, pkg)
        if (previous?.mode == mode && previous.channel == filter && previous.name == name) return true
        val value = JSONObject().put("name", name).put("mode", mode).put("channel", filter)
            .put("since", System.currentTimeMillis())
        return prefs(context).edit().putString(pkg, value.toString()).commit()
    }

    /** Özel kaynak yalnız metin verir. Bildirimin eylemleri, URI'leri ve kurallar kullanılmaz. */
    fun parse(sbn: StatusBarNotification, source: Source): CapturedConversation? {
        if (sbn.user != Process.myUserHandle() || sbn.postTime < source.since) return null
        val n = sbn.notification
        val channel = NotificationCompat.getChannelId(n)
        if (source.channel != null && source.channel != channel) return null
        val styled = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(n) != null
        val message = MessageFilter.isMessage(n.category, styled, channel)
        val allowPlain = source.mode == TEXT && (n.category == null || n.category == Notification.CATEGORY_EMAIL ||
            n.category == Notification.CATEGORY_SOCIAL || n.category == Notification.CATEGORY_MESSAGE)
        if (!message && !allowPlain) return null
        val conv = NotificationParser.parse(sbn, allowPlain = allowPlain || message) ?: return null
        val rows = conv.messages.filter { it.time >= source.since && it.mediaUri == null }
        if (rows.isEmpty()) return null
        return conv.copy(key = PREFIX + conv.key, messages = rows, replyAction = null, markReadAction = null)
    }
}
