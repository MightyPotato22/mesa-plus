package com.mesajmerkezi.mesaj_merkezi

import android.app.Notification
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat

data class CapturedMessage(
    val sender: String?,
    val text: String,
    val time: Long,
    val outgoing: Boolean,
    /** MessagingStyle yoksa düz başlık/metinden üretildi; zaman damgası güvenilmez. */
    val fromFallback: Boolean,
    /**
     * Kaynağın verdiği kalıcı kimlik (TDLib: "tg-<sohbet>-<mesaj>"). Varsa
     * tekrar ayıklaması yalnızca buna dayanır; yoksa içerikten özet üretilir.
     */
    val id: String? = null,
    /** Bir otomatik yanıt kuralı tarafından gönderildi. */
    val auto: Boolean = false,
    /** Görsel içeriğin türü (image/webp çıkartma, image/gif, image/jpeg…). */
    val mediaMime: String? = null,
    /** Bildirimin taşıdığı içerik URI'si; kayıttan sonra uygulamaya kopyalanır. */
    val mediaUri: String? = null,
    /** photo, video, animation, sticker; bilinmiyorsa null. */
    val mediaKind: String? = null,
    /** Tam boy dosyanın kaynağı (Telegram: "tdlib-remote:<id>"); bildirimlerde yok. */
    val mediaRef: String? = null,
    /** Videonun, GIF'in ya da sesin süresi (saniye); bilinmiyorsa null. */
    val mediaDuration: Int? = null,
    /** Tam boy dosyanın boyutu (bayt); bilinmiyorsa null. */
    val mediaSize: Long? = null,
    /** Bizim gönderdiğimiz mesajın durumu (Telegram): [SendState]. */
    val sendState: Int = SendState.SENT,
    /** Gönderilemediyse sebebi. */
    val sendError: String? = null,
    // Düz bildirimlerde farklı bildirim kimliklerini birbirinden ayır.
    val notificationKey: String? = null,
    val senderIcon: androidx.core.graphics.drawable.IconCompat? = null,
    val senderThumbnail: ByteArray? = null,
)

/** Uygulamadan gönderilen mesajın durumu (yalnızca Telegram bildirir). */
object SendState {
    const val SENT = 0
    const val PENDING = 1
    const val FAILED = 2
}

data class CapturedConversation(
    val key: String,
    val packageName: String,
    val title: String,
    val isGroup: Boolean,
    val messages: List<CapturedMessage>,
    val replyAction: NotificationCompat.Action?,
    /**
     * Uygulamanın bu sohbet için yayınladığı kısayol (WhatsApp: "905…@s.whatsapp.net").
     * Kalıcıdır: bildirim gidince ya da süreç yeniden başlayınca da o sohbete
     * paylaşım (metin, fotoğraf, video, ses) yapılabilir.
     */
    val shortcutId: String? = null,
    /** Kaynak bildirimin "Okundu olarak işaretle" eylemi (Mesa'nın "Okundu"su bunu da tetikler). */
    val markReadAction: NotificationCompat.Action? = null,
)

/** Mesajlaşma uygulamalarının bildirimlerini sohbet + mesaj listesine çevirir. */
object NotificationParser {

    fun isWhatsApp(pkg: String) = pkg == "com.whatsapp" || pkg == "com.whatsapp.w4b"

    fun isMessenger(pkg: String) = pkg == "com.facebook.orca" || pkg == "com.facebook.mlite"

    fun parse(sbn: StatusBarNotification, allowPlain: Boolean = false): CapturedConversation? {
        val n = sbn.notification
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return null
        if (n.flags and Notification.FLAG_ONGOING_EVENT != 0) return null

        val extras = n.extras
        val replyAction = findReplyAction(n)
        val style = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(n)

        if (style != null && style.messages.isNotEmpty()) {
            val group = style.isGroupConversation || (isWhatsApp(sbn.packageName) &&
                NotificationCompat.getShortcutId(n)?.endsWith("@g.us") == true)
            val userName = Names.normalize(style.user.name)
            val messenger = isMessenger(sbn.packageName)
            val selfKey = style.user.key?.takeIf { it.isNotBlank() }
            fun isOwn(m: NotificationCompat.MessagingStyle.Message): Boolean {
                val person = m.person ?: return true
                val key = person.key?.takeIf { it.isNotBlank() }
                if (messenger && key != null && selfKey != null) return key == selfKey
                val name = Names.normalize(person.name)
                return name == userName || (!messenger && name == null)
            }
            val current = style.messages.mapNotNull { m ->
                val mime = m.dataMimeType?.takeIf { m.dataUri != null }
                // Çıkartma ve fotoğraflarda metin boş gelebilir; içerik türünden etiket üretilir.
                val text = m.text?.toString()?.takeIf { it.isNotBlank() }
                    ?: mime?.let(::mediaLabel)
                    ?: return@mapNotNull null
                val senderName = Names.normalize(m.person?.name)
                CapturedMessage(
                    sender = senderName,
                    senderIcon = if (group && senderName != null && !isOwn(m) &&
                        sbn.packageName in SupportedApps.packages) m.person?.icon else null,
                    text = text,
                    time = m.timestamp.takeIf { it > 0 } ?: sbn.postTime,
                    // Kullanıcının kendi mesajlarında gönderen boş ya da kullanıcının kendisidir.
                    outgoing = isOwn(m),
                    fromFallback = false,
                    mediaMime = mime,
                    mediaUri = mime?.let { m.dataUri?.toString() },
                    mediaKind = mime?.let(::mediaKind),
                )
            }
            if (current.isEmpty()) return null
            // Messenger may include our sent text only in the context of a later alert.
            // Never replay incoming history as unread messages or rule triggers.
            val history = if (messenger) style.historicMessages.takeLast(25).mapNotNull { m ->
                if (!isOwn(m) || m.timestamp <= 0 || m.dataUri != null) return@mapNotNull null
                val text = m.text?.toString()?.takeIf { it.isNotBlank() } ?: return@mapNotNull null
                if (current.any { it.outgoing && it.time == m.timestamp && it.text == text }) return@mapNotNull null
                CapturedMessage(Names.normalize(m.person?.name), text, m.timestamp, true, false)
            } else emptyList()
            val messages = history + current
            val title = Names.conversationTitle(
                conversationTitle = style.conversationTitle,
                notificationTitle = extras.getCharSequence(Notification.EXTRA_TITLE),
                isGroup = group,
                lastIncomingSender = messages.lastOrNull { !it.outgoing }?.sender,
                userName = userName,
            ) ?: return null
            return CapturedConversation(
                key = conversationKey(sbn.packageName, title),
                packageName = sbn.packageName,
                title = title,
                isGroup = group,
                messages = messages,
                replyAction = replyAction,
                shortcutId = NotificationCompat.getShortcutId(n)?.takeUnless { it.isBlank() },
                markReadAction = findMarkReadAction(n),
            )
        }

        // MessagingStyle yoksa yalnızca mesaj olduğu belli olan bildirimleri al;
        // "gönderini beğendi", "WhatsApp Web etkin" gibi bildirimler sohbet değildir.
        // Bazı WhatsApp sürümlerinde yalnızca mesaj kanalı ve düz metin var.
        val whatsapp = isWhatsApp(sbn.packageName)
        val channel = NotificationCompat.getChannelId(n)
        val channelMessage = whatsapp && MessageFilter.isMessage(n.category, false, channel)
        if (!allowPlain && !channelMessage && replyAction == null && n.category != Notification.CATEGORY_MESSAGE) return null
        val title = Names.title(extras.getCharSequence(Notification.EXTRA_TITLE)) ?: return null
        if (whatsapp && (title.equals("WhatsApp", true) || title.equals("WhatsApp Business", true))) return null
        val text = (extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.takeIf { it.isNotBlank() }
            ?: extras.getCharSequence(Notification.EXTRA_TEXT))
            ?.toString()?.takeIf { it.isNotBlank() } ?: return null
        val time = if (n.`when` > 0) n.`when` else sbn.postTime
        return CapturedConversation(
            key = conversationKey(sbn.packageName, title),
            packageName = sbn.packageName,
            title = title,
            isGroup = whatsapp && (channel?.startsWith("group_chat", ignoreCase = true) == true ||
                NotificationCompat.getShortcutId(n)?.endsWith("@g.us") == true),
            messages = listOf(CapturedMessage(title, text, time, outgoing = false, fromFallback = true, notificationKey = sbn.key)),
            replyAction = replyAction,
            shortcutId = NotificationCompat.getShortcutId(n)?.takeUnless { it.isBlank() },
            markReadAction = findMarkReadAction(n),
        )
    }

    /** "Okundu olarak işaretle": yalnızca uygulamanın böyle işaretlediği eylem (adından tahmin edilmez). */
    private fun findMarkReadAction(n: Notification): NotificationCompat.Action? =
        (0 until NotificationCompat.getActionCount(n))
            .mapNotNull { NotificationCompat.getAction(n, it) }
            .firstOrNull {
                it.actionIntent != null && it.semanticAction == NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ
            }

    /**
     * Kaynak bildirim neden kalktı: uygulama kendisi kaldırdıysa (Okundu
     * olarak işaretle, sohbetin uygulamada açılması, başka cihazda okunması)
     * ya da kullanıcı bildirime dokunduysa sohbet okunmuştur. Kullanıcının
     * kaydırıp kapatması okumak değildir; Mesa'nın kendi kaldırması da sayılmaz.
     */
    fun isReadSignal(reason: Int): Boolean = reason == REASON_APP_CANCEL ||
        reason == REASON_APP_CANCEL_ALL ||
        reason == REASON_CLICK

    // NotificationListenerService.REASON_* (Android 8+); sınama için burada da tutulur.
    const val REASON_CLICK = 1
    const val REASON_APP_CANCEL = 8
    const val REASON_APP_CANCEL_ALL = 9

    private fun conversationKey(packageName: String, title: String) = "$packageName|$title"

    fun mediaKind(mime: String): String? = when {
        mime == "image/webp" -> "sticker"
        mime.startsWith("image/") -> "photo"
        mime.startsWith("video/") -> "video"
        else -> null
    }

    /** Metni olmayan görsel mesajın etiketi. WhatsApp çıkartmaları webp'dir. */
    fun mediaLabel(mime: String): String? = when {
        mime == "image/webp" -> "Çıkartma"
        mime == "image/gif" -> "GIF"
        mime.startsWith("image/") -> "📷 Fotoğraf"
        mime.startsWith("video/") -> "🎥 Video"
        mime.startsWith("audio/") -> "🎤 Ses"
        else -> null
    }

    /** Serbest metin kabul eden ilk yanıt eylemi; "Yanıtla" anlamlı olan tercih edilir. */
    private fun findReplyAction(n: Notification): NotificationCompat.Action? {
        val actions = (0 until NotificationCompat.getActionCount(n))
            .mapNotNull { NotificationCompat.getAction(n, it) } +
            NotificationCompat.WearableExtender(n).actions
        val replyable = actions.filter { a ->
            a.actionIntent != null && a.remoteInputs?.any { it.allowFreeFormInput } == true
        }
        return replyable.firstOrNull { it.semanticAction == NotificationCompat.Action.SEMANTIC_ACTION_REPLY }
            ?: replyable.firstOrNull()
    }
}
