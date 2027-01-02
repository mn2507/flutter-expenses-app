package com.example.expense_tracker

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class SpeechTest {
    private fun closest(own: String, vararg languages: String) = Speech.closest(Locale.forLanguageTag(own), languages.toList())

    @Test fun `a language the recognizer lacks is heard as the same one of another country`() {
        assertEquals("en-GB", closest("en-MY", "de-DE", "en-US", "en-GB"))
        assertEquals("en-US", closest("en-MY", "de-DE", "en-US"))
        assertEquals("en-US", closest("en-US", "en-GB", "en-US"))
        assertEquals("es-ES", closest("es-PE", "en-US", "es-ES"))
        assertEquals("pt-BR", closest("pt-AO", "pt-BR"))
        assertNull(closest("ms-MY", "en-US", "id-ID"))
    }
}
