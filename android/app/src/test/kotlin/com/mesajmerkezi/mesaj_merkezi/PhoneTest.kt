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
    @Test fun resolveOnlyCompleteNumbersAndRespectAmbiguousContacts() {
        val names = ContactNames(listOf("+12025550144", "5550144", "55543"), null)
        names.add(1, "Nora", "(202) 555-0144", "+12025550144")
        names.add(1, "Nora", "+1 202 555 0144", null)
        names.add(3, "Other", "+44 20 555 0144", null)
        assertEquals(mapOf("+12025550144" to "Nora"), names.result())
        names.add(2, "  NORA ", "+12025550144", null)
        names.add(3, "+12025550144", "+12025550144", null)
        assertEquals(mapOf("+12025550144" to "Nora"), names.result())
        names.add(4, "Ben", "+12025550144", null)
        names.add(1, "Nora", "+12025550144", null)
        assertTrue(names.result().isEmpty())
    }

    @Test fun triplesCollapseAndPreserveLinkedRowWithoutMergingDifferentPeople() {
        fun row(token: String, name: String = "Ada", number: String = "+40215550123") =
            mapOf("token" to token, "name" to name, "number" to number)
        val rows = listOf(row("1"), row("2", " ADA "), row("3", number = "0215550123"),
            row("4", "Ben"), row("5", number = "+40215550124"), row("6", "+40215550123"))
        val contacts = distinctContacts(rows, setOf("3")) { if (it.startsWith("0")) "+4$it" else it }
        assertEquals(listOf("3", "4", "5"), contacts.map { it["token"] })
        assertEquals("0215550123", contacts.first()["number"])
        assertEquals("+40215550123", contacts.first()["match"])
    }

    @Test fun simRegionCanResolveNationalFormatsInBothDirections() {
        val names = ContactNames(listOf("+40215550123", "0215550124"), "RO")
        names.add(1, "Ada", "021 555 0123", null)
        names.add(2, "Ben", "+40 21 555 0124", null)
        assertEquals(mapOf("+40215550123" to "Ada", "0215550124" to "Ben"), names.result())
    }

    @Test fun unknownCountryDoesNotGuessOrReplaceUnknownNumbers() {
        val names = ContactNames(listOf("+40215550123", "5550100", "5550101"), null)
        names.add(1, "Ada", "021 555 0123", null)
        names.add(2, " ", "5550100", null)
        names.add(3, "5550101", "5550101", null)
        assertTrue(names.result().isEmpty())
    }

    @Test fun multipartRequiresAllResults() {
        val prefs = context.getSharedPreferences("sms-results", Context.MODE_PRIVATE)
        prefs.edit().clear().putString("id","batch").putInt("parts",2).putInt("0",1).commit()
        assertEquals("unknown", TextResult.status(context,"other"))
        assertEquals("pending", TextResult.status(context,"batch"))
        TextResult().onReceive(context, android.content.Intent().setData(
            android.net.Uri.parse("onechat-sms://delivery/batch/1")))
        assertEquals("pending", TextResult.status(context,"batch"))
        prefs.edit().putInt("1",1).commit()
        assertEquals("sent", TextResult.status(context,"batch"))
        prefs.edit().putInt("1",-1).commit()
        assertEquals("failed", TextResult.status(context,"batch"))
    }
}
