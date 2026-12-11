package `in`.beyondrep.wear.core.complication

import `in`.beyondrep.wear.core.FixtureLoader
import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import `in`.beyondrep.wear.core.store.PassiveToday
import `in`.beyondrep.wear.core.store.SessionLine
import `in`.beyondrep.wear.core.store.StepsBaseline
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.nio.file.Files
import java.nio.file.Path
import java.time.Instant
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Runs the shared golden cases in `contracts/watch_link/v1/cases/complications` (rules in the
 * contract README, "Complication cases"; Python reference in `tool/test_watch_complication_cases.py`;
 * Swift twin `ComplicationCaseTests`). Apple-only cases are skipped.
 */
class ComplicationCaseTest {
    companion object {
        const val CASES = "contracts/watch_link/v1/cases/complications"

        fun load(name: String): JsonObject =
            Json.parseToJsonElement(Files.readString(FixtureLoader.repoRoot().resolve("$CASES/$name"))).jsonObject

        fun now(case: JsonObject): Instant = WatchTimestamp.instant(case.getValue("now").jsonPrimitive.content)!!

        fun zone(case: JsonObject): ZoneId = ZoneId.of(case.getValue("zone").jsonPrimitive.content)

        fun passive(case: JsonObject): PassiveToday? {
            val input = case.getValue("input").jsonObject
            val key = (input["binding"] as? JsonObject)?.get("account_key")?.jsonPrimitive?.content ?: return null
            val device = input["device"] as? JsonObject ?: return null
            val baseline = (device["steps_baseline"] as? JsonObject)?.let {
                StepsBaseline(it.getValue("phone_as_of_utc").jsonPrimitive.content, it.getValue("steps").jsonPrimitive.int)
            }
            return PassiveToday(
                key, device.getValue("local_date").jsonPrimitive.content,
                device["steps"]?.jsonPrimitive?.intOrNull, device["bpm"]?.jsonPrimitive?.intOrNull,
                device["bpm_at_utc"]?.jsonPrimitive?.content?.let { WatchTimestamp.milliseconds(it) },
                baseline,
            )
        }

        /** The snapshot as the Wear app builds it; null without a binding. */
        fun snapshot(case: JsonObject): ComplicationSnapshot? {
            val input = case.getValue("input").jsonObject
            val binding = input["binding"] as? JsonObject ?: return null
            val session = (input["session"] as? JsonObject)?.let {
                SessionLine(
                    it.getValue("title").jsonPrimitive.content,
                    WatchTimestamp.instant(it.getValue("started_at_utc").jsonPrimitive.content)!!,
                )
            }
            return ComplicationSnapshot.make(
                binding.getValue("account_key").jsonPrimitive.content,
                input["health"] as? JsonObject, input["plans"] as? JsonObject, passive(case), session,
                now(case), zone(case), case.getValue("uses_24h").jsonPrimitive.boolean,
            )
        }

        /** The content in the shape of a case's `expected` entry (empty lists and a null gauge left out). */
        fun shape(c: ComplicationContent): JsonObject {
            val out = linkedMapOf<String, JsonElement>(
                "state" to JsonPrimitive(c.state.wire), "short" to JsonPrimitive(c.short),
                "long" to JsonPrimitive(c.long), "description" to JsonPrimitive(c.description),
                "link" to JsonPrimitive(c.link.route),
            )
            c.gauge?.let { out["gauge"] = JsonObject(mapOf("value" to JsonPrimitive(it.value), "max" to JsonPrimitive(it.max))) }
            if (c.lines.isNotEmpty()) out["lines"] = JsonArray(c.lines.map(::JsonPrimitive))
            if (c.dots.isNotEmpty()) out["dots"] = JsonArray(c.dots.map(::JsonPrimitive))
            if (c.groups.isNotEmpty()) {
                out["groups"] = JsonArray(
                    c.groups.map {
                        JsonObject(
                            mapOf(
                                "group" to JsonPrimitive(it.group), "load_milli" to JsonPrimitive(it.loadMilli),
                                "recovered" to JsonPrimitive(it.recovered),
                            ),
                        )
                    },
                )
            }
            return JsonObject(out)
        }
    }

    @Test
    fun goldenCasesMatch() {
        var ran = 0
        for (file: Path in FixtureLoader.files(CASES)) {
            val name = file.fileName.toString()
            val case = Json.parseToJsonElement(Files.readString(file)).jsonObject
            if ((case["only"] as? JsonPrimitive)?.content == "apple") continue
            val expected = case.getValue("expected").jsonObject
            assertEquals(WatchWidgetKind.entries.map { it.wire }, expected.keys.toList(), name)
            val snapshot = snapshot(case)
            for (kind in WatchWidgetKind.entries) {
                val content = WatchWidgetContent.content(kind, snapshot, now(case), zone(case))
                assertEquals(expected.getValue(kind.wire), shape(content), "$name ${kind.wire}")
            }
            ran += 1
        }
        assertTrue(ran >= 10, "ran $ran cases")
    }

    @Test
    fun kindsAreInContractOrder() {
        assertEquals(
            listOf("energy", "next_workout", "train", "weekly", "sleep", "resting_hr", "hrv", "steps", "active_kcal", "recovery"),
            WatchWidgetKind.entries.map { it.wire },
        )
    }

    @Test
    fun stepsTakeTheLargerOfPhoneAndWatchAndSleepIsPhoneOnly() {
        val case = load("full_day.json")
        val key = "0123456789abcdef".repeat(4)
        val made = ComplicationSnapshot.make(
            key, case["input"]!!.jsonObject["health"] as JsonObject, null,
            PassiveToday(key, "2026-12-08", 9000, 70, null), null, now(case), zone(case), false,
        )
        assertEquals(9000, made.health?.steps)
        assertEquals(435, made.health?.asleepMinutes)
        val other = ComplicationSnapshot.make(
            key, null, null, PassiveToday("fedcba9876543210".repeat(4), "2026-12-08", 9000, null, null), null,
            now(case), zone(case), false,
        )
        assertEquals(null, other.health, "another account's passive row is never shown")
        val yesterday = ComplicationSnapshot.make(
            key, null, null, PassiveToday(key, "2026-12-07", 9000, null, null), null, now(case), zone(case), false,
        )
        assertEquals(null, yesterday.health)
    }

    @Test
    fun stepsAddTheWatchsStepsSinceThePhoneCountedOnlyForThatCount() {
        val case = load("full_day.json")
        val key = "0123456789abcdef".repeat(4)
        val health = case["input"]!!.jsonObject["health"] as JsonObject
        fun steps(watch: Int?, baseline: StepsBaseline?) = ComplicationSnapshot.make(
            key, health, null, PassiveToday(key, "2026-12-08", watch, null, null, baseline), null,
            now(case), zone(case), false,
        ).health?.steps
        val atPhone = "2026-12-08T13:42:00Z"
        assertEquals(7200, steps(5000, StepsBaseline(atPhone, 4200)), "6,400 + (5,000 - 4,200)")
        assertEquals(6400, steps(4000, StepsBaseline(atPhone, 4200)), "never below the phone's count")
        assertEquals(9000, steps(9000, StepsBaseline(atPhone, 8000)), "the watch's total when larger")
        assertEquals(6400, steps(5000, StepsBaseline("2026-12-08T12:00:00Z", 4200)), "a baseline for another count")
        assertEquals(6400, steps(null, StepsBaseline(atPhone, 4200)), "no watch steps")
        assertEquals(5000, ComplicationSnapshot.make(
            key, null, null, PassiveToday(key, "2026-12-08", 5000, null, null, StepsBaseline(atPhone, 4200)), null,
            now(case), zone(case), false,
        ).health?.steps, "no phone count")
    }

    @Test
    fun snapshotExpiresAtTheNextLocalMidnight() {
        val case = load("full_day.json")
        val made = snapshot(case)!!
        assertEquals("2026-12-08", made.localDate)
        assertEquals("2026-12-09T05:00:00Z", made.expiresAtUtc)
        assertEquals(3, made.training?.week?.workoutsDone)
        assertEquals(150, made.training?.week?.trainingMinutes)
        assertEquals(18500L, made.training?.week?.volume)
        assertEquals(5, made.training?.week?.streakWeeks)
        assertEquals(6, made.today?.exerciseCount)
        assertEquals(18, made.today?.setCount)
    }

    @Test
    fun clockTextUsesAnAsciiSpaceAndUppercaseMarker() {
        val zone = ZoneId.of("America/New_York")
        val at = Instant.parse("2026-12-08T13:42:00Z")
        val twelve = WatchWidgetContent.clock(at, zone, uses24h = false)
        assertEquals("8:42 AM", twelve)
        assertTrue(' ' !in twelve && ' ' !in twelve, "no narrow or no-break space")
        assertEquals("08:42", WatchWidgetContent.clock(at, zone, uses24h = true))
        assertEquals("6:05 PM", WatchWidgetContent.clock(Instant.parse("2026-12-08T23:05:00Z"), zone, uses24h = false))
    }

    @Test
    fun fillReplacesPlaceholdersOnce() {
        assertEquals("a · %1\$s", WatchWidgetStrings.fill("%1\$s · %2\$s", listOf("a", "%1\$s")))
        assertEquals("3/", WatchWidgetStrings.fill("%1\$s/%2\$s", listOf("3")))
    }

    @Test
    fun everyKeyHasEnglish() {
        for (key in WatchWidgetText.entries) assertTrue(WatchWidgetStrings.english(key).isNotEmpty(), key.name)
        assertEquals("Open BeyondRep", WatchWidgetStrings.english(WatchWidgetText.OPEN_APP))
        assertEquals("%1\$s of %2\$s this week", WatchWidgetStrings.english(WatchWidgetText.WEEK_OF_TARGET))
    }

    @Test
    fun groupsAreReadAsStored() {
        val made = snapshot(load("full_day.json"))!!
        assertEquals(ComplicationSnapshot.Group("Chest", 820, false), made.training?.recovery?.first())
        assertEquals(6, made.training?.recovery?.size)
        assertEquals(2, made.training?.nextPosition)
        assertEquals(4, made.training?.roundLength)
        assertEquals(listOf(1, 0, 1, 1, 0, 0, 0), made.training?.week?.dayCounts)
        assertEquals(4, made.training?.week?.target)
        assertEquals(72, made.health?.energyScore)
        assertEquals("good", made.health?.energyBand)
        assertEquals(82, made.health?.sleepScore)
        assertEquals(320, made.health?.activeKcal)
        assertEquals(54, made.health?.restingHrBpm)
        assertEquals(62, made.health?.hrvMs)
        assertEquals("2026-12-08T13:42:00Z", made.health?.asOfUtc)
    }
}
