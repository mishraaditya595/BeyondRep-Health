package `in`.beyondrep.app.watch

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * The Kotlin port of `sleep_nights.dart` must give the phone's nights. The language-neutral
 * cases in `contracts/watch_link/v1/cases/health_week` and the sleep part of `cases/health` are
 * the same files the Dart (`buildNights`) and Swift runners check.
 */
class WatchSleepNightsTest {
    private val stages = mapOf(
        "light" to SleepStage.LIGHT,
        "deep" to SleepStage.DEEP,
        "rem" to SleepStage.REM,
        "asleep_unspecified" to SleepStage.ASLEEP_UNSPECIFIED,
        "awake" to SleepStage.AWAKE,
        "in_bed" to SleepStage.IN_BED,
    )

    private fun cases(dir: String): List<File> {
        val url = checkNotNull(javaClass.classLoader!!.getResource(dir)) { "missing case folder $dir" }
        return File(url.toURI()).listFiles { f -> f.name.endsWith(".json") }!!.sortedBy { it.name }
    }

    private fun segments(case: JSONObject): List<SleepSegment> {
        val list = case.getJSONArray("sleep")
        return (0 until list.length()).map { i ->
            val s = list.getJSONObject(i)
            SleepSegment(
                Instant.parse(s.getString("from")),
                Instant.parse(s.getString("to")),
                stages.getValue(s.getString("stage")),
                s.getString("source_key"),
            )
        }
    }

    private fun zoneOf(case: JSONObject): ZoneId = ZoneOffset.ofTotalSeconds(case.getInt("utc_offset_minutes") * 60)

    @Test
    fun healthWeekCasesGiveThePhonesNightsAndStages() {
        val files = cases("health_week")
        assertTrue(files.size >= 4)
        for (file in files) {
            val case = JSONObject(file.readText())
            val zone = zoneOf(case)
            val today = Instant.parse(case.getString("now")).atZone(zone).toLocalDate()
            val nights = WatchSleepNights.build(segments(case), zone)
            val week = JSONObject()
            for (back in 6 downTo 0) {
                val day = today.minusDays(back.toLong())
                nights.firstOrNull { it.date == day }?.let { week.put(day.toString(), it.asleepMinutes) }
            }
            val out = JSONObject()
            if (week.length() > 0) out.put("nights", week)
            val last = nights.lastOrNull { it.date == today }
            if (last != null && last.hasStages) {
                out.put(
                    "stages",
                    JSONObject()
                        .put("deep_minutes", last.deepMinutes)
                        .put("core_minutes", last.lightMinutes)
                        .put("rem_minutes", last.remMinutes)
                        .put("awake_minutes", last.awakeMinutes),
                )
            }
            assertEquals(file.name, case.getJSONObject("expected").toPlain(), out.toPlain())
        }
    }

    @Test
    fun healthCasesGiveTodaysAsleepMinutes() {
        val files = cases("health")
        assertTrue(files.size >= 10)
        for (file in files) {
            val case = JSONObject(file.readText())
            val zone = zoneOf(case)
            val today = Instant.parse(case.getString("now")).atZone(zone).toLocalDate()
            val night = WatchSleepNights.build(segments(case), zone).lastOrNull { it.date == today }
            val expected = case.getJSONObject("expected").opt("asleep_minutes")
            assertEquals(file.name, expected, night?.asleepMinutes)
        }
    }

    private val zone: ZoneId = ZoneId.of("Asia/Kolkata")
    private fun at(text: String): Instant = Instant.parse(text)

    @Test
    fun aNightIsDatedByItsLocalEndDate() {
        // 23:30 to 06:30 IST is 18:00Z to 01:00Z: the night ends on the 21st in Kolkata.
        val nights = WatchSleepNights.build(
            listOf(SleepSegment(at("2026-11-20T18:00:00Z"), at("2026-11-21T01:00:00Z"), SleepStage.LIGHT, "a")),
            zone,
        )
        assertEquals(listOf(LocalDate.parse("2026-11-21")), nights.map { it.date })
        assertEquals(420, nights.single().asleepMinutes)
    }

    @Test
    fun minutesAreFlooredLikeDart() {
        val nights = WatchSleepNights.build(
            listOf(
                SleepSegment(at("2026-11-20T00:00:00Z"), at("2026-11-20T01:00:59Z"), SleepStage.DEEP, "a"),
                SleepSegment(at("2026-11-20T01:00:59Z"), at("2026-11-20T06:00:00Z"), SleepStage.LIGHT, "a"),
            ),
            ZoneOffset.UTC,
        )
        assertEquals(360, nights.single().asleepMinutes)
        assertEquals(60, nights.single().deepMinutes)
        assertEquals(299, nights.single().lightMinutes)
    }

    @Test
    fun aSessionWithoutStagesBecomesUnspecifiedSleep() {
        val inBed = SleepSegment(at("2026-11-19T23:00:00Z"), at("2026-11-20T06:00:00Z"), SleepStage.IN_BED, "ring")
        val out = WatchSleepNights.sessionsWithoutStagesAsSleep(listOf(inBed))
        assertEquals(listOf(inBed.copy(stage = SleepStage.ASLEEP_UNSPECIFIED)), out)
        assertEquals(420, WatchSleepNights.build(out, ZoneOffset.UTC).single().asleepMinutes)
    }

    @Test
    fun aSessionWithStagesOfTheSameSourceStaysInBed() {
        val inBed = SleepSegment(at("2026-11-19T23:00:00Z"), at("2026-11-20T06:00:00Z"), SleepStage.IN_BED, "ring")
        val awake = SleepSegment(at("2026-11-19T23:00:00Z"), at("2026-11-19T23:10:00Z"), SleepStage.AWAKE, "ring")
        val otherSource = SleepSegment(at("2026-11-19T23:00:00Z"), at("2026-11-20T06:00:00Z"), SleepStage.IN_BED, "phone")
        val light = SleepSegment(at("2026-11-19T23:00:00Z"), at("2026-11-20T06:00:00Z"), SleepStage.LIGHT, "watch")
        val out = WatchSleepNights.sessionsWithoutStagesAsSleep(listOf(inBed, awake, otherSource, light))
        // An awake-only session is never turned into sleep; another source's stages do not count.
        assertEquals(SleepStage.IN_BED, out[0].stage)
        assertEquals(SleepStage.ASLEEP_UNSPECIFIED, out[2].stage)
        assertEquals(SleepStage.LIGHT, out[3].stage)
    }

    @Test
    fun healthConnectSessionsBecomeTheSegmentsTheHealthPluginGives() {
        val start = at("2026-11-19T23:00:00Z")
        val session = SleepSessionInput(
            start = start,
            end = at("2026-11-20T06:00:00Z"),
            sourceKey = "com.example.watch",
            stages = listOf(
                SleepStageInput(at("2026-11-19T23:00:00Z"), at("2026-11-19T23:10:00Z"), 7),
                SleepStageInput(at("2026-11-19T23:10:00Z"), at("2026-11-20T00:00:00Z"), 4),
                SleepStageInput(at("2026-11-20T00:00:00Z"), at("2026-11-20T01:00:00Z"), 5),
                SleepStageInput(at("2026-11-20T01:00:00Z"), at("2026-11-20T02:00:00Z"), 6),
                SleepStageInput(at("2026-11-20T02:00:00Z"), at("2026-11-20T02:10:00Z"), 1),
                SleepStageInput(at("2026-11-20T02:10:00Z"), at("2026-11-20T05:00:00Z"), 2),
                SleepStageInput(at("2026-11-20T05:00:00Z"), at("2026-11-20T05:10:00Z"), 3),
                SleepStageInput(at("2026-11-20T05:10:00Z"), at("2026-11-20T06:00:00Z"), 0),
            ),
        )
        val segments = WatchSleepNights.segmentsOf(listOf(session))
        assertEquals(
            listOf(
                SleepStage.IN_BED,
                SleepStage.LIGHT,
                SleepStage.DEEP,
                SleepStage.REM,
                SleepStage.AWAKE,
                SleepStage.ASLEEP_UNSPECIFIED,
            ),
            segments.map { it.stage },
        )
        assertTrue(segments.all { it.sourceKey == "com.example.watch" })
        assertEquals(start, segments.first().from)
        val night = WatchSleepNights.build(segments, ZoneOffset.UTC).single()
        assertEquals(340, night.asleepMinutes)
        assertEquals(60, night.deepMinutes)
        assertEquals(10, night.awakeMinutes)
    }

    @Test
    fun aHealthConnectSessionWithoutStagesCountsAsSleep() {
        val session = SleepSessionInput(at("2026-11-19T23:00:00Z"), at("2026-11-20T06:00:00Z"), "com.example.ring", emptyList())
        val night = WatchSleepNights.build(WatchSleepNights.segmentsOf(listOf(session)), ZoneOffset.UTC).single()
        assertEquals(420, night.asleepMinutes)
        assertEquals(false, night.hasStages)
    }
}
