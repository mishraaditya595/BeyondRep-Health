package `in`.beyondrep.app.widgets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant

class SnapshotReaderTest {
    private fun fixture(path: String): String =
        checkNotNull(javaClass.classLoader!!.getResourceAsStream(path)) { "missing fixture $path" }
            .use { String(it.readBytes(), Charsets.UTF_8) }

    private val validFixtures =
        listOf("full", "training_only", "no_program", "watch_session", "energy_learning", "variants")

    private val invalidFixtures =
        listOf(
            "account_key_short",
            "day_counts_six",
            "energy_score_101",
            "expires_before_generated",
            "health_without_connection",
            "null_value",
            "over_byte_cap",
            "recovery_nine_groups",
            "schema_version_2",
            "steps_negative",
            "unknown_health_key",
            "unknown_top_key",
        )

    @Test
    fun everyValidFixtureParses() {
        for (name in validFixtures) {
            assertNotNull("valid/$name.json should parse", SnapshotReader.parse(fixture("valid/$name.json")))
        }
    }

    @Test
    fun everyInvalidFixtureIsRejected() {
        for (name in invalidFixtures) {
            assertNull("invalid/$name.json should be rejected", SnapshotReader.parse(fixture("invalid/$name.json")))
        }
    }

    @Test
    fun fullFixtureValues() {
        val s = SnapshotReader.parse(fixture("valid/full.json"))!!
        assertEquals(4, s.training.week.target)
        assertEquals(listOf(0, 1, 0, 1, 0, 0, 0), s.training.week.dayCounts)
        assertEquals(
            Energy.Scored(72, Band.GOOD, "Ready to train", Instant.parse("2026-12-04T06:45:00Z")),
            s.health!!.energy,
        )
        assertEquals(78.4, s.health.body!!.weightKg, 0.0)
        assertEquals(LoadUnit.KG, s.load)
        assertTrue(s.uses24h)
        assertEquals(8400L, s.training.week.volume)
        assertEquals("phone", s.training.activeSession!!.source)
        assertEquals(3, s.training.nextWorkout!!.muscleGroups.size)
        assertEquals(2, s.training.recovery.size)
    }

    @Test
    fun learningEnergy() {
        val s = SnapshotReader.parse(fixture("valid/energy_learning.json"))!!
        assertTrue(s.health!!.energy is Energy.Learning)
    }

    @Test
    fun absentValuesStayNull() {
        val s = SnapshotReader.parse(fixture("valid/no_program.json"))!!
        assertNull(s.training.nextWorkout)
        assertNull(s.training.week.target)
        assertNull(SnapshotReader.parse(fixture("valid/training_only.json"))!!.health)
    }

    @Test
    fun truncatedFileIsNoSnapshot() {
        val full = fixture("valid/full.json")
        assertNull(SnapshotReader.parse(full.dropLast(10)))
        assertNull(SnapshotReader.read(File("/nonexistent/widgets/snapshot.json")))
    }

    @Test
    fun deeplyNestedPayloadIsNoSnapshot() {
        // The 8192-byte cap is checked before parsing, so 8000 '[' (under the cap) is the deepest
        // reachable nesting; it must give null, not a crash.
        assertNull(SnapshotReader.parse("[".repeat(8000)))
        assertNull(SnapshotReader.parse("{\"a\":".repeat(1600)))
        assertNull(SnapshotReader.parse("[".repeat(9000)))
    }

    @Test
    fun readsFromFile() {
        val f = File.createTempFile("snapshot", ".json")
        try {
            f.writeText(fixture("valid/full.json"))
            assertNotNull(SnapshotReader.read(f))
        } finally {
            f.delete()
        }
    }
}
