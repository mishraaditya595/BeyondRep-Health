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
import `in`.beyondrep.wear.R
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
import kotlin.test.assertTrue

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
        ComplicationDataMapper.toData(kind, content, type, routeIntent(context, content.link), icons, ComplicationDataMapper.rampColor(kind))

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
        // The placeholder has the requested type, else the data source service throws and the process ends.
        val placeholder = assertIs<RangedValueComplicationData>(data.placeholder)
        assertEquals(RangedValueComplicationData.PLACEHOLDER, placeholder.value)
        assertEquals("—", text(placeholder.text))
        assertEquals("Energy not available", text(placeholder.contentDescription))
        assertNotNull(placeholder.tapAction)
        assertNotNull(data.tapAction)
    }

    @Test
    fun openAppRangedValueIsAPlaceholderOfTheRequestedType() {
        val open = WatchWidgetContent.content(WatchWidgetKind.RECOVERY, null, now, zone)
        val data = assertIs<NoDataComplicationData>(map(WatchWidgetKind.RECOVERY, open, ComplicationType.RANGED_VALUE))
        val placeholder = assertIs<RangedValueComplicationData>(data.placeholder)
        assertEquals(RangedValueComplicationData.PLACEHOLDER, placeholder.value)
        assertNotNull(placeholder.monochromaticImage)
        assertEquals("Open BeyondRep", text(placeholder.contentDescription))
        assertNotNull(placeholder.tapAction)
    }

    /** The manifest's SUPPORTED_TYPES per kind (pinned by tool/test_wear_complications_config.py). */
    private val declared = mapOf(
        WatchWidgetKind.ENERGY to listOf(ComplicationType.SHORT_TEXT, ComplicationType.LONG_TEXT, ComplicationType.RANGED_VALUE),
        WatchWidgetKind.NEXT_WORKOUT to listOf(ComplicationType.SHORT_TEXT, ComplicationType.LONG_TEXT),
        WatchWidgetKind.TRAIN to listOf(ComplicationType.SHORT_TEXT, ComplicationType.MONOCHROMATIC_IMAGE),
        WatchWidgetKind.WEEKLY to listOf(ComplicationType.SHORT_TEXT, ComplicationType.LONG_TEXT, ComplicationType.RANGED_VALUE),
        WatchWidgetKind.SLEEP to listOf(ComplicationType.SHORT_TEXT, ComplicationType.LONG_TEXT),
        WatchWidgetKind.RESTING_HR to listOf(ComplicationType.SHORT_TEXT),
        WatchWidgetKind.HRV to listOf(ComplicationType.SHORT_TEXT),
        WatchWidgetKind.STEPS to listOf(ComplicationType.SHORT_TEXT),
        WatchWidgetKind.ACTIVE_KCAL to listOf(ComplicationType.SHORT_TEXT),
        WatchWidgetKind.RECOVERY to listOf(ComplicationType.SHORT_TEXT, ComplicationType.LONG_TEXT, ComplicationType.RANGED_VALUE),
    )

    /**
     * Every kind, declared type and state (value, missing, open app) gives data the data source
     * service accepts: the requested type or NO_DATA, a NO_DATA placeholder of the requested type,
     * and a ranged value within its range or the reserved placeholder value. Mirrors the checks in
     * ComplicationDataSourceService and RangedValueComplicationData.validate.
     */
    @Test
    fun everyKindTypeAndStateMatchesTheRequestedType() {
        val empty = fullDay.copy(health = null, today = null, training = null)
        val states = mapOf("value" to fullDay, "missing" to empty, "open app" to null)
        assertEquals(WatchWidgetKind.entries.toSet(), declared.keys)
        for ((kind, types) in declared) for (type in types) for ((state, snapshot) in states) {
            val where = "$kind $type $state"
            val content = WatchWidgetContent.content(kind, snapshot, now, zone)
            val data = assertNotNull(map(kind, content, type), where)
            assertTrue(data.type == type || data.type == ComplicationType.NO_DATA, "$where gave ${data.type}")
            val shown = if (data is NoDataComplicationData) data.placeholder else data
            if (shown != null) assertEquals(type, shown.type, "$where placeholder")
            assertNotNull(data.tapAction, "$where tap")
            if (shown is RangedValueComplicationData) {
                assertTrue(shown.min <= shown.max, where)
                assertTrue(shown.value == RangedValueComplicationData.PLACEHOLDER || shown.value in shown.min..shown.max, where)
                assertTrue(shown.text != null || shown.monochromaticImage != null || shown.title != null, where)
            }
        }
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

    /**
     * A bare number says nothing on a watch face (owner report 2026-12-07): every text and ranged
     * complication with a value, or with a missing one, carries its kind's icon so the face can
     * show what the number is.
     */
    @Test
    fun everyTextAndRangedComplicationCarriesItsKindIcon() {
        val empty = fullDay.copy(health = null, today = null, training = null)
        val textTypes = setOf(ComplicationType.SHORT_TEXT, ComplicationType.LONG_TEXT, ComplicationType.RANGED_VALUE)
        for ((kind, types) in declared) for (type in types.filter { it in textTypes }) {
            for ((state, snapshot) in mapOf("value" to fullDay, "missing" to empty)) {
                val where = "$kind $type $state"
                val data = assertNotNull(map(kind, WatchWidgetContent.content(kind, snapshot, now, zone), type), where)
                val shown = if (data is NoDataComplicationData) assertNotNull(data.placeholder, where) else data
                val image = when (shown) {
                    is ShortTextComplicationData -> shown.monochromaticImage
                    is LongTextComplicationData -> shown.monochromaticImage
                    is RangedValueComplicationData -> shown.monochromaticImage
                    else -> null
                }
                assertNotNull(image, "$where has no icon")
            }
        }
    }

    @Test
    fun eachHealthKindHasItsOwnIcon() {
        val health = WatchWidgetKind.entries.filter { WatchWidgetContent.isHealth(it) }
        val drawables = health.map { ComplicationIcons.drawable(it) }
        assertEquals(health.size, drawables.toSet().size, "health kinds share an icon: $drawables")
        assertTrue(drawables.none { it == R.drawable.ic_complication_logo }, "a health kind uses the app logo")
    }

    @Test
    fun anUnsupportedTypeGivesNothing() {
        assertNull(map(WatchWidgetKind.STEPS, content(WatchWidgetKind.STEPS), ComplicationType.SMALL_IMAGE))
    }
}
