package `in`.beyondrep.app.widgets

import java.text.NumberFormat
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Display formatting for widget values. Missing input is always [MISSING], never zero. */
object Format {
    const val MISSING = "—"
    private const val LB_PER_KG = 2.20462

    fun duration(minutes: Int?): String {
        if (minutes == null) return MISSING
        val h = minutes / 60
        val m = minutes % 60
        return if (h > 0) "${h}h ${m}m" else "${m}m"
    }

    fun count(n: Number?, locale: Locale = Locale.getDefault()): String {
        if (n == null) return MISSING
        val f = NumberFormat.getInstance(locale)
        f.maximumFractionDigits = 0
        return f.format(n)
    }

    fun weight(kg: Double?, unit: LoadUnit, locale: Locale = Locale.getDefault()): String {
        if (kg == null) return MISSING
        val f = NumberFormat.getInstance(locale)
        f.minimumFractionDigits = 1
        f.maximumFractionDigits = 1
        return when (unit) {
            LoadUnit.KG -> "${f.format(kg)} kg"
            LoadUnit.LB -> "${f.format(kg * LB_PER_KG)} lb"
        }
    }

    fun volume(v: Long?, unit: LoadUnit, locale: Locale = Locale.getDefault()): String {
        if (v == null) return MISSING
        return "${count(v, locale)} ${if (unit == LoadUnit.LB) "lb" else "kg"}"
    }

    fun clock(at: Instant, zone: ZoneId, uses24h: Boolean): String {
        val pattern = if (uses24h) "HH:mm" else "h:mm a"
        return DateTimeFormatter.ofPattern(pattern, Locale.US).withZone(zone).format(at)
    }
}
