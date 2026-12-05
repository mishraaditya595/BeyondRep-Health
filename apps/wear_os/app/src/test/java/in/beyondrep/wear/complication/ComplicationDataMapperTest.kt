package `in`.beyondrep.wear.complication

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.wear.watchface.complications.data.ComplicationText
import androidx.wear.watchface.complications.data.ComplicationType
import androidx.wear.watchface.complications.data.LongTextComplicationData
import androidx.wear.watchface.complications.data.MonochromaticImageComplicationData
import androidx.wear.watchface.complications.data.NoDataComplicationData
import androidx.wear.watchface.complications.data.RangedValueComplicationData
import androidx.wear.watchface.complications.data.ShortTextComplicationData
import `in`.beyondrep.wear.core.complication.ComplicationContent
import `in`.beyondrep.wear.core.complication.WatchLink
import `in`.beyondrep.wear.core.complication.WatchWidgetContent
import `in`.beyondrep.wear.core.complication.WatchWidgetKind
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.time.Instant
import java.time.ZoneId
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/** Complication content to Wear `ComplicationData`, with the full_day values of the golden cases. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34])
class ComplicationDataMapperTest {
    private val context = ApplicationProvider.getApplicationContext<Context>()
    private val now = Instant.parse("2026-12-08T14:00:00Z")
    private val zone = ZoneId.of("America/New_York")
    private val fullDay = ComplicationPreview.snapshot(now, zone)
    private val icons = ComplicationIcons.from(context)

    private fun content(kind: WatchWidgetKind, withHealth: Boolean = true): ComplicationContent =
        WatchWidgetContent.content(kind, if (withHealth) fullDay else fullDay.copy(health = null), now, zone)

    private fun map(kind: WatchWidgetKind, content: ComplicationContent, type: ComplicationType) =
        ComplicationDataMapper.toData(content, type, routeIntent(context, content.link), icons, ComplicationDataMapper.rampColor(kind))

    private fun text(value: ComplicationText?): String? = value?.getTextAt(context.resources, now)?.toString()

    @Test
    fun shortTextOfEnergyHasTheScoreAndADescription() {
        val data = assertIs<ShortTextComplicationData>(
            map(WatchWidgetKind.ENERGY, content(WatchWidgetKind.ENERGY), ComplicationType.SHORT_TEXT))
        assertEquals("72", text(data.text))
        assertEquals("Energy 72 · Good", text(data.contentDescription))
        assertNotNull(data.tapAction)
    }

    @Test
    fun rangedValueEnergyIsTheScoreOf100() {
        val data = assertIs<RangedValueComplicationData>(
            map(WatchWidgetKind.ENERGY, content(WatchWidgetKind.ENERGY), ComplicationType.RANGED_VALUE))
        assertEquals(72f, data.value)
        assertEquals(0f, data.min)
        assertEquals(100f, data.max)
        assertEquals("72", text(data.text))
        assertNotNull(data.colorRamp)
    }

    @Test
    fun rangedValueIsAbsentForAMissingValue() {
        val data = assertIs<NoDataComplicationData>(
            map(WatchWidgetKind.ENERGY, content(WatchWidgetKind.ENERGY, withHealth = false), ComplicationType.RANGED_VALUE))
        val placeholder = assertIs<ShortTextComplicationData>(data.placeholder)
        assertEquals("—", text(placeholder.text))
        assertEquals("Energy not available", text(placeholder.contentDescription))
    }

    @Test
    fun shortTextOfAMissingValueIsADashNeverZero() {
        val data = assertIs<ShortTextComplicationData>(
            map(WatchWidgetKind.SLEEP, content(WatchWidgetKind.SLEEP, withHealth = false), ComplicationType.SHORT_TEXT))
        assertEquals("—", text(data.text))
        assertEquals("Sleep not available", text(data.contentDescription))
    }

    @Test
    fun longTextNextWorkoutShowsItsPosition() {
        val data = assertIs<LongTextComplicationData>(
            map(WatchWidgetKind.NEXT_WORKOUT, content(WatchWidgetKind.NEXT_WORKOUT), ComplicationType.LONG_TEXT))
        assertEquals("Upper A · 2 of 4", text(data.text))
        assertEquals("Upper A · 2 of 4", text(data.contentDescription))
    }

    @Test
    fun monochromaticImageTrainHasATapAction() {
        val train = content(WatchWidgetKind.TRAIN)
        assertEquals(WatchLink.TRAIN, train.link)
        val data = assertIs<MonochromaticImageComplicationData>(
            map(WatchWidgetKind.TRAIN, train, ComplicationType.MONOCHROMATIC_IMAGE))
        assertNotNull(data.tapAction)
        assertEquals("Train", text(data.contentDescription))
    }

    @Test
    fun openAppContentCarriesTheLogoAndOpenBeyondRep() {
        val open = WatchWidgetContent.content(WatchWidgetKind.ENERGY, null, now, zone)
        val short = assertIs<ShortTextComplicationData>(map(WatchWidgetKind.ENERGY, open, ComplicationType.SHORT_TEXT))
        assertNotNull(short.monochromaticImage)
        assertEquals("Open BeyondRep", text(short.contentDescription))
        assertNotNull(short.tapAction)
        val long = assertIs<LongTextComplicationData>(map(WatchWidgetKind.ENERGY, open, ComplicationType.LONG_TEXT))
        assertEquals("Open BeyondRep", text(long.text))
        assertNotNull(long.monochromaticImage)
    }

    @Test
    fun anUnsupportedTypeGivesNothing() {
        assertNull(map(WatchWidgetKind.STEPS, content(WatchWidgetKind.STEPS), ComplicationType.SMALL_IMAGE))
    }
}
