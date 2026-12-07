package `in`.beyondrep.wear.complication

import android.app.PendingIntent
import android.content.Context
import android.graphics.drawable.Icon
import androidx.wear.watchface.complications.data.ColorRamp
import androidx.wear.watchface.complications.data.ComplicationData
import androidx.wear.watchface.complications.data.ComplicationText
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.LongTextComplicationData
import androidx.wear.watchface.complications.data.MonochromaticImage
import androidx.wear.watchface.complications.data.MonochromaticImageComplicationData
import androidx.wear.watchface.complications.data.NoDataComplicationData
import androidx.wear.watchface.complications.data.PlainComplicationText
import androidx.wear.watchface.complications.data.RangedValueComplicationData
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import `in`.beyondrep.wear.R
import `in`.beyondrep.wear.core.complication.ComplicationContent
import `in`.beyondrep.wear.core.complication.WatchWidgetContent
import `in`.beyondrep.wear.core.complication.WatchWidgetKind
import `in`.beyondrep.wear.core.look.MetricColor

/**
 * The monochrome images a complication can carry: the app logo (open app), Train, and one per
 * kind, so a face shows what a number is (a bare "1,337" says nothing).
 */
class ComplicationIcons(val logo: Icon, val train: Icon, private val kinds: Map<WatchWidgetKind, Icon>) {
    fun of(kind: WatchWidgetKind): Icon = kinds.getValue(kind)

    companion object {
        fun from(context: Context) = ComplicationIcons(
            Icon.createWithResource(context, R.drawable.ic_complication_logo),
            Icon.createWithResource(context, R.drawable.ic_complication_train),
            WatchWidgetKind.entries.associateWith { Icon.createWithResource(context, drawable(it)) },
        )

        /** The icon of a kind; the Apple Watch uses the matching SF Symbols (ComplicationLook). */
        fun drawable(kind: WatchWidgetKind): Int = when (kind) {
            WatchWidgetKind.ENERGY -> R.drawable.ic_complication_energy
            WatchWidgetKind.NEXT_WORKOUT, WatchWidgetKind.TRAIN -> R.drawable.ic_complication_train
            WatchWidgetKind.WEEKLY -> R.drawable.ic_complication_weekly
            WatchWidgetKind.SLEEP -> R.drawable.ic_complication_sleep
            WatchWidgetKind.RESTING_HR -> R.drawable.ic_complication_resting_hr
            WatchWidgetKind.HRV -> R.drawable.ic_complication_hrv
            WatchWidgetKind.STEPS -> R.drawable.ic_complication_steps
            WatchWidgetKind.ACTIVE_KCAL -> R.drawable.ic_complication_active_kcal
            WatchWidgetKind.RECOVERY -> R.drawable.ic_complication_recovery
        }
    }
}

/**
 * Core [ComplicationContent] to the Wear complication type a face asked for. Missing is "—",
 * never 0: a `RANGED_VALUE` without a gauge is [NoDataComplicationData] whose placeholder is a
 * `RANGED_VALUE` with the library's reserved [RangedValueComplicationData.PLACEHOLDER] value and
 * "—" text. A placeholder is always of the requested type: the data source service rejects any
 * other with an exception that ends the process. Health values are not redacted on Wear (owner
 * decision 2026-12-05).
 */
object ComplicationDataMapper {
    /** The gauge colour of a kind: energy mint, training copper (Performance V2 dark). */
    fun rampColor(kind: WatchWidgetKind): Int =
        (if (kind == WatchWidgetKind.ENERGY) MetricColor.ENERGY else MetricColor.TRAINING).argb.toInt()

    fun toData(
        kind: WatchWidgetKind,
        content: ComplicationContent,
        type: ComplicationType,
        tap: PendingIntent,
        icons: ComplicationIcons,
        rampColor: Int,
    ): ComplicationData? {
        val description = plain(content.description)
        if (content.state == ComplicationContent.State.OPEN_APP) {
            val logo = MonochromaticImage.Builder(icons.logo).build()
            return when (type) {
                ComplicationType.SHORT_TEXT -> ShortTextComplicationData.Builder(ComplicationText.EMPTY, description)
                    .setMonochromaticImage(logo).setTapAction(tap).build()
                ComplicationType.LONG_TEXT -> LongTextComplicationData.Builder(plain(content.long), description)
                    .setMonochromaticImage(logo).setTapAction(tap).build()
                ComplicationType.MONOCHROMATIC_IMAGE -> MonochromaticImageComplicationData.Builder(logo, description)
                    .setTapAction(tap).build()
                ComplicationType.RANGED_VALUE -> NoDataComplicationData(
                    RangedValueComplicationData.Builder(RangedValueComplicationData.PLACEHOLDER, 0f, 100f, description)
                        .setMonochromaticImage(logo).setTapAction(tap).build(),
                )
                else -> null
            }
        }
        val icon = MonochromaticImage.Builder(icons.of(kind)).build()
        return when (type) {
            ComplicationType.SHORT_TEXT -> ShortTextComplicationData.Builder(plain(content.short), description)
                .setMonochromaticImage(icon).setTapAction(tap).build()
            ComplicationType.LONG_TEXT -> LongTextComplicationData.Builder(plain(content.long), description)
                .setMonochromaticImage(icon).setTapAction(tap).build()
            ComplicationType.RANGED_VALUE -> {
                val gauge = content.gauge
                if (gauge == null || gauge.max <= 0) {
                    NoDataComplicationData(
                        RangedValueComplicationData.Builder(RangedValueComplicationData.PLACEHOLDER, 0f, 100f, description)
                            .setText(plain(WatchWidgetContent.MISSING)).setMonochromaticImage(icon).setTapAction(tap).build(),
                    )
                } else {
                    RangedValueComplicationData.Builder(
                        gauge.value.coerceIn(0, gauge.max).toFloat(), 0f, gauge.max.toFloat(), description,
                    )
                        .setText(plain(content.short))
                        .setMonochromaticImage(icon)
                        .setColorRamp(ColorRamp(intArrayOf(rampColor, rampColor), false))
                        .setTapAction(tap)
                        .build()
                }
            }
            ComplicationType.MONOCHROMATIC_IMAGE -> MonochromaticImageComplicationData.Builder(
                MonochromaticImage.Builder(icons.of(kind)).build(), description,
            ).setTapAction(tap).build()
            else -> null
        }
    }

    private fun plain(text: String): ComplicationText = PlainComplicationText.Builder(text).build()
}
