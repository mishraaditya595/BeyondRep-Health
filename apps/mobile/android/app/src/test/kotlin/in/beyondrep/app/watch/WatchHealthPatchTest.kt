package `in`.beyondrep.app.watch

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

class WatchHealthPatchTest {
    private val zone: ZoneId = ZoneId.of("Asia/Kolkata")

    // 2026-12-14 10:30 in Kolkata.
    private val now: Instant = Instant.parse("2026-12-14T05:00:00Z")
    private val readAt: Instant = Instant.parse("2026-12-14T04:59:58.123456Z")
    private val today = LocalDate.parse("2026-12-14")
    private val key = "a".repeat(64)
    private val newId = "6f9619ff-8b86-4d01-b42d-00cf4fc964ff"

    /** What Dart's `buildHealthSnapshot` sends, for [date]. */
    private fun dartMessage(date: String, withSleep: Boolean = true): String {
        val body = JSONObject()
            .put("local_date", date)
            .put("as_of_utc", "${date}T02:00:00.000Z")
            .put(
                "readiness",
                JSONObject().put("score", 71).put("band", "good").put("headline", "Good").put("reason", "Slept well"),
            )
            .put("resting_hr_bpm", 55)
            .put("hrv_ms", 48)
            .put("hrv_kind", "rmssd")
            .put("resting_hr_usual_bpm", 56)
            .put("steps", 1200)
            .put("active_energy_kcal", 80)
        if (withSleep) {
            body.put(
                "sleep",
                JSONObject().put("score", 82).put("asleep_minutes", 400).put("deep_minutes", 60)
                    .put("rem_minutes", 80).put("core_minutes", 240).put("awake_minutes", 20),
            )
        }
        val d = LocalDate.parse(date)
        body.put(
            "week",
            JSONArray()
                .put(JSONObject().put("local_date", d.minusDays(1).toString()).put("asleep_minutes", 390).put("hrv_ms", 47))
                .put(JSONObject().put("local_date", date).put("steps", 1200).put("resting_hr_bpm", 55)),
        )
        return JSONObject()
            .put("schema_version", 1)
            .put("message_id", "11111111-1111-4111-8111-111111111111")
            .put("type", "health_snapshot")
            .put("sent_at_utc", "${date}T02:00:01.000Z")
            .put("account_key", key)
            .put("link_revision", 4)
            .put("body", body)
            .toString()
    }

    private fun night(date: String, asleep: Int, deep: Int = 0, light: Int = 0, rem: Int = 0, awake: Int = 0): SleepNight {
        val end = LocalDate.parse(date).atTime(6, 0).atZone(zone).toInstant()
        return SleepNight(LocalDate.parse(date), end.minusSeconds(asleep * 60L), end, "w", asleep, deep, light, rem, awake)
    }

    private fun patch(current: String, readings: WatchHealthReadings) =
        WatchHealthPatch.patch(current, readings, readAt, now, zone, newId)

    private fun body(patched: PatchedHealth?): JSONObject = JSONObject(checkNotNull(patched).json).getJSONObject("body")

    private fun weekOf(body: JSONObject): Map<String, JSONObject> {
        val week = body.getJSONArray("week")
        return (0 until week.length()).associate { week.getJSONObject(it).let { d -> d.getString("local_date") to d } }
    }

    @Test
    fun sameDayRefreshesStepsAndEnergyAndKeepsWhatThePhoneAppWrote() {
        val out = patch(dartMessage("2026-12-14"), WatchHealthReadings(stepsToday = 2500, activeKcalToday = 140, nights = null, dailySteps = null))
        val message = JSONObject(checkNotNull(out).json)
        val body = message.getJSONObject("body")
        assertEquals(2500, body.getInt("steps"))
        assertEquals(140, body.getInt("active_energy_kcal"))
        assertEquals(2500, weekOf(body).getValue("2026-12-14").getInt("steps"))
        assertEquals(55, weekOf(body).getValue("2026-12-14").getInt("resting_hr_bpm"))
        assertEquals(71, body.getJSONObject("readiness").getInt("score"))
        assertEquals(82, body.getJSONObject("sleep").getInt("score"))
        assertEquals(48, body.getInt("hrv_ms"))
        assertEquals("2026-12-14T04:59:58.123Z", body.getString("as_of_utc"))
        assertEquals(newId, message.getString("message_id"))
        assertEquals("2026-12-14T05:00:00.000Z", message.getString("sent_at_utc"))
        assertEquals(key, message.getString("account_key"))
        assertEquals(4, message.getInt("link_revision"))
        assertEquals("health_snapshot", message.getString("type"))
        assertEquals(1, message.getInt("schema_version"))
        assertFalse("steps alone are not urgent", out.urgent)
    }

    @Test
    fun sameDayAddsLastNightOnlyWhenThePhoneSentNoSleep() {
        val nights = listOf(night("2026-12-14", asleep = 420, deep = 70, light = 260, rem = 90, awake = 15))
        val added = body(patch(dartMessage("2026-12-14", withSleep = false), WatchHealthReadings(null, null, nights, emptyMap())))
        val sleep = added.getJSONObject("sleep")
        assertEquals(420, sleep.getInt("asleep_minutes"))
        assertEquals(70, sleep.getInt("deep_minutes"))
        assertEquals(260, sleep.getInt("core_minutes"))
        assertEquals(90, sleep.getInt("rem_minutes"))
        assertEquals(15, sleep.getInt("awake_minutes"))
        assertFalse("the phone app scores sleep, not the background read", sleep.has("score"))
        assertEquals(420, weekOf(added).getValue("2026-12-14").getInt("asleep_minutes"))

        // The phone app's own night (with its score) is never replaced.
        val kept = patch(dartMessage("2026-12-14"), WatchHealthReadings(null, null, nights, emptyMap()))
        assertNull("nothing else changed", kept)
    }

    @Test
    fun aNightWithoutDeepOrRemHasNoStages() {
        val nights = listOf(night("2026-12-14", asleep = 400, light = 0))
        val sleep = body(patch(dartMessage("2026-12-14", withSleep = false), WatchHealthReadings(null, null, nights, null)))
            .getJSONObject("sleep")
        assertEquals(setOf("asleep_minutes"), sleep.keyNames())
    }

    @Test
    fun sameDayFillsOnlyMissingWeekValues() {
        val nights = listOf(night("2026-12-13", asleep = 999), night("2026-12-12", asleep = 380))
        val steps = mapOf(LocalDate.parse("2026-12-13") to 8000L, LocalDate.parse("2026-12-12") to 6000L)
        val week = weekOf(body(patch(dartMessage("2026-12-14"), WatchHealthReadings(null, null, nights, steps))))
        assertEquals("the phone app's value stays", 390, week.getValue("2026-12-13").getInt("asleep_minutes"))
        assertEquals(47, week.getValue("2026-12-13").getInt("hrv_ms"))
        assertEquals(8000, week.getValue("2026-12-13").getInt("steps"))
        assertEquals(380, week.getValue("2026-12-12").getInt("asleep_minutes"))
        assertEquals(6000, week.getValue("2026-12-12").getInt("steps"))
    }

    @Test
    fun aNewDayStartsFromTheBackgroundReadsOnly() {
        val nights = listOf(
            night("2026-12-07", asleep = 300),
            night("2026-12-08", asleep = 310),
            night("2026-12-14", asleep = 420, deep = 70, light = 260, rem = 90, awake = 15),
        )
        val steps = mapOf(LocalDate.parse("2026-12-08") to 9000L, LocalDate.parse("2026-12-13") to 7000L)
        val out = patch(dartMessage("2026-12-12"), WatchHealthReadings(stepsToday = 300, activeKcalToday = 20, nights = nights, dailySteps = steps))
        assertTrue(checkNotNull(out).urgent)
        val body = body(out)
        assertEquals("2026-12-14", body.getString("local_date"))
        assertEquals(
            setOf("local_date", "as_of_utc", "sleep", "steps", "active_energy_kcal", "week"),
            body.keyNames(),
        )
        assertEquals(420, body.getJSONObject("sleep").getInt("asleep_minutes"))
        val week = body.getJSONArray("week")
        // 2026-12-07 is outside the 7 days ending today.
        assertEquals(
            listOf("2026-12-08", "2026-12-13", "2026-12-14"),
            (0 until week.length()).map { week.getJSONObject(it).getString("local_date") },
        )
        assertEquals(setOf("local_date", "asleep_minutes", "steps"), week.getJSONObject(0).keyNames())
        assertEquals(setOf("local_date", "steps"), week.getJSONObject(1).keyNames())
        assertEquals(300, week.getJSONObject(2).getInt("steps"))
        assertEquals(420, week.getJSONObject(2).getInt("asleep_minutes"))
    }

    @Test
    fun aNewDayLeavesMissingValuesOutNeverZero() {
        val body = body(patch(dartMessage("2026-12-13"), WatchHealthReadings(stepsToday = 0, activeKcalToday = null, nights = emptyList(), dailySteps = emptyMap())))
        assertEquals(0, body.getInt("steps"))
        assertFalse(body.has("active_energy_kcal"))
        assertFalse(body.has("sleep"))
        assertEquals(1, body.getJSONArray("week").length())
    }

    @Test
    fun aNewDayWithNothingReadWritesNothing() {
        assertNull(patch(dartMessage("2026-12-13"), WatchHealthReadings(null, null, emptyList(), emptyMap())))
        assertNull(patch(dartMessage("2026-12-13"), WatchHealthReadings(null, null, null, null)))
    }

    @Test
    fun noChangeWritesNothing() {
        assertNull(patch(dartMessage("2026-12-14"), WatchHealthReadings(1200, 80, null, null)))
        assertNull(patch(dartMessage("2026-12-14"), WatchHealthReadings(null, null, null, null)))
    }

    @Test
    fun aNewNightIsUrgent() {
        val nights = listOf(night("2026-12-14", asleep = 420))
        assertTrue(checkNotNull(patch(dartMessage("2026-12-14", withSleep = false), WatchHealthReadings(null, null, nights, null))).urgent)
    }

    @Test
    fun anythingButTodaysOrAnEarlierV1SnapshotIsLeftAlone() {
        val readings = WatchHealthReadings(5000, 100, null, null)
        assertNull("a later date", patch(dartMessage("2026-12-15"), readings))
        assertNull("not JSON", patch("{", readings))
        val other = JSONObject(dartMessage("2026-12-14")).put("type", "plans_snapshot").toString()
        assertNull("another type", patch(other, readings))
        val v2 = JSONObject(dartMessage("2026-12-14")).put("schema_version", 2).toString()
        assertNull("another schema", patch(v2, readings))
        val noKey = JSONObject(dartMessage("2026-12-14")).apply { remove("account_key") }.toString()
        assertNull("no account", patch(noKey, readings))
    }

    @Test
    fun aMessageWithoutLinkRevisionGetsNone() {
        val old = JSONObject(dartMessage("2026-12-14")).apply { remove("link_revision") }.toString()
        assertFalse(JSONObject(checkNotNull(patch(old, WatchHealthReadings(5000, null, null, null))).json).has("link_revision"))
    }

    @Test
    fun readPlanSaysWhenSleepAndTheWeekMustBeRead() {
        assertEquals(WatchHealthPatch.ReadPlan(newDay = true, missingSleep = true), WatchHealthPatch.readPlan(dartMessage("2026-12-13"), now, zone))
        assertEquals(WatchHealthPatch.ReadPlan(newDay = false, missingSleep = false), WatchHealthPatch.readPlan(dartMessage("2026-12-14"), now, zone))
        assertEquals(
            WatchHealthPatch.ReadPlan(newDay = false, missingSleep = true),
            WatchHealthPatch.readPlan(dartMessage("2026-12-14", withSleep = false), now, zone),
        )
        assertNull(WatchHealthPatch.readPlan(dartMessage("2026-12-15"), now, zone))
        assertNull(WatchHealthPatch.readPlan("[]", now, zone))
    }

    @Test
    fun theDayIsTheLocalDateInTheZone() {
        // 2026-12-14T20:00Z is already the 15th in Kolkata.
        val late = Instant.parse("2026-12-14T20:00:00Z")
        val out = WatchHealthPatch.patch(dartMessage("2026-12-14"), WatchHealthReadings(10, null, emptyList(), emptyMap()), late, late, zone, newId)
        assertEquals("2026-12-15", body(out).getString("local_date"))
        assertNotNull(out)
    }

    @Test
    fun theDayIsTheDayOfTheReadNotOfTheWrite() {
        // Read at 23:59 on the 14th in Kolkata, written just after midnight: the totals are the
        // 14th's, so they must never be dated the 15th.
        val read = Instant.parse("2026-12-14T18:29:00Z")
        val write = Instant.parse("2026-12-14T18:31:00Z")
        val out = WatchHealthPatch.patch(dartMessage("2026-12-14"), WatchHealthReadings(9000, null, null, null), read, write, zone, newId)
        assertEquals("2026-12-14", body(out).getString("local_date"))
        assertEquals(9000, body(out).getInt("steps"))
        assertEquals(WatchHealthPatch.ReadPlan(newDay = false, missingSleep = false), WatchHealthPatch.readPlan(dartMessage("2026-12-14"), read, zone))
    }
}
