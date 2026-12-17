package com.mesajmerkezi.mesaj_merkezi

import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.core.graphics.drawable.IconCompat
import androidx.core.graphics.drawable.toBitmap
import java.io.File

/**
 * Hub.io üzerinde kullanılır. Fotoğraf yalnızca onu taşıyan mesaja aittir.
 * İsimle kişi eşleştirme yok. Geçici küçük resimler yedeklere girmez.
 */
internal class SenderPhotos(private val context: Context) {
    private val dir = File(context.cacheDir, "group-senders")
    private val safeId = Regex("[A-Za-z0-9_-]{1,128}")
    private val files by lazy {
        dir.listFiles().orEmpty().filter { it.extension == "png" && safeId.matches(it.name.substringBefore('.')) }
            .sortedBy { it.lastModified() }.associateByTo(linkedMapOf()) { it.name.substringBefore('.') }
    }

    fun path(id: String): String? = files[id]?.absolutePath

    // Ardışık adaşların farklı fotoğraflarını arayüzde tek balonda birleştirme.
    fun token(id: String): String? = files[id]?.nameWithoutExtension?.substringAfter('.')

    fun remove(id: String) {
        files.remove(id)?.delete()
    }

    fun prune(db: SQLiteDatabase) {
        if (files.isEmpty()) return
        val ids = files.keys.toTypedArray()
        val marks = ids.joinToString(",") { "?" }
        val retained = db.rawQuery("SELECT id FROM messages WHERE deleted = 0 AND id IN ($marks)", ids)
            .use { c -> buildSet { while (c.moveToNext()) add(c.getString(0)) } }
        for (id in ids) if (id !in retained) remove(id)
    }

    fun save(id: String, message: CapturedMessage, pkg: String): Boolean {
        if (!safeId.matches(id) || files[id]?.exists() == true) return false
        val partial = File(dir, "pending.tmp")
        try {
            val bitmap = message.senderThumbnail?.let { decode(it) }
                ?: message.senderIcon?.let { thumbnail(it, pkg) } ?: return false
            dir.mkdirs()
            val hash = java.security.MessageDigest.getInstance("SHA-256")
            val output = java.security.DigestOutputStream(partial.outputStream(), hash)
            if (!output.use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }) return false
            val token = android.util.Base64.encodeToString(hash.digest().copyOf(12),
                android.util.Base64.URL_SAFE or android.util.Base64.NO_WRAP or android.util.Base64.NO_PADDING)
            val target = File(dir, "$id.$token.png")
            if (!partial.renameTo(target)) return false
            files[id] = target
            while (files.size > 512) remove(files.keys.first())
            return true
        } catch (_: Exception) {
            return false
        } finally {
            partial.delete()
        }
    }

    private fun thumbnail(icon: IconCompat, pkg: String): Bitmap? {
        return when (icon.type) {
            IconCompat.TYPE_BITMAP, IconCompat.TYPE_ADAPTIVE_BITMAP ->
                icon.loadDrawable(context)?.toBitmap(96, 96, Bitmap.Config.ARGB_8888)
            IconCompat.TYPE_URI, IconCompat.TYPE_URI_ADAPTIVE_BITMAP -> {
                val uri = icon.uri ?: return null
                if (!MediaCache.isForeignContent(context, uri)) return null
                val authority = uri.authority ?: return null
                if (context.packageManager.resolveContentProvider(authority, 0)?.packageName != pkg) return null
                val bytes = context.contentResolver.openInputStream(uri)?.use { input ->
                    val output = java.io.ByteArrayOutputStream()
                    val buffer = ByteArray(8192)
                    while (true) {
                        val n = input.read(buffer)
                        if (n <= 0) break
                        if (output.size() + n > 524288) return null
                        output.write(buffer, 0, n)
                    }
                    output.toByteArray()
                } ?: return null
                decode(bytes)
            }
            else -> null
        }
    }

    private fun decode(bytes: ByteArray): Bitmap? {
        if (bytes.size !in 1..524288) return null
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        if (bounds.outWidth !in 1..2048 || bounds.outHeight !in 1..2048) return null
        val options = BitmapFactory.Options().apply {
            inSampleSize = maxOf(1, maxOf(bounds.outWidth, bounds.outHeight) / 96)
        }
        val source = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        return Bitmap.createScaledBitmap(source, 96, 96, true)
    }
}
