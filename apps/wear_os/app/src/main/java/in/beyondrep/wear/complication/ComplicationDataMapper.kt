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

/** The monochrome images a complication can carry: the app logo (open app) and Train. */
class ComplicationIcons(val logo: Icon, val train: Icon) {
    companion object {
        fun from(context: Context) = ComplicationIcons(
            Icon.createWithResource(context, R.drawable.ic_complication_logo),
            Icon.createWithResource(context, R.drawable.ic_complication_train),
        )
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
    /** The gauge colour of a kind: energy mint, training lime (Performance V2 dark). */
    fun rampColor(kind: WatchWidgetKind): Int =
        (if (kind == WatchWidgetKind.ENERGY) MetricColor.ENERGY else MetricColor.TRAINING).argb.toInt()

    fun toData(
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
        return when (type) {
            ComplicationType.SHORT_TEXT -> ShortTextComplicationData.Builder(plain(content.short), description)
                .setTapAction(tap).build()
            ComplicationType.LONG_TEXT -> LongTextComplicationData.Builder(plain(content.long), description)
                .setTapAction(tap).build()
            ComplicationType.RANGED_VALUE -> {
                val gauge = content.gauge
                if (gauge == null || gauge.max <= 0) {
                    NoDataComplicationData(
                        RangedValueComplicationData.Builder(RangedValueComplicationData.PLACEHOLDER, 0f, 100f, description)
                            .setText(plain(WatchWidgetContent.MISSING)).setTapAction(tap).build(),
                    )
                } else {
                    RangedValueComplicationData.Builder(
                        gauge.value.coerceIn(0, gauge.max).toFloat(), 0f, gauge.max.toFloat(), description,
                    )
                        .setText(plain(content.short))
                        .setColorRamp(ColorRamp(intArrayOf(rampColor, rampColor), false))
                        .setTapAction(tap)
                        .build()
                }
            }
            ComplicationType.MONOCHROMATIC_IMAGE -> MonochromaticImageComplicationData.Builder(
                MonochromaticImage.Builder(icons.train).build(), description,
            ).setTapAction(tap).build()
            else -> null
        }
    }

    private fun plain(text: String): ComplicationText = PlainComplicationText.Builder(text).build()
}
