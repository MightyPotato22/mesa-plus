@file:Suppress("DEPRECATION")
package com.mesajmerkezi.mesaj_merkezi

import android.Manifest.permission.*
import android.app.*
import android.app.role.RoleManager
import android.content.*
import android.net.Uri
import android.os.Build
import android.provider.Telephony
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import java.util.Locale
import androidx.activity.result.contract.ActivityResultContracts
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

/** Her işlem için izin ve kişi kimliği yeniden denetlenir. */
internal class PhoneChannel(private val host: MainActivity) {
    private val permissions = mapOf("people" to READ_CONTACTS, "recent" to READ_CALL_LOG,
        "texts" to READ_SMS, "send" to SEND_SMS, "accounts" to READ_PHONE_STATE, "call" to CALL_PHONE,
        "alerts" to POST_NOTIFICATIONS)
    private var waiting: MethodChannel.Result? = null
    private val request = host.registerForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        waiting?.success(ok)
        waiting = null
    }
    private val prefs get() = host.getSharedPreferences("phone-links", Context.MODE_PRIVATE)
    private val records get() = DeviceRecords(host.contentResolver)
    private fun status(): DeviceRow = with(host) {
        permissions.mapValues { allowed(it.value) } + mapOf(
            "dialer" to isDialer,
            "alerts" to getSystemService(NotificationManager::class.java)!!.areNotificationsEnabled())
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        fun arg(k: String) = call.argument<String>(k)
        fun need(k: String) = requireNotNull(arg(k))
        fun linkKey() = "chat-" + fingerprint(need("key"))
        fun contact(): DeviceRow? {
            val id = call.argument<Number>("id")?.toLong() ?: return null
            return requireNotNull(records.contacts(id).singleOrNull()?.takeIf {
                it["token"] == need("token") && it["number"] == need("number")
            })
        }
        try {
            when (call.method) {
                "access" -> {
                    check(waiting == null)
                    val permission = requireNotNull(permissions[need("section")])
                    waiting = result
                    try { request.launch(permission) } catch (e: Exception) { waiting = null; throw e }
                }
                "role" -> {
                    check(status()["alerts"] == true)
                    val intent = if (Build.VERSION.SDK_INT >= 29) {
                        val roles = host.getSystemService(RoleManager::class.java)!!
                        check(roles.isRoleAvailable(RoleManager.ROLE_DIALER))
                        roles.createRequestRoleIntent(RoleManager.ROLE_DIALER)
                    } else Intent(TelecomManager.ACTION_CHANGE_DEFAULT_DIALER)
                        .putExtra(TelecomManager.EXTRA_CHANGE_DEFAULT_DIALER_PACKAGE_NAME, host.packageName)
                    host.startActivity(intent)
                    result.success(null)
                }
                "keypad" -> {
                    host.startActivity(Intent(host, DialActivity::class.java))
                    result.success(null)
                }
                "defaults" -> {
                    host.startActivity(Intent(android.provider.Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS))
                    result.success(null)
                }
                else -> Hub.io.execute {
                    val response = runCatching<Any?> {
                        when (call.method) {
                            "status" -> status()
                            "people" -> records.contacts()
                            "contactNames" -> {
                                check(host.allowed(READ_CONTACTS))
                                val country = runCatching {
                                    host.getSystemService(TelephonyManager::class.java)?.simCountryIso
                                        ?.takeIf { it.length == 2 }?.uppercase(Locale.ROOT)
                                }.getOrNull()
                                val names = records.contactNames(requireNotNull(call.argument<List<String>>("numbers")), country)
                                if (host.allowed(READ_CONTACTS)) names else emptyMap<String, String>()
                            }
                            "validate" -> requireNotNull(contact())
                            "smsOwner" -> Telephony.Sms.getDefaultSmsPackage(host)
                            "recent" -> records.calls()
                            "photo" -> records.thumbnail(need("message").removePrefix("mms-").toLong(),
                                call.argument<Number>("part")!!.toLong())
                            "texts" -> records.texts()
                            "link" -> {
                                val row = requireNotNull(contact())
                                check(prefs.edit().putString(linkKey(), "${row["id"]}:${row["token"]}").commit())
                                null
                            }
                            "unlink" -> { check(prefs.edit().remove(linkKey()).commit()); null }
                            "linked" -> prefs.getString(linkKey(), null)?.let { saved ->
                                val id = saved.substringBefore(':').toLong()
                                requireNotNull(records.contacts(id).singleOrNull()?.takeIf {
                                    it["token"] == saved.substringAfter(':')
                                })
                            }
                            "routes" -> {
                                val row = contact()
                                val saved = row?.let { prefs.getString("sim-${it["token"]}", null) }
                                host.accounts().map { a ->
                                    mapOf("account" to a.token(), "name" to host.telecom.getPhoneAccount(a)?.label.toString(),
                                        "preferred" to (a.token() == saved))
                                }
                            }
                            "prefer" -> {
                                val row = requireNotNull(contact())
                                val sim = arg("account")
                                require(sim == null || host.accounts().any { it.token() == sim })
                                check(prefs.edit().putString("sim-${row["token"]}", sim).commit())
                                null
                            }
                            "dial", "compose", "send" -> {
                                contact()
                                val n = requireNotNull(phoneNumber(need("number")))
                                when (call.method) {
                                    "dial" -> {
                                        check(call.argument<Boolean>("direct") == host.isDialer)
                                        host.dial(n, arg("account"))
                                    }
                                    "compose" -> {
                                        val pkg = requireNotNull(Telephony.Sms.getDefaultSmsPackage(host))
                                        host.startActivity(Intent(Intent.ACTION_SENDTO, Uri.fromParts("smsto", n, null))
                                            .setPackage(pkg).putExtra("sms_body", arg("body").orEmpty()))
                                    }
                                    else -> return@runCatching TextResult.send(host, n, need("body"),
                                        call.argument<Int>("subscription")!!)
                                }
                                null
                            }
                            "smsPlan" -> {
                                val sms = SmsManager.getDefault()
                                mapOf("subscription" to SubscriptionManager.getDefaultSmsSubscriptionId(),
                                    "parts" to sms.divideMessage(need("body")).size)
                            }
                            "receipt" -> TextResult.status(host, need("batch"))
                            else -> error("Unknown operation")
                        }
                    }
                    host.runOnUiThread { response.fold(result::success) { result.error("UNAVAILABLE", null, null) } }
                }
            }
        } catch (_: Exception) { result.error("UNAVAILABLE", null, null) }
    }
}

/** Yalnızca gönderim sonucu. Teslim raporu mesaj sağlayıcısından ayrı okunur. */
class TextResult : BroadcastReceiver() {
    companion object {
        private fun store(c: Context) = c.getSharedPreferences("sms-results", Context.MODE_PRIVATE)
        fun send(c: Context, n: String, body: String, sub: Int): String {
            require(body.isNotBlank() && body.length <= 1600 && c.allowed(SEND_SMS))
            require(sub in 0 until Int.MAX_VALUE &&
                sub == SubscriptionManager.getDefaultSmsSubscriptionId())
            val sms = SmsManager.getSmsManagerForSubscriptionId(sub)
            val parts = sms.divideMessage(body)
            require(parts.size in 1..10)
            val batch = UUID.randomUUID().toString()
            val callbacks = ArrayList(parts.indices.map { index ->
                val uri = Uri.parse("onechat-sms://sent/$batch/$index")
                PendingIntent.getBroadcast(c, 0, Intent(c, TextResult::class.java).setData(uri),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
            })
            // En son gönderimin durumu, numara ve metin içermez.
            store(c).edit().clear().putString("id", batch).putInt("parts", parts.size).apply()
            sms.sendMultipartTextMessage(n, null, parts, callbacks, null)
            return batch
        }
        fun status(c: Context, batch: String): String {
            val p = store(c)
            if (p.getString("id", null) != batch) return "unknown"
            val results = (0 until p.getInt("parts", 0)).map { p.getInt("$it", 0) }
            return when {
                -1 in results -> "failed"
                results.isEmpty() || 0 in results -> "pending"
                else -> "sent"
            }
        }
    }
    override fun onReceive(context: Context, intent: Intent) {
        val path = intent.data?.pathSegments ?: return
        val p = store(context)
        if (path.size == 2 && p.getString("id", null) == path.first()) {
            p.edit().putInt(path.last(), if (resultCode == Activity.RESULT_OK) 1 else -1).apply()
        }
    }
}
