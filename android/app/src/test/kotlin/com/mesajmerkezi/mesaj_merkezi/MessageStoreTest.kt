package com.mesajmerkezi.mesaj_merkezi

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import java.io.File

/** Mesaj deposunun asıl kuralları, gerçek SQLite ile (Robolectric). */
@RunWith(RobolectricTestRunner::class)
class MessageStoreTest {

    private lateinit var context: Context
    private lateinit var store: MessageStore

    private val wa = "com.whatsapp"
    private val ayseKey = "$wa|Ayşe"
    private val t0 = 1_791_700_000_000L

    @Before
    fun setUp() {
        context = ApplicationProvider.getApplicationContext()
        store = MessageStore(context)
    }

    @After
    fun tearDown() {
        store.close()
        context.deleteDatabase("mesajlar.db")
    }

    private fun msg(
        text: String,
        time: Long,
        sender: String? = "Ayşe",
        outgoing: Boolean = false,
        id: String? = null,
        mediaUri: String? = null,
    ) = CapturedMessage(
        sender = sender,
        text = text,
        time = time,
        outgoing = outgoing,
        fromFallback = false,
        id = id,
        mediaMime = mediaUri?.let { "image/jpeg" },
        mediaUri = mediaUri,
        mediaKind = mediaUri?.let { "photo" },
    )

    private fun conv(vararg messages: CapturedMessage, key: String = ayseKey, title: String = "Ayşe", pkg: String = wa) =
        CapturedConversation(key, pkg, title, isGroup = false, messages = messages.toList(), replyAction = null)

    private fun texts(key: String = ayseKey) = store.messages(key).map { it["text"] }

    private fun unread(key: String = ayseKey) =
        store.conversations().first { it["key"] == key }["unread"] as Int

    @Test
    fun `waiting follows a merged person across replies and dismissals`() {
        val other = "com.facebook.orca|A"
        fun incoming(time: Long) = store.ingest(conv(msg("hello $time", time), key = other, pkg = "com.facebook.orca"))
        store.ingest(conv(msg("hi", t0)))
        incoming(t0 + 1)
        store.mergePeople(listOf(ayseKey, other), "Alex")
        fun waiting() = store.waiting(t0 + 100)
        assertEquals(other, waiting().single()["key"])
        assertEquals("Alex", waiting().single()["title"])
        store.dismissWaiting(other)
        assertTrue(waiting().isEmpty())
        incoming(t0 + 2)
        assertEquals(other, waiting().single()["key"])
        store.ingest(conv(msg("done", t0 + 3, outgoing = true)))
        assertTrue(waiting().isEmpty())
    }

    @Test
    fun `ayni bildirim yeniden gelince mesaj ikinci kez yazilmaz`() {
        val first = store.ingest(conv(msg("Selam", t0)))
        val again = store.ingest(conv(msg("Selam", t0)))
        assertEquals(1, first.newIncoming.size)
        assertEquals(0, again.added)
        assertEquals(listOf("Selam"), texts())
        assertEquals(1, unread())
    }

    @Test
    fun `bildirim gecmisi buyudukce yalnizca yenisi yeni sayilir`() {
        store.ingest(conv(msg("Selam", t0), msg("Naber", t0 + 1000)))
        val result = store.ingest(conv(msg("Selam", t0), msg("Naber", t0 + 1000), msg("Orada mısın", t0 + 2000)))
        assertEquals(listOf("Orada mısın"), result.newIncoming.map { it.text })
        assertEquals(listOf("Selam", "Naber", "Orada mısın"), texts())
        assertEquals(3, unread())
    }

    @Test
    fun `uygulamadan gonderilen yanit bildirimde geri gelince ikinci kez yazilmaz`() {
        store.ingest(conv(msg("Selam", t0)))
        val id = store.recordOutgoing(ayseKey, "Geliyorum", handoff = true)
        assertTrue(id.startsWith("out-app-"))
        val now = System.currentTimeMillis()
        val echo = store.ingest(conv(msg("Selam", t0), msg("Geliyorum", now + 3000, sender = null, outgoing = true)))
        assertEquals(0, echo.added)
        assertEquals(listOf("Selam", "Geliyorum"), texts())
    }

    @Test
    fun `kalici kimlikli ayni metin iki ayri mesajdir`() {
        val key = "tg-42"
        store.ingest(
            conv(
                msg("tamam", t0, id = "tg-42-1"),
                msg("tamam", t0, id = "tg-42-2"),
                key = key,
                title = "Can",
                pkg = "org.telegram.messenger",
            )
        )
        assertEquals(listOf("tamam", "tamam"), texts(key))
    }

    @Test
    fun `okununca okunmamis sifirlanir`() {
        store.ingest(conv(msg("Selam", t0), msg("Naber", t0 + 1)))
        store.markRead(ayseKey)
        assertEquals(0, unread())
    }

    @Test
    fun `silinen mesaj etiketi eskisini isaretler, medyasini birakir`() {
        val result = store.ingest(conv(msg("📷 Fotoğraf", t0, mediaUri = "content://bildirim/1")))
        val (id, _) = result.pendingMedia.single()
        val copy = File(context.filesDir, "media/$id.jpg").apply {
            parentFile!!.mkdirs()
            writeText("resim")
        }
        store.setMedia(id, copy.path, "image/jpeg")
        assertEquals(copy.path, store.messages(ayseKey).single()["mediaPath"])

        val label = store.ingest(conv(msg("Bu mesaj silindi", t0 + 500)))
        assertEquals(0, label.newIncoming.size)
        val row = store.messages(ayseKey).single()
        assertEquals(true, row["deleted"])
        assertEquals("📷 Fotoğraf", row["text"])
        assertNull(row["mediaPath"])
        assertFalse(copy.exists())
        assertTrue(store.media(listOf(ayseKey)).isEmpty())
    }

    @Test
    fun `kopyalama surerken silinen mesaja medya yazilmaz`() {
        val result = store.ingest(conv(msg("📷 Fotoğraf", t0, mediaUri = "content://bildirim/2")))
        val (id, _) = result.pendingMedia.single()
        store.ingest(conv(msg("Bu mesaj silindi", t0 + 300)))
        val late = File(context.filesDir, "media/$id.jpg").apply {
            parentFile!!.mkdirs()
            writeText("resim")
        }
        store.setMedia(id, late.path, "image/jpeg")
        assertNull(store.messages(ayseKey).single()["mediaPath"])
        assertFalse(late.exists())
    }

    @Test
    fun `galeri silinmemis fotograflari yeniden eskiye verir, cikartmayi almaz`() {
        val r = store.ingest(
            conv(
                msg("📷 Fotoğraf", t0, mediaUri = "content://b/1"),
                msg("📷 Fotoğraf 2", t0 + 1000, mediaUri = "content://b/2"),
            )
        )
        for ((id, _) in r.pendingMedia) store.setMedia(id, File(context.filesDir, "media/$id.jpg").path, "image/jpeg")
        val sticker = store.ingest(
            conv(
                CapturedMessage(
                    "Ayşe", "Çıkartma", t0 + 2000, outgoing = false, fromFallback = false,
                    mediaMime = "image/webp", mediaUri = "content://b/3", mediaKind = "sticker",
                )
            )
        ).pendingMedia.single()
        store.setMedia(sticker.first, File(context.filesDir, "media/s.webp").path, "image/webp")

        val media = store.media(listOf(ayseKey))
        assertEquals(listOf("📷 Fotoğraf 2", "📷 Fotoğraf"), media.map { it["text"] })
        assertEquals(ayseKey, media.first()["key"])
    }

    @Test
    fun `kisi birlestirme, ayirma ve reddedilen cift`() {
        val igKey = "com.instagram.android|ayse.k"
        store.ingest(conv(msg("Selam", t0)))
        store.ingest(conv(msg("Hey", t0 + 10), key = igKey, title = "ayse.k", pkg = "com.instagram.android"))

        val person = store.mergePeople(listOf(ayseKey, igKey), name = "Ayşe")
        val rows = store.conversations().associateBy { it["key"] }
        assertEquals(person, rows[ayseKey]!!["personId"])
        assertEquals(person, rows[igKey]!!["personId"])
        assertEquals("Ayşe", rows[igKey]!!["personName"])

        store.unmergePerson(igKey)
        val after = store.conversations()
        // İki üyeli kişi tek üyeyle kalınca dağılır.
        assertTrue(after.all { it["personId"] == null })
        // Ayrılan çift yeniden önerilmez.
        assertTrue(store.personSuggestions().none { setOf(it["a"], it["b"]) == setOf(ayseKey, igKey) })
    }

    @Test fun mergeFiveRoutesThenSeparatePreservesMessagesAndNewArrivals() {
        val packages = listOf(wa, "com.facebook.orca", "com.instagram.android", "com.discord", "org.telegram.messenger")
        val keys = packages.mapIndexed { i, pkg ->
            val key = "$pkg|Alex$i"
            store.ingest(conv(msg("hello", t0 + i), key = key, title = "Alex$i", pkg = pkg))
            key
        }
        store.mergePeople(keys.take(2), "Alex")
        store.mergePeople(keys.drop(2), "A")
        val person = store.mergePeople(keys, "Alex Stone")
        store.ingest(conv(msg("new", t0 + 100), key = keys[1], title = "Alex1", pkg = packages[1]))
        assertEquals(5, store.conversations().size)
        assertTrue(store.conversations().all { it["personId"] == person && it["personName"] == "Alex Stone" })
        assertEquals(6, store.messageCount())
        store.unmergePerson(keys[1])
        assertEquals(listOf("hello", "new"), texts(keys[1]))
        assertEquals(4, store.conversations().count { it["personId"] == person })
        assertNull(store.conversations().single { it["key"] == keys[1] }["personId"])
    }

    @Test fun rejectPartialOrUnavailableMergeWithoutChangingMembership() {
        for (key in listOf("a", "b", "c", "group", "hidden")) {
            store.ingest(conv(msg("hi", t0), key = key, title = key).copy(isGroup = key == "group"))
        }
        store.setArchived("hidden", true)
        val person = store.mergePeople(listOf("a", "b"), "Existing")
        for (keys in listOf(listOf("a", "c"), listOf("c", "c"), listOf("c", "missing"),
            listOf("c", "group"), listOf("c", "hidden"))) {
            assertTrue(runCatching { store.mergePeople(keys, "Changed") }.isFailure)
        }
        assertEquals(2, store.conversations().count { it["personId"] == person && it["personName"] == "Existing" })
        assertNull(store.conversations().single { it["key"] == "c" }["personId"])
    }

    @Test
    fun `ayni ad farkli uygulamada onerilir, silinen sohbet kisiyi dagitir`() {
        val tgKey = "tg-7"
        store.ingest(conv(msg("Selam", t0), key = "$wa|Yağız Arda", title = "Yağız Arda"))
        store.ingest(conv(msg("Hey", t0 + 5, id = "tg-7-1"), key = tgKey, title = "Yağız Arda", pkg = "org.telegram.messenger"))

        val suggestion = store.personSuggestions().single()
        assertEquals("name", suggestion["reason"])

        store.mergePeople(listOf("$wa|Yağız Arda", tgKey))
        assertTrue(store.personSuggestions().isEmpty())
        store.deleteConversation(tgKey)
        assertTrue(store.conversations().all { it["personId"] == null })
    }

    @Test
    fun `telegram mesaji once gonderiliyor, onaylaninca kesin kimlikle degisir`() {
        val key = "tg-42"
        fun sent(id: String, state: Int, error: String? = null) = conv(
            CapturedMessage(
                null, "Yoldayım", t0, outgoing = true, fromFallback = false, id = id,
                sendState = state, sendError = error,
            ),
            key = key, title = "Can", pkg = "org.telegram.messenger",
        )
        store.ingest(sent("tg-42-9001", SendState.PENDING))
        assertEquals("pending", store.messages(key).single()["sendState"])

        // Sunucu onayladı: geçici satır silinir, kesin mesaj yazılır.
        store.deleteMessage("tg-42-9001")
        store.ingest(sent("tg-42-77", SendState.SENT))
        val row = store.messages(key).single()
        assertEquals("tg-42-77", row["id"])
        assertNull(row["sendState"])
        assertEquals("Yoldayım", store.conversations().first { it["key"] == key }["lastText"])
    }

    @Test
    fun `gonderilemeyen mesaj sebebiyle kalir, durumu guncellenir`() {
        val key = "tg-42"
        val failed = CapturedMessage(
            null, "Yoldayım", t0, outgoing = true, fromFallback = false, id = "tg-42-9002",
            sendState = SendState.FAILED, sendError = "Bağlantı yok",
        )
        store.ingest(conv(failed, key = key, title = "Can", pkg = "org.telegram.messenger"))
        val row = store.messages(key).single()
        assertEquals("failed", row["sendState"])
        assertEquals("Bağlantı yok", row["sendError"])

        // Aynı kimlik yeniden "gönderiliyor" olarak gelirse durum güncellenir.
        store.ingest(
            conv(failed.copy(sendState = SendState.PENDING, sendError = null), key = key, title = "Can", pkg = "org.telegram.messenger")
        )
        assertEquals("pending", store.messages(key).single()["sendState"])

        store.deleteMessage("tg-42-9002")
        assertTrue(store.messages(key).isEmpty())
    }

    @Test
    fun `dosyasi silinen medya baglantisi temizlenir, depolama hesaplanir`() {
        val r = store.ingest(conv(msg("📷 Fotoğraf", t0, mediaUri = "content://b/9")))
        val (id, _) = r.pendingMedia.single()
        val file = File(context.filesDir, "media/$id.jpg").apply {
            parentFile!!.mkdirs()
            writeText("resim")
        }
        store.setMedia(id, file.path, "image/jpeg")
        assertEquals(0, store.clearMissingFiles())

        val usage = Storage.usage(context)
        assertTrue(usage.getValue("database") > 0)
        assertTrue(usage.getValue("media") >= 5)

        file.delete()
        assertEquals(1, store.clearMissingFiles())
        assertNull(store.messages(ayseKey).single()["mediaPath"])
    }

    @Test
    fun distinctSendersDirectionsAndRepeatedRowsSurviveReplay() {
        val batch = conv(msg("ok", t0), msg("ok", t0, "Ada"), msg("ok", t0),
            msg("ok", t0, null, outgoing = true))
        assertEquals(3, store.ingest(batch).newIncoming.size)
        store.close()
        store = MessageStore(context)
        assertEquals(0, store.ingest(batch).added)
        assertEquals(4, texts().size)
        assertEquals(3, unread())
        val web = conv(msg("ok", t0), key = "web:1|Ayşe", pkg = "web:1")
        assertEquals(1, store.ingest(web).added)
        assertEquals(0, store.ingest(web).added)
    }

    @Test
    fun oneLocalSendAbsorbsOnlyOneEcho() {
        store.ingest(conv(msg("hello", t0)))
        store.recordOutgoing(ayseKey, "ok")
        val now = System.currentTimeMillis()
        val echo = msg("ok", now, null, outgoing = true)
        assertEquals(0, store.ingest(conv(echo)).added)
        val again = conv(echo, echo.copy(time = now + 800))
        assertEquals(1, store.ingest(again).added)
        assertEquals(0, store.ingest(again).added)
        assertEquals(2, texts().count { it == "ok" })
    }

    @Test
    fun stableShortcutWinsOverTitleAndAmbiguousTitleIsIgnored() {
        val one = conv(msg("first", t0)).copy(shortcutId = "1")
        val two = conv(msg("second", t0 + 1)).copy(shortcutId = "2")
        assertEquals(ayseKey, store.notificationKey(one))
        store.ingest(one)
        val key = store.notificationKey(two)!!
        assertFalse(key == ayseKey)
        store.ingest(two.copy(key = key))
        assertEquals(key, store.notificationKey(two.copy(key = "$wa|New", title = "New")))
        assertNull(store.notificationKey(conv(msg("ambiguous", t0 + 2))))
        assertEquals(listOf("second"), texts(key))
        assertEquals(listOf("first"), texts())
        val renamed = one.copy(title = "Ada", messages = listOf(msg("renamed", t0 + 2)))
        store.ingest(renamed)
        assertEquals(ayseKey, store.titleKey(wa, "Ada"))
        assertEquals(key, store.titleKey(wa, "Ayşe"))
        store.deleteConversation(key)
        assertNull(store.titleKey(wa, "Ayşe"))
    }

    @Test
    fun historyReplayHasNoUnreadOrLiveEvents() {
        val page = conv(msg("first", t0, id = "tg:1:42"))
        val result = store.ingest(page, history = true)
        assertTrue(result.newIncoming.isEmpty())
        assertEquals(1, result.added)
        assertEquals(0, unread())
        assertTrue(store.ingest(page).newIncoming.isEmpty())
        assertEquals(1, store.ingest(conv(msg("second", t0 + 1, id = "tg:1:43"))).newIncoming.size)
        assertEquals(1, unread())
    }

    @Test
    fun reactionStaysOnTheSelectedMessage() {
        store.ingest(conv(msg("hello", t0)))
        val id = store.messages(ayseKey).single()["id"] as String
        assertTrue(store.reactionTarget(ayseKey, id))
        assertFalse(store.saveReaction("other", id, "👍"))
        assertTrue(store.saveReaction(ayseKey, id, "❤️"))
        store.ingest(conv(msg("hello", t0)))
        assertEquals("❤️", store.messages(ayseKey).single()["ownReaction"])
        assertTrue(store.saveReaction(ayseKey, id, "😄"))
        assertEquals("😄", store.messages(ayseKey).single()["ownReaction"])
        assertTrue(store.saveReaction(ayseKey, id, null))
        assertNull(store.messages(ayseKey).single()["ownReaction"])
    }

    @Test
    fun upgrade16KeepsMessages() {
        android.database.sqlite.SQLiteDatabase.create(null).use { db ->
            db.execSQL("CREATE TABLE messages(id TEXT PRIMARY KEY)")
            db.execSQL("INSERT INTO messages VALUES('old')")
            store.onUpgrade(db, 16, 17)
            db.rawQuery("SELECT id,own_reaction FROM messages", null).use {
                assertTrue(it.moveToFirst())
                assertEquals("old", it.getString(0))
                assertTrue(it.isNull(1))
            }
        }
    }

    @Test
    fun v15UpgradeKeepsOldIdsAndHandlesReplayedNotifications() {
        android.database.sqlite.SQLiteDatabase.create(null).use { db ->
            db.execSQL("CREATE TABLE messages(id TEXT PRIMARY KEY, conv_key TEXT)")
            db.execSQL("CREATE TABLE conversations(package TEXT, shortcut_id TEXT, title TEXT)")
            db.execSQL("INSERT INTO messages VALUES('old','chat')")
            store.onUpgrade(db, 15, 16)
            db.rawQuery("SELECT id,notification_alias FROM messages", null).use {
                assertTrue(it.moveToFirst())
                assertEquals("old", it.getString(0))
                assertTrue(it.isNull(1))
            }
        }
        val original = conv(msg("hello", t0))
        store.ingest(original)
        store.writableDatabase.execSQL("UPDATE messages SET id = ?", arrayOf("a".repeat(40)))
        assertEquals(0, store.ingest(original).added)
        assertEquals(1, store.ingest(conv(msg("hello", t0, "Ada"))).added)
    }
    @Test
    fun phoneNotificationCannotClaimNativeTelegramReplyRoute() {
        val pkg = "org.telegram.messenger"
        store.ingest(conv(msg("hello", t0, id = "tg:1:10"), key = "tg|1", pkg = pkg))
        val notice = conv(msg("hello", t0), key = "$pkg|Ayşe", pkg = pkg)
        assertEquals(notice.key, store.notificationKey(notice))
    }

    @Test
    fun importIsAtomicKeepsRepeatsAndDoesNotSignalNewMessages() {
        val now = System.currentTimeMillis()
        store.ingest(conv(msg("live", now)))
        val boundary = store.historyBoundary(ayseKey)!!
        fun row(text: String, time: Long) = mapOf("text" to text, "sender" to "Ada",
            "time" to time, "outgoing" to false)
        val first = row("hi", boundary - 120000)
        val rows = listOf(first, first, row("bye", boundary - 120000))
        fun apply(batch: List<Map<String, Any?>>) = store.importWhatsApp(ayseKey, "Ayşe", boundary, batch)
        assertTrue(runCatching { apply(rows + row("overlap", boundary)) }.isFailure)
        assertTrue(runCatching { store.importWhatsApp(ayseKey, "Other", boundary, rows) }.isFailure)
        assertEquals(listOf("live"), texts())
        assertEquals(3, apply(rows))
        assertEquals(listOf("hi", "hi", "bye", "live"), texts())
        assertEquals(1, unread())
        assertEquals(boundary - 120000, store.historyBoundary(ayseKey))
        assertTrue(runCatching { apply(rows) }.isFailure)
        assertEquals(4, store.messageCount())
    }

    @Test
    fun exportCannotWriteToUnrelatedPackage() {
        val key = "com.discord|Ayşe"
        store.ingest(conv(msg("live", t0), key = key, pkg = "com.discord"))
        val row = mapOf("text" to "x", "time" to 1600000000000L, "outgoing" to true)
        assertTrue(runCatching {
            store.importWhatsApp(key, "Ayşe", store.historyBoundary(key)!!, listOf(row))
        }.isFailure)
        assertEquals(listOf("live"), texts(key))
    }

    @Test
    fun importBatchKeepsSeparateReadOnlyArchivesAndRollsBackOnFailure() {
        val text = mapOf("time" to 1600000000000L, "text" to "earlier", "outgoing" to false, "sender" to "Ada")
        fun archive(pkg: String) = mapOf("package" to pkg, "title" to "Ada",
            "key" to "local:import:$pkg|Ada", "rows" to listOf(text, text))
        val ig = archive("com.instagram.android")
        val messenger = archive("com.facebook.orca")
        assertTrue(runCatching { store.importBatch(listOf(ig, archive("com.discord"))) }.isFailure)
        assertTrue(runCatching { store.importBatch(listOf(ig, ig)) }.isFailure)
        assertEquals(0, store.messageCount())
        assertEquals(4, store.importBatch(listOf(ig, messenger)))
        assertEquals(0, store.conversation(ig["key"] as String)!!["unread"])
        assertEquals("com.instagram.android|Ada", store.titleKey("com.instagram.android", "Ada"))
        assertTrue(runCatching { store.importBatch(listOf(messenger)) }.isFailure)
        assertEquals(4, store.messageCount())
    }

    @Test
    fun zipIsReadInMemoryWithLimitsAndNoMedia() {
        val bytes = java.io.ByteArrayOutputStream()
        java.util.zip.ZipOutputStream(bytes).use { zip ->
            for (name in listOf("photo.jpg", "inbox/a/message_1.json", "result.json", "chat.txt")) {
                zip.putNextEntry(java.util.zip.ZipEntry(name))
                zip.write("fake".toByteArray())
                zip.closeEntry()
            }
        }
        val files = MigrationFiles()
        files.add(bytes.toByteArray().inputStream())
        assertEquals(3, files.files.size)
        assertTrue(runCatching { files.add(ByteArray(2097153).inputStream()) }.isFailure)
    }
}
