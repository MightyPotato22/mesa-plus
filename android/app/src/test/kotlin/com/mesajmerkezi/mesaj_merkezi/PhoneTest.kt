package com.mesajmerkezi.mesaj_merkezi

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class PhoneTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    @Test fun exactNumberOnly() {
        assertEquals("+40123456789", phoneNumber("+40 (123) 456-789"))
        assertNotEquals(phoneNumber("0712345678"), phoneNumber("+40712345678"))
        listOf("tel:5551234", "555;123", "*123#", "555,123", "-1", "555\n222", "Alice", "", null)
            .forEach { assertNull(phoneNumber(it)) }
    }
    @Test fun contactLinkIncludesLookupAndNumber() {
        val a = fingerprint("1","a","Bob","5551234")
        assertNotEquals(a, fingerprint("1","b","Bob","5551234"))
        assertNotEquals(a, fingerprint("1","a","Bob","5551235"))
        assertNotEquals(a, fingerprint("1a","Bob","5551234"))
    }
    @Test fun multipartRequiresAllResults() {
        val prefs = context.getSharedPreferences("sms-results", Context.MODE_PRIVATE)
        prefs.edit().clear().putString("id","batch").putInt("parts",2).putInt("0",1).commit()
        assertEquals("unknown", TextResult.status(context,"other"))
        assertEquals("pending", TextResult.status(context,"batch"))
        prefs.edit().putInt("1",1).commit()
        assertEquals("sent", TextResult.status(context,"batch"))
        prefs.edit().putInt("1",-1).commit()
        assertEquals("failed", TextResult.status(context,"batch"))
    }
}
