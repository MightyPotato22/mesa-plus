@file:Suppress("DEPRECATION")
package com.mesajmerkezi.mesaj_merkezi

import android.Manifest.permission.*
import android.app.*
import android.app.role.RoleManager
import android.content.*
import android.database.ContentObserver
import android.os.Handler
import android.os.Looper
import android.provider.CallLog
import android.provider.ContactsContract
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
    // Slow vendor MMS and contact providers must never block notification
    // ingestion, direct replies, or MessageStore writes on Hub.io.
    private companion object {
        val providerIo = SafeExecutor("Phone")
    }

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

    private val main = Handler(Looper.getMainLooper())
    private val changed = Runnable { Hub.onChanged?.invoke("device-records") }
    private val observer = object : ContentObserver(main) {
        override fun onChange(selfChange: Boolean) {
            main.removeCallbacks(changed)
            main.postDelayed(changed, 350)
        }
    }

    fun watch(active: Boolean) {
        main.removeCallbacks(changed)
        runCatching { host.contentResolver.unregisterContentObserver(observer) }
        if (!active) return
        for ((permission, uri) in listOf(
            READ_CONTACTS to ContactsContract.Contacts.CONTENT_URI,
            READ_CALL_LOG to CallLog.Calls.CONTENT_URI,
            READ_SMS to Telephony.Sms.CONTENT_URI,
            READ_SMS to Telephony.Mms.CONTENT_URI,
            READ_SMS to Telephony.MmsSms.CONTENT_URI,
        )) {
            if (host.allowed(permission)) runCatching {
                host.contentResolver.registerContentObserver(uri, true, observer)
            }
        }
    }

    private fun country() = runCatching {
        val manager = host.getSystemService(TelephonyManager::class.java)
        (manager?.simCountryIso?.takeIf { it.length == 2 } ?: manager?.networkCountryIso)
            ?.takeIf { it.length == 2 }?.uppercase(Locale.ROOT)
    }.getOrNull()

    private fun history(texts: Boolean, number: String?): List<DeviceRow> {
        val db = records
        val rows = if (texts) db.texts() else db.calls()
        if (number == null) return rows
        val iso = country()
        val target = db.canonical(number, iso)
        val cache = mutableMapOf<String, String>()
        return rows.filter {
            val n = it["number"] as? String ?: return@filter false
            cache.getOrPut(n) { db.canonical(n, iso) } == target
        }
    }

    // A standalone SMS link stores a fingerprint only. Re-resolve it from
    // accessible, direct provider threads each time, including after revocation.
    private fun smsTarget(token: String): DeviceRow {
        check(host.allowed(READ_SMS))
        val db = records
        val iso = country()
        val numbers = db.texts(addressesOnly = true).mapNotNull { it["number"] as? String }.distinct()
        val number = numbers.first { fingerprint("sms", db.canonical(it, iso)) == token }
        val names = if (host.allowed(READ_CONTACTS)) runCatching {
            db.contactNames(listOf(number), iso)
        }.getOrNull() else null
        check(host.allowed(READ_SMS))
        return mapOf("number" to number, "match" to db.canonical(number, iso), "token" to token,
            "name" to if (host.allowed(READ_CONTACTS)) names?.get(number) else null)
    }

    // Only the latest preview for each number crosses the channel here. No
    // provider history is persisted, sent to the widget, or indexed for search.
    private fun deviceInbox(keys: List<String>): DeviceRow {
        val db = records
        val iso = country()
        val numbers = mutableMapOf<String, String>()
        fun match(n: String) = numbers.getOrPut(n) { db.canonical(n, iso) }
        fun previews(permission: String, texts: Boolean): List<DeviceRow> {
            if (!host.allowed(permission)) return emptyList()
            val rows = runCatching { history(texts, null) }.getOrDefault(emptyList())
            if (!host.allowed(permission)) return emptyList()
            return rows.distinctBy { previewId(it, ::match) }
                .map { it + ("match" to previewId(it, ::match)) }
        }
        val texts = previews(READ_SMS, true)
        val calls = previews(READ_CALL_LOG, false).filter { it["number"] != null }
        val names = if (host.allowed(READ_CONTACTS)) runCatching {
            db.contactNames((texts + calls).mapNotNull { it["number"] as? String }.distinct(), iso)
        }.getOrNull() else null
        val links = mutableMapOf<String, DeviceRow>()
        if (prefs.all.keys.any { it.startsWith("chat-") }) {
            val sms = texts.filter { it["number"] != null }
                .associateBy { fingerprint("sms", it["match"] as String) }
            for (key in keys) {
                val saved = prefs.getString("chat-" + fingerprint(key), null) ?: continue
                if (saved.startsWith("sms:")) {
                    if (!host.allowed(READ_SMS)) continue
                    val token = saved.substringAfter(':')
                    val item = sms[token] ?: continue
                    val n = item["number"] as String
                    links[key] = mapOf("token" to token, "number" to n, "match" to item["match"],
                        "name" to if (host.allowed(READ_CONTACTS)) names?.get(n) else null)
                    continue
                }
                if (!host.allowed(READ_CONTACTS)) continue
                val id = saved.substringBefore(':').toLongOrNull() ?: continue
                val row = runCatching { db.contacts(id).singleOrNull() }.getOrNull() ?: continue
                if (row["token"] == saved.substringAfter(':')) {
                    links[key] = row + ("match" to match(row["number"] as String))
                }
            }
        }
        val contacts = host.allowed(READ_CONTACTS)
        return mapOf("texts" to texts, "calls" to calls,
            "names" to if (contacts) names else null, "links" to links.filterValues {
                if (it["id"] == null) host.allowed(READ_SMS) else contacts
            },
            "owner" to if (texts.isEmpty()) null else Telephony.Sms.getDefaultSmsPackage(host))
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        fun arg(k: String) = call.argument<String>(k)
        fun need(k: String) = requireNotNull(arg(k))
        fun linkKey() = "chat-" + fingerprint(need("key"))
        fun contact(): DeviceRow? {
            val id = call.argument<Number>("id")?.toLong()
                ?: return arg("token")?.let { token ->
                    // A standalone phone link has no Contacts data-row ID.
                    // Fail closed on revocation, a changed address or name.
                    smsTarget(token).also {
                        require(it["number"] == need("number") && it["name"] == arg("name"))
                    }
                }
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
                else -> providerIo.execute {
                    val response = runCatching<Any?> {
                        when (call.method) {
                            "status" -> status()
                            "people" -> {
                                val db = records
                                val iso = country()
                                val saved = prefs.all.filterKeys { it.startsWith("chat-") }
                                    .values.mapNotNull { (it as? String)?.substringAfter(':') }.toSet()
                                distinctContacts(db.contacts(), saved) { db.canonical(it, iso) }
                            }
                            "contactNames" -> {
                                check(host.allowed(READ_CONTACTS))
                                val country = country()
                                val names = records.contactNames(requireNotNull(call.argument<List<String>>("numbers")), country)
                                if (host.allowed(READ_CONTACTS)) names else emptyMap<String, String>()
                            }
                            "validate" -> requireNotNull(contact())
                            "smsOwner" -> Telephony.Sms.getDefaultSmsPackage(host)
                            "deviceInbox" -> deviceInbox(call.argument<List<String>>("keys").orEmpty())
                            "recent" -> history(false, arg("number"))
                            "photo" -> records.thumbnail(need("message").removePrefix("mms-").toLong(),
                                call.argument<Number>("part")!!.toLong())
                            "texts" -> {
                                val label = arg("sender")
                                val rows = history(true, arg("number"))
                                if (label == null) rows else rows.filter {
                                    it["number"] == null && it["source"] == "SMS" && it["label"] == label
                                }
                            }
                            "link" -> {
                                val row = requireNotNull(contact())
                                check(prefs.edit().putString(linkKey(), "${row["id"]}:${row["token"]}").commit())
                                null
                            }
                            "linkSms" -> {
                                val token = fingerprint("sms", need("match"))
                                val target = smsTarget(token)
                                require(target["number"] == need("number"))
                                require(!prefs.contains(linkKey()))
                                require("sms:$token" !in prefs.all.values)
                                check(prefs.edit().putString(linkKey(), "sms:$token").commit())
                                token
                            }
                            "unlink" -> {
                                arg("smsToken")?.let { require(prefs.getString(linkKey(), null) == "sms:$it") }
                                check(prefs.edit().remove(linkKey()).commit())
                                null
                            }
                            "linked" -> prefs.getString(linkKey(), null)?.let { saved ->
                                if (saved.startsWith("sms:")) return@let smsTarget(saved.substringAfter(':'))
                                check(host.allowed(READ_CONTACTS))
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
            fun callbacks(stage: String) = ArrayList(parts.indices.map { index ->
                val uri = Uri.parse("onechat-sms://$stage/$batch/$index")
                PendingIntent.getBroadcast(c, 0, Intent(c, TextResult::class.java).setData(uri),
                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
            })
            // En son gönderimin durumu, numara ve metin içermez.
            store(c).edit().clear().putString("id", batch).putInt("parts", parts.size).apply()
            // Ask Android for a carrier delivery report. The authoritative
            // result belongs to the provider row, never the latest send batch.
            sms.sendMultipartTextMessage(n, null, parts, callbacks("sent"), callbacks("delivery"))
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
        // A delivery callback can carry an intermediate or failed report.
        // Do not interpret its resultCode as success for any SMS part.
        if (intent.data?.host != "sent") return
        val path = intent.data?.pathSegments ?: return
        val p = store(context)
        if (path.size == 2 && p.getString("id", null) == path.first()) {
            p.edit().putInt(path.last(), if (resultCode == Activity.RESULT_OK) 1 else -1).apply()
        }
    }
}
