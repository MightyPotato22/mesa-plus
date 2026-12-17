package com.mesajmerkezi.mesaj_merkezi

import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.util.zip.ZipInputStream

/** Arşiv yollarını diskte kullanma. Medya dahil açılan toplam veri de sınırlıdır. */
internal class MigrationFiles {
    private var remaining = 8 * 1024 * 1024
    private var scanned = 32 * 1024 * 1024
    private var entries = 0
    val files = mutableListOf<ByteArray>()
    private val buffer = ByteArray(16384)

    fun add(stream: InputStream) {
        val input = BufferedInputStream(stream)
        input.mark(4)
        val zip = input.read() == 80 && input.read() == 75
        input.reset()
        if (!zip) {
            read(input, true)
            return
        }
        ZipInputStream(input).use { archive ->
            while (true) {
                val entry = archive.nextEntry ?: break
                require(++entries <= 500)
                val leaf = entry.name.substringAfterLast('/').lowercase()
                val supported = leaf.endsWith(".txt") || leaf == "result.json" ||
                    leaf.matches(Regex("message_?[0-9]*[.]json"))
                read(archive, supported && !entry.isDirectory)
            }
        }
    }

    private fun read(input: InputStream, keep: Boolean) {
        val output = if (keep) ByteArrayOutputStream() else null
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            scanned -= n
            require(scanned >= 0)
            if (output != null) {
                remaining -= n
                require(remaining >= 0 && output.size() + n <= 2097152)
                output.write(buffer, 0, n)
            }
        }
        if (output != null) {
            require(files.size < 30)
            files.add(output.toByteArray())
        }
    }
}
