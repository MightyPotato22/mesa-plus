package com.mesajmerkezi.mesaj_merkezi

import android.content.ContentResolver
import android.database.Cursor
import android.graphics.BitmapFactory
import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import android.net.Uri
import android.provider.CallLog.Calls
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.Telephony
import java.security.MessageDigest

internal fun phoneNumber(raw: String?): String? {
    if (raw?.trim()?.startsWith("-") == true) return null
    val n = raw?.replace(Regex("[ ()–./-]"), "") ?: return null
    return n.takeIf { it.matches(Regex("\\+?[0-9]{2,20}")) }
}

internal fun fingerprint(vararg fields: String): String =
    MessageDigest.getInstance("SHA-256").digest(fields.joinToString("\u0000").toByteArray())
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

internal typealias DeviceRow = Map<String, Any?>

/** Yalnızca açık ekranda okunur. Mesa veritabanına, yedeğe ve kurallara aktarılmaz. */
internal class DeviceRecords(private val resolver: ContentResolver) {
    private fun rows(uri: Uri, fields: String, order: String? = null,
                     limit: Int = 500, where: String? = null, args: Array<String>? = null,
                     read: (Cursor) -> DeviceRow?): List<DeviceRow> {
        val result = mutableListOf<DeviceRow>()
        checkNotNull(resolver.query(uri, fields.split(" ").toTypedArray(), where, args, order)).use { c ->
            while (result.size < limit && c.moveToNext()) read(c)?.let(result::add)
        }
        return result
    }

    fun contacts(id: Long? = null) = rows(Phone.CONTENT_URI,
        "_id lookup display_name data1", "display_name COLLATE LOCALIZED ASC", 10000,
        id?.let { "_id=?" }, id?.let { arrayOf(it.toString()) }) { c ->
        val number = phoneNumber(c.getString(3)) ?: return@rows null
        val name = c.getString(2) ?: number
        val row = c.getLong(0)
        mapOf("id" to row, "name" to name, "number" to number,
            "token" to fingerprint("$row", c.getString(1) ?: return@rows null, name, number))
    }

    fun calls() = rows(Calls.CONTENT_URI, "_id number date type duration presentation", "date DESC") { c ->
        val n = if (c.getInt(5) == Calls.PRESENTATION_ALLOWED) phoneNumber(c.getString(1)) else null
        mapOf("id" to "call-${c.getLong(0)}", "number" to n, "time" to c.getLong(2),
            "type" to c.getInt(3), "seconds" to c.getLong(4), "source" to "call")
    }

    /** Sadece dokunulan MMS parçası, cihazda küçültülür. */
    fun thumbnail(message: Long, part: Long): ByteArray {
        val uri = Uri.parse("content://mms/part/$part")
        val item = rows(uri, "mid ct", limit = 1) {
            mapOf("message" to it.getLong(0), "mime" to it.getString(1))
        }.single()
        require(item["message"] == message && (item["mime"] as String).startsWith("image/"))
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
        require(options.outWidth in 1..8192 && options.outHeight in 1..8192)
        while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize.coerceAtLeast(1) > 1024) {
            options.inSampleSize = options.inSampleSize.coerceAtLeast(1) * 2
        }
        options.inJustDecodeBounds = false
        val image = checkNotNull(resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) })
        return try {
            val out = ByteArrayOutputStream()
            check(image.compress(Bitmap.CompressFormat.JPEG, 85, out))
            out.toByteArray()
        } finally { image.recycle() }
    }

    fun texts(): List<DeviceRow> {
        val sms = rows(Telephony.Sms.CONTENT_URI, "_id address date type body status", "date DESC",
            where = "type IN (1,2,4,5,6)") { c ->
            mapOf("id" to "sms-${c.getLong(0)}", "number" to phoneNumber(c.getString(1)),
                "label" to c.getString(1), "time" to c.getLong(2), "type" to c.getInt(3),
                "body" to c.getString(4)?.take(8192), "status" to c.getInt(5), "source" to "SMS")
        }
        val mms = rows(Telephony.Mms.CONTENT_URI, "_id date msg_box", "date DESC", 80,
            "msg_box IN (1,2,4,5,6)") { c ->
            val id = c.getLong(0)
            val box = c.getInt(2)
            val addresses = rows(Uri.parse("content://mms/$id/addr"), "address type", limit = 100) {
                mapOf("address" to it.getString(0), "kind" to it.getInt(1))
            }
            // Gelen MMS alıcı listesi grup içerebilir. Tek kişiye otomatik yanıt verme.
            val address = addresses.filter { it["kind"] == if (box == 1) 137 else 151 }
                .singleOrNull()?.get("address") as? String
            val parts = rows(Uri.parse("content://mms/$id/part"), "ct text _id", limit = 32) {
                mapOf("part" to it.getLong(2), "mime" to it.getString(0), "text" to it.getString(1)?.take(4096))
            }
            val body = parts.mapNotNull {
                when (it["mime"]) {
                    "application/smil" -> null
                    "text/plain" -> it["text"] as? String
                    else -> "[${it["mime"]}]"
                }
            }.joinToString("\n").take(8192)
            val group = addresses.count { it["kind"] in listOf(151, 130, 129) } > 1
            mapOf("id" to "mms-$id", "number" to if (group) null else phoneNumber(address),
                "label" to address, "time" to c.getLong(1) * 1000, "type" to box,
                "body" to body, "source" to "MMS",
                "photo" to parts.firstOrNull { (it["mime"] as? String)?.startsWith("image/") == true }?.get("part"))
        }
        return (sms + mms).sortedByDescending { it["time"] as Long }
    }
}
