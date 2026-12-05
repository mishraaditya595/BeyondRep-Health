package `in`.beyondrep.wear.core.complication

import `in`.beyondrep.wear.core.complication.ComplicationCaseTest.Companion.load
import `in`.beyondrep.wear.core.complication.ComplicationCaseTest.Companion.now
import `in`.beyondrep.wear.core.complication.ComplicationCaseTest.Companion.snapshot
import `in`.beyondrep.wear.core.complication.ComplicationCaseTest.Companion.zone
import `in`.beyondrep.wear.core.store.PassiveToday
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import java.time.Instant
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TileContentTest {
    private val key = "0123456789abcdef".repeat(4)
    private val dash = "—"
    private val newYork = ZoneId.of("America/New_York")
    private val fullDay = load("full_day.json")

    private fun fullDaySnapshot(passive: PassiveToday? = null): ComplicationSnapshot {
        val input = fullDay.getValue("input").jsonObject
        return ComplicationSnapshot.make(
            key, input["health"] as JsonObject, input["plans"] as JsonObject, passive, null,
            now(fullDay), zone(fullDay), false,
        )
    }

    @Test
    fun todayTileShowsHeartNowWithItsTime() {
        val now = Instant.parse("2026-12-08T14:45:00Z")
        val passive = PassiveToday(key, "2026-12-08", null, 72, Instant.parse("2026-12-08T14:41:00Z").toEpochMilli())
        val tile = TileContent.today(fullDaySnapshot(passive), passive, now, newYork)
        assertEquals("72 bpm at 9:41 AM", tile.heartNow)
        assertTrue(' ' !in tile.heartNow!!)
        assertTrue("resting" !in tile.heartNow!!.lowercase())
        assertEquals("Upper A · 2 of 4", tile.next.long)
        assertEquals("72", tile.energy.short)
        assertEquals("7h 15m", tile.sleep.short)
        assertEquals(WatchLink.HOME, tile.link)
    }

    @Test
    fun todayTileWithoutPassiveHasNoHeartLine() {
        val now = Instant.parse("2026-12-08T14:45:00Z")
        assertNull(TileContent.today(fullDaySnapshot(), null, now, newYork).heartNow)
        val yesterday = PassiveToday(key, "2026-12-07", null, 72, Instant.parse("2026-12-08T04:41:00Z").toEpochMilli())
        assertNull(TileContent.today(fullDaySnapshot(), yesterday, now, newYork).heartNow, "another day")
        val other = PassiveToday("fedcba9876543210".repeat(4), "2026-12-08", null, 72, now.toEpochMilli())
        assertNull(TileContent.today(fullDaySnapshot(), other, now, newYork).heartNow, "another account")
        val signedOut = TileContent.today(null, null, now, newYork)
        assertNull(signedOut.heartNow)
        assertEquals("Open BeyondRep", signedOut.next.long)
    }

    @Test
    fun trainingTileValues() {
        val tile = TileContent.training(snapshot(fullDay), "kg", now(fullDay), zone(fullDay))
        assertEquals(listOf(1, 0, 1, 1, 0, 0, 0), tile.dots)
        assertEquals("3 of 4 this week", tile.doneOfTarget)
        assertEquals("2h 30m", tile.trainingTime)
        assertEquals("18,500 kg", tile.volume)
        assertEquals("5", tile.streak)
        assertEquals(WatchLink.TRAIN, tile.link)
        assertEquals("18,500 lb", TileContent.training(snapshot(fullDay), "lb", now(fullDay), zone(fullDay)).volume)
    }

    @Test
    fun trainingTileWithoutTargetOrVolume() {
        val case = load("no_program.json")
        val tile = TileContent.training(snapshot(case), "kg", now(case), zone(case))
        assertTrue(tile.doneOfTarget.endsWith(" this week") && " of " !in tile.doneOfTarget, tile.doneOfTarget)
        val week = case.getValue("input").jsonObject.getValue("plans").jsonObject.getValue("training").jsonObject.getValue("week").jsonObject
        assertEquals(false, "target" in week)
        assertEquals("18,500 kg", tile.volume)
    }

    @Test
    fun trainingTileAfterRolloverIsMissing() {
        val case = load("week_rollover.json")
        val tile = TileContent.training(snapshot(case), "kg", now(case), zone(case))
        assertNull(tile.dots)
        assertEquals(dash, tile.doneOfTarget)
        assertEquals(dash, tile.trainingTime)
        assertEquals(dash, tile.volume)
        assertEquals(dash, tile.streak)
        val none = TileContent.training(null, "kg", now(case), zone(case))
        assertNull(none.dots)
        assertEquals(dash, none.streak)
    }

    @Test
    fun recoveryTileShowsUpToSix() {
        val tile = TileContent.recovery(snapshot(fullDay), now(fullDay), zone(fullDay))
        assertEquals(listOf("Chest", "Back", "Legs", "Shoulders", "Arms", "Core"), tile.groups.map { it.group })
        assertEquals("Estimated recovery", tile.footer)
        assertEquals(WatchLink.RECOVERY, tile.link)

        val eight = Json.parseToJsonElement(
            fullDay.toString().replace(
                "\"recovery\":[",
                "\"recovery\":[{\"group\":\"Glutes\",\"load_milli\":5,\"recovered\":true}," +
                    "{\"group\":\"Calves\",\"load_milli\":5,\"recovered\":true},",
            ),
        ).jsonObject
        assertEquals(6, TileContent.recovery(snapshot(eight), now(eight), zone(eight)).groups.size)

        val zoneChange = load("zone_change_hides_health.json")
        assertEquals(emptyList(), TileContent.recovery(snapshot(zoneChange), now(zoneChange), zone(zoneChange)).groups)
    }

    @Test
    fun consistencyTileStepsAreANumber() {
        val tile = TileContent.consistency(snapshot(fullDay), now(fullDay), zone(fullDay))
        assertEquals("6,400", tile.steps)
        assertEquals("5", tile.streak)
        assertEquals(listOf(1, 0, 1, 1, 0, 0, 0), tile.dots)
        assertEquals(WatchLink.TRAIN, tile.link)
        val expired = load("expired_after_midnight.json")
        assertEquals(dash, TileContent.consistency(snapshot(expired), now(expired), zone(expired)).steps)
        val none = TileContent.consistency(null, now(fullDay), zone(fullDay))
        assertEquals(dash, none.steps)
        assertEquals(dash, none.streak)
        assertNull(none.dots)
    }
}
