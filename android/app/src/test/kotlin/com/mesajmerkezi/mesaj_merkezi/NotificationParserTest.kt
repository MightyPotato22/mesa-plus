package com.mesajmerkezi.mesaj_merkezi

import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Process
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

/** Mesajlaşma uygulamalarının bildirim biçimleri (Robolectric, gerçek Notification). */
@RunWith(RobolectricTestRunner::class)
class NotificationParserTest {
    @Test
    fun whatsappPlainChatChannelWithNoCategoryOrReply() {
        val builder = NotificationCompat.Builder(context, "group_chat_whatsapp_4")
            .setSmallIcon(android.R.drawable.sym_def_app_icon)
            .setContentTitle("Friends").setContentText("Dinner?")
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            val parsed = NotificationParser.parse(sbn(builder.build(), pkg))!!
            assertTrue(parsed.isGroup)
            assertEquals("Dinner?", parsed.messages.single().text)
        }
        assertNull(NotificationParser.parse(sbn(builder.build(), "com.instagram.android")))
        assertNull(NotificationParser.parse(sbn(builder.setCategory(Notification.CATEGORY_CALL).build())))
        assertNull(NotificationParser.parse(sbn(builder.setCategory(null).setContentTitle("WhatsApp").build())))
    }

    @Test
    fun missingMessageTimeUsesStablePostTime() {
        val n = builder().setStyle(NotificationCompat.MessagingStyle(me)
            .addMessage("Hello", 0L, ayse)).build()
        assertEquals(t0, NotificationParser.parse(sbn(n))!!.messages.single().time)
    }


    @Test
    fun groupIconsStayWithTheirMessageAndNeverBecomeTheGroupPhoto() {
        val bitmap = android.graphics.Bitmap.createBitmap(48, 48, android.graphics.Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(android.graphics.Color.CYAN)
        val icon = androidx.core.graphics.drawable.IconCompat.createWithBitmap(bitmap)
        val sender = Person.Builder().setName("Nora").setIcon(icon).build()
        val style = NotificationCompat.MessagingStyle(me).setGroupConversation(true)
            .setConversationTitle("Dinner").addMessage("Hi", t0, sender)
            .addMessage("Hi again", t0 + 1, Person.Builder().setName("Nora").build())
        val n = builder().setStyle(style).build()
        val group = NotificationParser.parse(sbn(n))!!
        assertNotNull(group.messages.first().senderIcon)
        assertNull(group.messages.last().senderIcon)
        assertNull(AvatarCache.saveFromNotification(context, group.key, n, style))
        val store = MessageStore(context)
        try {
            val result = store.ingest(group)
            assertTrue(result.senderPhotosChanged)
            assertEquals(2, result.added)
            val rows = store.messages(group.key)
            val path = java.io.File(rows.first()["senderAvatarPath"] as String)
            assertTrue(path.isFile)
            assertNull(rows.last()["senderAvatarPath"])
            assertFalse(store.ingest(group).senderPhotosChanged)
            assertEquals(2, store.messages(group.key).size)
            store.deleteConversation(group.key)
            assertFalse(path.exists())
        } finally {
            store.close()
            context.deleteDatabase("mesajlar.db")
        }
    }

    @Test
    fun senderPhotoRejectsPrivateUriAndInvalidId() {
        val cache = SenderPhotos(context)
        val icon = androidx.core.graphics.drawable.IconCompat.createWithContentUri("file:///private")
        val item = CapturedMessage("Ada", "Hi", t0, false, false, senderIcon = icon)
        assertFalse(cache.save("../outside", item, "com.whatsapp"))
        assertFalse(cache.save("safe", item, "com.whatsapp"))
        assertNull(cache.path("safe"))
    }

    @Test
    fun messengerRecoversOnlySentTextFromHistoryOnce() {
        val style = NotificationCompat.MessagingStyle(me)
            .addHistoricMessage(NotificationCompat.MessagingStyle.Message("past incoming", t0, ayse))
            .addHistoricMessage(NotificationCompat.MessagingStyle.Message("my reply", t0 + 1, me))
            .addHistoricMessage(NotificationCompat.MessagingStyle.Message("overlap", t0 + 2, me))
            .addMessage("overlap", t0 + 2, me)
            .addMessage("current", t0 + 3, ayse)
        val note = builder().setStyle(style).build()
        val conv = NotificationParser.parse(sbn(note, "com.facebook.orca"))!!
        assertEquals(listOf("my reply", "overlap", "current"), conv.messages.map { it.text })
        assertEquals(2, NotificationParser.parse(sbn(note))!!.messages.size)
        val store = MessageStore(context)
        try {
            assertEquals(listOf("current"), store.ingest(conv).newIncoming.map { it.text })
            assertEquals(0, store.ingest(conv).added)
            assertEquals(3, store.messages(conv.key).size)
        } finally {
            store.close()
            context.deleteDatabase("mesajlar.db")
        }
    }

    @Test
    fun messengerUsesPersonKeysBeforeDisplayNames() {
        fun person(key: String, name: String) = Person.Builder().setKey(key).setName(name).build()
        val style = NotificationCompat.MessagingStyle(person("1", "Sam"))
            .addMessage("mine", t0, person("1", "You"))
            .addMessage("theirs", t0 + 1, person("2", "Sam"))
        val conv = NotificationParser.parse(sbn(builder().setStyle(style).build(), "com.facebook.orca"))!!
        assertEquals(listOf(true, false), conv.messages.map { it.outgoing })
    }

    private val context: Context = ApplicationProvider.getApplicationContext()
    private val t0 = 1_791_700_000_000L

    private fun builder() = NotificationCompat.Builder(context, "mesajlar").setSmallIcon(android.R.drawable.sym_def_app_icon)

    @Suppress("DEPRECATION")
    private fun sbn(n: Notification, pkg: String = "com.whatsapp") =
        StatusBarNotification(pkg, pkg, 1, "etiket", 0, 0, 0, n, Process.myUserHandle(), t0)

    private fun replyAction(): NotificationCompat.Action {
        val intent = PendingIntent.getBroadcast(context, 0, Intent("yanit"), PendingIntent.FLAG_MUTABLE)
        return NotificationCompat.Action.Builder(0, "Yanıtla", intent)
            .addRemoteInput(RemoteInput.Builder("text").setLabel("Yanıtla").build())
            .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
            .build()
    }

    private val me = Person.Builder().setName("Siz").build()
    private val ayse = Person.Builder().setName("Ayşe").build()

    @Test
    fun `whatsapp birebir sohbet, gelen ve giden ayrilir`() {
        val n = builder()
            .setContentTitle("Ayşe")
            .setStyle(
                NotificationCompat.MessagingStyle(me)
                    .addMessage("Selam", t0, ayse)
                    .addMessage("Merhaba", t0 + 1000, null as Person?)
            )
            .addAction(replyAction())
            .build()
        val c = NotificationParser.parse(sbn(n))!!
        assertEquals("com.whatsapp|Ayşe", c.key)
        assertEquals("Ayşe", c.title)
        assertFalse(c.isGroup)
        assertEquals(listOf(false, true), c.messages.map { it.outgoing })
        assertEquals("Ayşe", c.messages[0].sender)
        assertNotNull(c.replyAction)
    }

    @Test
    fun `okundu olarak isaretle eylemi yalnizca isaretliyse alinir`() {
        val read = PendingIntent.getBroadcast(context, 1, Intent("okundu"), PendingIntent.FLAG_IMMUTABLE)
        fun conversation(semantic: Int) = NotificationParser.parse(
            sbn(
                builder()
                    .setStyle(NotificationCompat.MessagingStyle(me).addMessage("Selam", t0, ayse))
                    .addAction(replyAction())
                    .addAction(
                        NotificationCompat.Action.Builder(0, "Okundu olarak işaretle", read)
                            .setSemanticAction(semantic)
                            .build(),
                    )
                    .build(),
            ),
        )!!
        assertEquals(read, conversation(NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ).markReadAction?.actionIntent)
        // Adına bakılarak tahmin edilmez: işaretsiz eylem alınmaz.
        assertNull(conversation(NotificationCompat.Action.SEMANTIC_ACTION_NONE).markReadAction)
    }

    @Test
    fun `kaynak bildirim okunarak mi kalkti`() {
        assertTrue(NotificationParser.isReadSignal(NotificationParser.REASON_APP_CANCEL))
        assertTrue(NotificationParser.isReadSignal(NotificationParser.REASON_APP_CANCEL_ALL))
        assertTrue(NotificationParser.isReadSignal(NotificationParser.REASON_CLICK))
        // Kullanıcı kaydırıp kapattı (2) ya da Mesa kendisi kaldırdı (10): okunmuş sayılmaz.
        assertFalse(NotificationParser.isReadSignal(2))
        assertFalse(NotificationParser.isReadSignal(10))
    }

    @Test
    fun `grup sohbeti grup adiyla kaydedilir`() {
        val n = builder()
            .setStyle(
                NotificationCompat.MessagingStyle(me)
                    .setConversationTitle("Aile")
                    .setGroupConversation(true)
                    .addMessage("Akşam yemeği 8'de", t0, ayse)
            )
            .build()
        val c = NotificationParser.parse(sbn(n))!!
        assertEquals("Aile", c.title)
        assertTrue(c.isGroup)
        assertEquals("Ayşe", c.messages.single().sender)
    }

    @Test
    fun `metinsiz fotograf etiketlenir ve gorseli alinir`() {
        val message = NotificationCompat.MessagingStyle.Message("", t0, ayse)
            .setData("image/jpeg", Uri.parse("content://com.whatsapp/resim/1"))
        val n = builder()
            .setContentTitle("Ayşe")
            .setStyle(NotificationCompat.MessagingStyle(me).addMessage(message))
            .build()
        val m = NotificationParser.parse(sbn(n))!!.messages.single()
        assertEquals("📷 Fotoğraf", m.text)
        assertEquals("photo", m.mediaKind)
        assertEquals("content://com.whatsapp/resim/1", m.mediaUri)
    }

    @Test
    fun `ozet bildirimi sohbet sayilmaz`() {
        val n = builder()
            .setContentTitle("WhatsApp")
            .setContentText("3 sohbetten 5 mesaj")
            .setGroup("mesajlar")
            .setGroupSummary(true)
            .build()
        assertNull(NotificationParser.parse(sbn(n)))
    }

    @Test
    fun `mesaj bicimi olmayan ama mesaj olan bildirim yedek yoldan alinir`() {
        val n = builder()
            .setContentTitle("Mehmet")
            .setContentText("Yarın görüşürüz")
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .build()
        val c = NotificationParser.parse(sbn(n, "com.viber.voip"))!!
        assertEquals("com.viber.voip|Mehmet", c.key)
        assertTrue(c.messages.single().fromFallback)
        assertEquals("Yarın görüşürüz", c.messages.single().text)
    }

    @Test
    fun `begeni gibi mesaj olmayan bildirim alinmaz`() {
        val n = builder()
            .setContentTitle("Instagram")
            .setContentText("ayse.k gönderini beğendi")
            .build()
        assertNull(NotificationParser.parse(sbn(n, "com.instagram.android")))
    }

    @Test
    fun `adlardaki gorunmez yon isareti anahtari bolmez`() {
        val n = builder()
            .setContentTitle("‎Ayşe")
            .setStyle(
                NotificationCompat.MessagingStyle(me)
                    .addMessage("Selam", t0, Person.Builder().setName("‎Ayşe").build())
            )
            .build()
        assertEquals("com.whatsapp|Ayşe", NotificationParser.parse(sbn(n))!!.key)
    }

    @Test
    fun customSourceRequiresConsentAndRespectsFilterAndTime() {
        val pkg = "example.olx"
        val source = CustomSources.Source("OLX", "messages", t0 - 1, "mesajlar")
        val alert = sbn(builder().setContentTitle("Bike").setContentText("Available?")
            .setWhen(t0).setCategory(Notification.CATEGORY_MESSAGE).addAction(replyAction()).build(), pkg)
        assertNull(CustomSources.get(context, pkg))
        assertFalse(CustomSources.set(context, "com.whatsapp", "text", null))
        assertFalse(CustomSources.set(context, pkg, "unknown", null))
        assertNull(CustomSources.parse(alert, source.copy(channel = "different")))
        assertNull(CustomSources.parse(alert, source.copy(since = t0 + 1)))
        val conv = CustomSources.parse(alert, source)!!
        assertTrue(conv.key.startsWith("local:"))
        assertEquals("Available?", conv.messages.single().text)
        assertNull(conv.replyAction)
        assertNull(conv.markReadAction)
    }

    @Test
    fun optionalPlainTextSkipsSummaryAndPromo() {
        val source = CustomSources.Source("OLX", "messages", t0 - 1, null)
        fun plain(category: String? = null, summary: Boolean = false) =
            sbn(builder().setContentTitle("Bike").setContentText("Available?").setWhen(t0)
                .setCategory(category).setGroup("items").setGroupSummary(summary).build(), "example.olx")
        assertNull(CustomSources.parse(plain(), source))
        val broad = source.copy(mode = "text")
        assertEquals("Available?", CustomSources.parse(plain(), broad)!!.messages.single().text)
        assertNull(CustomSources.parse(plain(Notification.CATEGORY_PROMO), broad))
        assertNull(CustomSources.parse(plain(summary = true), broad))
    }
}
