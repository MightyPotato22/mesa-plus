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
import android.telephony.PhoneNumberUtils
import java.security.MessageDigest

private val phonePunctuation = Regex("[ ()–./\u00A0\u202F-]")
private val dialableNumber = Regex("\\+?[0-9]{2,20}")

internal fun phoneNumber(raw: String?): String? {
    if (raw?.trim()?.startsWith("-") == true) return null
    val n = raw?.replace(phonePunctuation, "") ?: return null
    return n.takeIf { it.matches(dialableNumber) }
}

internal fun fingerprint(vararg fields: String): String =
    MessageDigest.getInstance("SHA-256").digest(fields.joinToString("\u0000").toByteArray())
        .joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') }

private val nameSpaces = Regex("\\s+")
private fun nameKey(name: String) = name.trim().replace(nameSpaces, " ").lowercase()

// Retain the original provider row and its validation token. Only equivalent
// name/number pairs collapse, never unrelated people with the same first name.
internal fun distinctContacts(rows: List<DeviceRow>, preferred: Set<String>,
                              canonical: (String) -> String): List<DeviceRow> {
    val result = linkedMapOf<Pair<String, String>, DeviceRow>()
    for (row in rows) {
        val number = canonical(row["number"] as String)
        val label = row["name"] as String
        val key = number to if (phoneNumber(label) == null) nameKey(label) else ""
        val current = result[key]
        if (current == null || ((row["token"] as? String) in preferred && (current["token"] as? String) !in preferred)) {
            result[key] = row + ("match" to number)
        }
    }
    // A numeric-only entry from a second account adds no information if
    // this number already has a named contact.
    val named = result.keys.filter { it.second.isNotEmpty() }.mapTo(mutableSetOf()) { it.first }
    return result.filterKeys { (number, name) -> name.isNotEmpty() || number !in named }.values.toList()
}

// Only resolve display labels. Never rewrite a number used for dialing, linking or history.
internal class ContactNames(numbers: Collection<String>, private val country: String?) {
    private val targets = numbers.mapNotNull(::phoneNumber).distinct()
    private val byKey = targets.flatMap { number -> keys(number, null).map { it to number } }
        .groupBy({ it.first }, { it.second })
    private val matches = mutableMapOf<String, Pair<Long, String>?>()

    private fun keys(number: String, normalized: String?): Set<String> {
        val international = when {
            number.startsWith("+") -> null
            normalized?.startsWith("+") == true -> phoneNumber(normalized)
            country != null && number.length >= 7 ->
                runCatching { PhoneNumberUtils.formatNumberToE164(number, country) }.getOrNull()
            else -> null
        }
        return setOfNotNull(number, international)
    }

    fun add(contactId: Long, name: String?, raw: String?, normalized: String?) {
        val number = phoneNumber(raw) ?: return
        val label = name?.trim()?.replace(nameSpaces, " ").orEmpty()
        if (label.isBlank() || phoneNumber(label) != null) return
        for (key in keys(number, normalized)) {
            for (target in byKey[key].orEmpty()) {
                val current = matches[target]
                if (target !in matches) {
                    matches[target] = contactId to label
                } else if (current != null && nameKey(current.second) != nameKey(label)) {
                    // Once ambiguous, another copy must not undo the conflict.
                    matches[target] = null
                }
            }
        }
    }

    fun result(): Map<String, String> = matches.mapNotNull { (number, hit) ->
        hit?.second?.takeIf { it.isNotBlank() && phoneNumber(it) == null }?.let { number to it }
    }.toMap()
}

internal typealias DeviceRow = Map<String, Any?>

// SMS sender IDs are safe for read-only grouping, but incoming group MMS
// must stay separate even if two rows carry the same sender label.
internal fun previewId(row: DeviceRow, normalize: (String) -> String): String {
    (row["number"] as? String)?.let { return normalize(it) }
    val label = row["label"] as? String
    if (row["source"] == "SMS" && !label.isNullOrBlank()) return "sender-$label"
    return requireNotNull(row["id"] as? String)
}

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
        val name = c.getString(2)?.takeIf { it.isNotBlank() } ?: number
        val row = c.getLong(0)
        mapOf("id" to row, "name" to name, "number" to number,
            "token" to fingerprint("$row", c.getString(1) ?: return@rows null, name, number))
    }

    // One projection per screen refresh, no per-message provider queries or saved cache.
    fun contactNames(numbers: List<String>, country: String?): Map<String, String> {
        if (numbers.isEmpty()) return emptyMap()
        require(numbers.size <= 1080)
        val index = ContactNames(numbers, country)
        val fields = arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME, Phone.NUMBER, Phone.NORMALIZED_NUMBER)
        resolver.query(Phone.CONTENT_URI, fields, null, null, null)?.use { c ->
            while (c.moveToNext()) {
                if (!c.isNull(0)) index.add(c.getLong(0), c.getString(1), c.getString(2), c.getString(3))
            }
        }
        return index.result()
    }

    // Use E.164 only for comparing histories, never for outgoing destinations.
    // Short codes, unknown countries and invalid numbers keep their exact identity.
    fun canonical(number: String, country: String?): String =
        if (country == null || number.length < 7 || number.startsWith("+")) number
        else runCatching { PhoneNumberUtils.formatNumberToE164(number, country) }.getOrNull() ?: number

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

    fun texts(addressesOnly: Boolean = false): List<DeviceRow> {
        val sms = rows(Telephony.Sms.CONTENT_URI, "_id address date type body status", "date DESC",
            where = "type IN (1,2,4,5,6)") { c ->
            mapOf("id" to "sms-${c.getLong(0)}", "number" to phoneNumber(c.getString(1)),
                "label" to c.getString(1), "time" to c.getLong(2), "type" to c.getInt(3),
                "body" to if (addressesOnly) null else c.getString(4)?.take(8192), "status" to if (c.isNull(5)) null else c.getInt(5), "source" to "SMS")
        }
        // Some ROMs expose SMS but reject MMS or its part provider.
        val mms = runCatching { multimedia(addressesOnly) }.getOrDefault(emptyList())
        return (sms + mms).sortedByDescending { it["time"] as Long }
    }

    private fun multimedia(addressesOnly: Boolean) = rows(Telephony.Mms.CONTENT_URI, "_id date msg_box", "date DESC", 80,
            "msg_box IN (1,2,4,5,6)") { c ->
            val id = c.getLong(0)
            val box = c.getInt(2)
            val addresses = rows(Uri.parse("content://mms/$id/addr"), "address type", limit = 100) {
                mapOf("address" to it.getString(0), "kind" to it.getInt(1))
            }
            // Gelen MMS alıcı listesi grup içerebilir. Tek kişiye otomatik yanıt verme.
            val address = addresses.filter { it["kind"] == if (box == 1) 137 else 151 }
                .singleOrNull()?.get("address") as? String
            val parts = if (addressesOnly) emptyList() else rows(Uri.parse("content://mms/$id/part"), "ct text _id", limit = 32) {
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
}
