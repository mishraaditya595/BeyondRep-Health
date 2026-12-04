package `in`.beyondrep.app.widgets

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.time.ZoneId
import java.util.Locale

class FormatTest {
    @Test
    fun durationFormats() {
        assertEquals("7h 15m", Format.duration(435))
        assertEquals("45m", Format.duration(45))
        assertEquals("—", Format.duration(null))
    }

    @Test
    fun asOfTwelveHour() {
        val at = Instant.parse("2026-12-04T03:12:00Z")
        val zone = ZoneId.of("Asia/Kolkata")
        assertEquals("8:42 AM", Format.clock(at, zone, false))
        assertEquals("08:42", Format.clock(at, zone, true))
    }

    @Test
    fun volumeInPounds() {
        assertEquals("18,500 lb", Format.volume(18500, LoadUnit.LB, Locale.US))
        assertEquals("—", Format.volume(null, LoadUnit.KG, Locale.US))
    }

    @Test
    fun weightOneDecimal() {
        assertEquals("78.4 kg", Format.weight(78.4, LoadUnit.KG, Locale.US))
        assertEquals("172.8 lb", Format.weight(78.4, LoadUnit.LB, Locale.US))
        assertEquals("—", Format.weight(null, LoadUnit.KG, Locale.US))
    }

    @Test
    fun countGroups() {
        assertEquals("12,345", Format.count(12345, Locale.US))
        assertEquals("—", Format.count(null, Locale.US))
    }
}
