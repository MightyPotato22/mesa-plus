package com.mesajmerkezi.mesaj_merkezi

import android.app.Notification
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.content.pm.ResolveInfo
import android.os.Process
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import androidx.test.core.app.ApplicationProvider
import org.junit.After
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import java.util.concurrent.Callable

@RunWith(RobolectricTestRunner::class)
class CustomSourcesTest {
    private val context: Context = ApplicationProvider.getApplicationContext()
    private val pkg = "example.marketplace"

    @After
    fun cleanUp() {
        CustomSources.set(context, pkg, null, null)
        Hub.io.submit(Callable { Hub.closeStore() }).get()
        context.deleteDatabase("mesajlar.db")
    }

    private fun launcher(packageId: String) {
        val pm = shadowOf(context.packageManager)
        val app = ApplicationInfo().apply {
            packageName = packageId
            nonLocalizedLabel = "Example"
        }
        val activity = ActivityInfo().apply {
            packageName = packageId
            applicationInfo = app
            name = "$packageId.Main"
            exported = true
        }
        pm.installPackage(PackageInfo().apply {
            packageName = packageId
            applicationInfo = app
            activities = arrayOf(activity)
        })
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val resolved = ResolveInfo().apply {
            activityInfo = activity
            filter = IntentFilter(Intent.ACTION_MAIN).apply { addCategory(Intent.CATEGORY_LAUNCHER) }
        }
        pm.addResolveInfoForIntent(intent, resolved)
        pm.addResolveInfoForIntent(Intent(intent).setPackage(packageId), resolved)
    }

    @Suppress("DEPRECATION")
    @Test
    fun optInReplayAndRevocationThroughListener() {
        assertFalse(CustomSources.set(context, pkg, "messages", null))
        launcher(pkg)
        val choices = CustomSources.choices(context)
        assertTrue(choices.any { it["package"] == pkg && it["mode"] == null })
        assertFalse(choices.any { it["package"] == context.packageName })
        val listener = Robolectric.buildService(MessageListenerService::class.java).create()
        fun post(body: String): Int {
            val now = System.currentTimeMillis() + 100
            val note = NotificationCompat.Builder(context, "chat")
                .setSmallIcon(android.R.drawable.sym_def_app_icon)
                .setContentTitle("Bike").setContentText(body).setWhen(now)
                .setCategory(Notification.CATEGORY_MESSAGE).build()
            val sbn = StatusBarNotification(pkg, pkg, 7, null, 0, 0, 0, note, Process.myUserHandle(), now)
            repeat(2) { listener.get().onNotificationPosted(sbn) }
            return Hub.io.submit(Callable { Hub.store(context).messageCount() }).get()
        }
        assertEquals(0, post("before"))
        assertTrue(CustomSources.set(context, pkg, "messages", "chat"))
        assertEquals(1, post("available?"))
        assertEquals("source", Hub.replyMode(context, "local:$pkg|Bike", pkg))
        assertFalse(Hub.canReply("local:$pkg|Bike"))
        assertTrue(CustomSources.set(context, pkg, null, null))
        assertEquals(1, post("after"))
        assertNull(CustomSources.get(context, pkg))
        listener.destroy()
    }

    @Test
    fun olxStartsForegroundOnlyWithoutASecondAlertSource() {
        val web = WebServices.addFromCatalog(context, "olxro")!!
        try {
            assertFalse(web.notify)
            assertFalse(web.background)
        } finally {
            WebServices.remove(context, web.id)
        }
    }

    @Suppress("DEPRECATION")
    @Test
    fun visibleMessageRecoveryIsScopedAndIdempotent() {
        val listener = Robolectric.buildService(MessageListenerService::class.java).create()
        try {
            val service = listener.get()
            service.onListenerConnected()
            val now = System.currentTimeMillis()
            val note = NotificationCompat.Builder(context, "message_notifications")
                .setSmallIcon(android.R.drawable.sym_def_app_icon)
                .setCategory(Notification.CATEGORY_MESSAGE)
                .setContentTitle("Test").setContentText("Are you there?").setWhen(now).build()
            for (app in listOf("com.whatsapp", "com.instagram.android", "com.facebook.orca")) {
                shadowOf(service).addActiveNotification(
                    StatusBarNotification(app, app, 7, null, 0, 0, 0, note, Process.myUserHandle(), now))
            }
            repeat(2) { MessageListenerService.recoverVisibleMessages() }
            assertEquals(2, Hub.io.submit(Callable { Hub.store(context).messageCount() }).get())
            assertEquals(3, service.activeNotifications.size)
        } finally {
            listener.destroy()
        }
    }

    @Test
    fun newWebSessionDoesNotDuplicateInstalledDiscord() {
        launcher("com.discord")
        val web = WebServices.addFromCatalog(context, "discord")!!
        try {
            assertFalse(web.notify)
            assertFalse(web.background)
        } finally {
            WebServices.remove(context, web.id)
        }
    }
}
