package com.mesajmerkezi.mesaj_merkezi

import org.junit.Assert.*
import org.junit.Test

class DevicePreviewTest {
    @Test
    fun `numbers are normalized only for comparison and SMS sender labels stay read only`() {
        val row = mapOf("source" to "SMS", "id" to "sms-3", "number" to "5550100")
        assertEquals("+15550100", previewId(row) { "+1$it" })
        assertEquals("5550100", row["number"])
        val sender = row - "number" + ("label" to "Service")
        assertEquals("sender-Service", previewId(sender) { error("no number") })
        val group = sender + ("source" to "MMS") + ("id" to "mms-2")
        assertEquals("mms-2", previewId(group) { error("no number") })
        assertEquals("sms-3", previewId(sender - "label") { error("no number") })
    }
}
