package com.mesajmerkezi.mesaj_merkezi

import android.app.Notification
import android.content.ComponentName
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import androidx.core.app.NotificationCompat

/**
 * Kullanıcı "Bildirim erişimi" verdiğinde sistem bu servisi bağlar; uygulama
 * arayüzü kapalıyken de mesajları yakalar.
 */
class MessageListenerService : NotificationListenerService() {

    override fun onDestroy() {
        if (instance === this) {
            instance = null
            Hub.setListenerConnected(false)
        }
        super.onDestroy()
    }

    override fun onListenerDisconnected() {
        Hub.setListenerConnected(false)
        instance = null
        // Sistem bağlantıyı kendiliğinden yeniden kurmayabiliyor.
        requestRebind(ComponentName(this, MessageListenerService::class.java))
    }

    override fun onListenerConnected() {
        Hub.setListenerConnected(true)
        instance = this
        // Süreç yeniden başladıysa sakladığımız yanıt yolları geri gelir.
        ReplyStash.restore(this)
        // Servis bağlanmadan önce gelmiş ve hâlâ duran bildirimleri de topla.
        val active = try {
            activeNotifications
        } catch (e: SecurityException) {
            null
        }
        active?.forEach { handle(it, replay = true) }
        Log.i(TAG, "Bildirim servisi bağlandı: ${Hub.replyPathCount()} sohbette yanıt yolu var")
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) = handle(sbn)

    /**
     * Kaynak bildirim kalktı. Kullanıcı WhatsApp'ın kendi "Okundu olarak
     * işaretle"sine bastıysa ya da sohbeti WhatsApp'ta açtıysa Mesa'da da
     * okundu sayılır ve Mesa'nın bildirimi kalkar (2026-11-26: üstteki
     * bildirimden okundu yapınca Mesa'da okunmamış kalıyordu).
     */
    override fun onNotificationRemoved(sbn: StatusBarNotification, rankingMap: RankingMap, reason: Int) {
        if (sbn.user != android.os.Process.myUserHandle() || !NotificationParser.isReadSignal(reason)) return
        if (sbn.packageName !in SupportedApps.packages || !AppSettings.isCaptured(this, sbn.packageName)) return
        // Telegram hesabı bağlıyken okundu bilgisi TDLib'den gelir.
        if (sbn.packageName in SupportedApps.telegramPackages && TelegramPrefs.loggedIn(this)) return
        val removed = runCatching { NotificationParser.parse(sbn) }.getOrNull() ?: return
        main.postDelayed({ markReadIfGone(removed) }, SOURCE_READ_DELAY_MS)
    }

    private fun markReadIfGone(removed: CapturedConversation) {
        val packageName = removed.packageName
        if (!AppSettings.isCaptured(this, packageName) || instance !== this) return
        val stillThere = try {
            activeNotifications.orEmpty().any { other ->
                if (other.user != android.os.Process.myUserHandle() || other.packageName != packageName) return@any false
                val parsed = runCatching { NotificationParser.parse(other) }.getOrNull() ?: return@any false
                if (removed.shortcutId != null && parsed.shortcutId != null) removed.shortcutId == parsed.shortcutId
                else removed.key == parsed.key
            }
        } catch (_: SecurityException) {
            return
        }
        if (stillThere) return
        val app = applicationContext
        Hub.io.execute {
            if (!AppSettings.isCaptured(app, packageName)) return@execute
            val store = Hub.store(app)
            val key = store.notificationKey(removed) ?: return@execute
            val unread = (store.conversation(key)?.get("unread") as Int?) ?: return@execute
            UnifiedNotifier.cancel(app, key)
            if (unread == 0) return@execute
            store.markRead(key)
            Hub.notifyChanged(key)
            Log.i(TAG, "Kaynak uygulamada okundu: $packageName (Mesa'da da okundu)")
        }
    }

    /**
     * Çubukta duran bildirimleri yeniden işler. Birleşik bildirimler açılınca
     * var olan kaynak bildirimleri hemen Mesa bildirimine dönüşsün diye.
     */
    private fun reprocessActive() {
        val active = try {
            activeNotifications
        } catch (e: SecurityException) {
            null
        }
        active?.forEach { handle(it, replay = true) }
    }

    // Ön plana dönüldüğünde yalnızca hâlâ görünen WhatsApp ve Messenger mesajlarını tara.
    // Kaynak bildirimi kaldırma, yeniden uyarma veya kural çalıştırma.
    private fun recoverMessages() {
        val active = runCatching { activeNotifications }.getOrNull() ?: return
        val candidates = active.filter {
            it.user == android.os.Process.myUserHandle() &&
                (NotificationParser.isWhatsApp(it.packageName) || NotificationParser.isMessenger(it.packageName))
        }
        if (candidates.isEmpty()) return
        Hub.io.execute {
            for (sbn in candidates) {
                if (instance !== this) return@execute
                if (!AppSettings.isCaptured(this, sbn.packageName)) continue
                val parsed = runCatching {
                    val n = sbn.notification
                    val style = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(n)
                    if (MessageFilter.isMessage(n.category, style != null, NotificationCompat.getChannelId(n))) {
                        NotificationParser.parse(sbn)
                    } else null
                }.getOrNull() ?: continue
                val store = Hub.store(this)
                val key = store.notificationKey(parsed) ?: continue
                val result = store.ingest(parsed.copy(key = key))
                var recoveredImage = false
                for ((id, message) in result.pendingMedia) {
                    if (message.mediaMime?.startsWith("image/") != true) continue
                    val path = MediaCache.copyFromNotification(this, message.mediaUri!!,
                        message.mediaMime, id, sbn.packageName) ?: continue
                    store.setMedia(id, path, message.mediaMime)
                    recoveredImage = true
                }
                if (result.added == 0 && !result.senderPhotosChanged && !recoveredImage) continue
                parsed.replyAction?.let { Hub.rememberReply(this, key, it) }
                parsed.markReadAction?.let { Hub.rememberMarkRead(key, it) }
                sbn.notification.contentIntent?.let { Hub.rememberOpen(this, key, it) }
                Hub.notifyChanged(key)
            }
        }
    }

    private fun handle(sbn: StatusBarNotification, replay: Boolean = false) {
        if (sbn.user != android.os.Process.myUserHandle() || !AppSettings.isCaptured(this, sbn.packageName)) return
        if (sbn.packageName !in SupportedApps.packages) {
            val source = CustomSources.get(this, sbn.packageName) ?: return
            Hub.io.execute {
                if (source != CustomSources.get(this, sbn.packageName) || !AppSettings.isCaptured(this, sbn.packageName)) return@execute
                val parsed = runCatching { CustomSources.parse(sbn, source) }.getOrNull() ?: return@execute
                val store = Hub.store(this)
                val key = store.notificationKey(parsed) ?: return@execute
                Maintenance.purgeIfDue(this)
                if (store.ingest(parsed.copy(key = key)).added > 0) Hub.notifyChanged(key)
            }
            return
        }
        if (sbn.packageName in SupportedApps.telegramPackages && TelegramPrefs.loggedIn(this)) return
        // Beğeni, takip, arama vb. Sohbetler'e girmez; kaynak bildirimi de olduğu gibi kalır.
        val n = sbn.notification
        val hasStyle = runCatching { NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(n) != null }.getOrNull() ?: return
        val isMessage = MessageFilter.isMessage(n.category, hasStyle, NotificationCompat.getChannelId(n))
        val unified = AppSettings.unifiedNotifications(this)
        // Birleşik bildirimlerde kaynak uygulamanın "3 sohbetten 5 mesaj" özeti de kalkar.
        if (unified && n.flags and Notification.FLAG_GROUP_SUMMARY != 0 &&
            AppSettings.isCaptured(this, sbn.packageName)
        ) {
            if (isMessage && !AppSettings.keepsSource(this, sbn.packageName)) cancelNotification(sbn.key)
            return
        }
        if (!isMessage) {
            if (Diagnostics.enabled) Log.d(TAG, "Mesaj değil, atlandı: ${sbn.packageName} kanal=${NotificationCompat.getChannelId(n)}")
            return
        }
        val parsed = try {
            NotificationParser.parse(sbn)
        } catch (e: RuntimeException) {
            // Uygulamaların bildirim biçimi habersiz değişebilir; tek bir bozuk
            // bildirim servisi düşürmemeli.
            Log.w(TAG, "Bildirim ayrıştırılamadı: ${sbn.packageName}", e)
            null
        }
        if (Diagnostics.enabled) diagnose(sbn, supported = true, parsed = parsed)
        if (parsed == null) return
        Hub.io.execute {
            if (!AppSettings.isCaptured(this, sbn.packageName)) return@execute
            Maintenance.purgeIfDue(this)
            Maintenance.cleanCachesIfDue(this)
            val store = Hub.store(this)
            val key = store.notificationKey(parsed) ?: return@execute
            val conversation = parsed.copy(key = key)
            val result = store.ingest(conversation)
            try {
                conversation.replyAction?.let { Hub.rememberReply(this, key, it) }
                conversation.markReadAction?.let { Hub.rememberMarkRead(key, it) }
                sbn.notification.contentIntent?.let { Hub.rememberOpen(this, key, it) }
                val style = NotificationCompat.MessagingStyle.extractMessagingStyleFromNotification(n)
                for ((messageId, message) in result.pendingMedia) {
                    val path = MediaCache.copyFromNotification(
                        this,
                        message.mediaUri!!,
                        message.mediaMime,
                        messageId,
                        source = sbn.packageName,
                    )
                    if (path != null) store.setMedia(messageId, path, message.mediaMime)
                }
                AvatarCache.saveFromNotification(this, conversation.key, sbn.notification, style.takeUnless { conversation.isGroup })
                    ?.let { store.setAvatar(conversation.key, it) }
                var fired = emptySet<RuleAction>()
                if (!replay && result.newIncoming.isNotEmpty()) {
                    fired = try {
                        RuleRunner.run(this, store, conversation, result.newIncoming)
                    } catch (e: RuntimeException) {
                        Log.w(TAG, "Kurallar uygulanamadı: ${conversation.packageName}", e)
                        emptySet()
                    }
                }
                // Kaynak bildirim, içindeki görseller kopyalandıktan sonra kaldırılır
                // (bildirim kalkınca görsel URI'sine erişim de biter).
                if (unified) {
                    // Kullanıcı istediyse kaynak bildirim kalır (yanıt yolu yeniden
                    // başlayınca geri alınsın); sessize alınan sohbette yine kalkar.
                    val keepSource = AppSettings.keepsSource(this, sbn.packageName) && RuleAction.MUTE !in fired
                    if (keepSource) {
                        Log.i(TAG, "Birleşik: ${sbn.packageName} bildirimi korundu")
                    } else {
                        cancelNotification(sbn.key)
                        Log.i(TAG, "Birleşik: ${sbn.packageName} bildirimi kaldırıldı")
                    }
                    // Sessize alınan ya da zaten okunmuş sohbet bildirim göstermez.
                    val unread = (store.conversation(conversation.key)?.get("unread") as Int?) ?: 0
                    if (RuleAction.MUTE !in fired && unread > 0) {
                        UnifiedNotifier.show(
                            this,
                            conversation.key,
                            // Kaynak bildirim zaten çaldı; ikinci kez çalmasın.
                            alert = !replay && result.newIncoming.isNotEmpty() && !keepSource,
                            important = RuleAction.IMPORTANT in fired,
                        )
                    }
                }
            } finally {
                // Medya veya bildirim işlemi başarısız olsa bile kayıt arayüze ulaşır.
                if (result.added > 0 || result.senderPhotosChanged || conversation.replyAction != null) {
                    Hub.notifyChanged(conversation.key)
                }
            }
        }
    }

    private fun diagnose(sbn: StatusBarNotification, supported: Boolean, parsed: CapturedConversation?) {
        try {
            Diagnostics.log(this, sbn, supported, parsed)
        } catch (e: RuntimeException) {
            Log.w(TAG, "Tanılama yazılamadı: ${sbn.packageName}", e)
        }
    }

    private val main = android.os.Handler(android.os.Looper.getMainLooper())

    companion object {
        private const val TAG = "MesajMerkezi"

        /** Kaynak bildirim kalktıktan sonra yenisinin gelip gelmediğine bakılan süre. */
        private const val SOURCE_READ_DELAY_MS = 1_500L

        @Volatile
        private var instance: MessageListenerService? = null

        /** Servis bağlıysa çubuktaki bildirimleri yeniden işler. */
        fun recoverVisibleMessages() {
            instance?.recoverMessages()
        }

        fun reprocessActiveNotifications() {
            instance?.reprocessActive()
        }
    }
}
