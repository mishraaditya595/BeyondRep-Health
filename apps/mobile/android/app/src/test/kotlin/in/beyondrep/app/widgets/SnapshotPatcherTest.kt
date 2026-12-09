package `in`.beyondrep.app.widgets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

class SnapshotPatcherTest {
    private fun fixture(name: String): String =
        checkNotNull(javaClass.classLoader!!.getResourceAsStream("valid/$name.json")) { "missing $name" }
            .use { String(it.readBytes(), Charsets.UTF_8) }

    // full.json: generated 2026-12-04T10:30Z, local_date 2026-12-04, expires 2026-12-05T00:00:00.000Z, steps 6400, kcal 310.
    private val now = Instant.parse("2026-12-04T11:00:00Z")
    private val utc: ZoneId = ZoneOffset.UTC

    @Test
    fun patchedFileParsesWithNewValuesAndKeepsTheRest() {
        val original = checkNotNull(SnapshotReader.parse(fixture("full")))
        val out = checkNotNull(SnapshotPatcher.patch(fixture("full"), 7200, 350, now, utc))
        val patched = checkNotNull(SnapshotReader.parse(out))
        assertEquals(7200, patched.health?.activity?.steps)
        assertEquals(350, patched.health?.activity?.activeKcal)
        assertEquals(original.generatedAt, patched.generatedAt)
        assertEquals(original.health?.energy, patched.health?.energy)
        assertEquals(original.training, patched.training)
    }

    @Test
    fun aMissingReadingLeavesItsKeyAlone() {
        val original = checkNotNull(SnapshotReader.parse(fixture("full")))
        val out = checkNotNull(SnapshotPatcher.patch(fixture("full"), 7200, null, now, utc))
        val patched = checkNotNull(SnapshotReader.parse(out))
        assertEquals(original.health?.activity?.activeKcal, patched.health?.activity?.activeKcal)
    }

    @Test
    fun nothingToChangeReturnsNull() {
        assertNull(SnapshotPatcher.patch(fixture("full"), null, null, now, utc))
        assertNull(SnapshotPatcher.patch(fixture("full"), 6400, 310, now, utc))
    }

    @Test
    fun expiredOtherDayNoHealthOrBadJsonReturnNull() {
        assertNull(SnapshotPatcher.patch(fixture("full"), 7000, null, Instant.parse("2026-12-05T00:00:01Z"), utc))
        assertNull(SnapshotPatcher.patch(fixture("full"), 7000, null, now, ZoneId.of("Pacific/Kiritimati")))
        assertNull(SnapshotPatcher.patch(fixture("training_only"), 100, null, now, utc))
        assertNull(SnapshotPatcher.patch("nope", 1, null, now, utc))
    }

    @Test
    fun clampsToTheContractRange() {
        val out = checkNotNull(SnapshotPatcher.patch(fixture("full"), 999_999, -5, now, utc))
        val patched = checkNotNull(SnapshotReader.parse(out))
        assertEquals(200_000, patched.health?.activity?.steps)
        assertEquals(0, patched.health?.activity?.activeKcal)
        assertNotNull(patched)
    }

    @Test
    fun aFileNewerThanTheReadIsLeftAlone() {
        // full.json was generated before `now`; reading the sums before it was generated loses.
        val generated = checkNotNull(SnapshotReader.parse(fixture("full"))).generatedAt
        assertNull(SnapshotPatcher.patch(fixture("full"), 7000, null, now, utc, readAt = generated))
        assertNotNull(SnapshotPatcher.patch(fixture("full"), 7000, null, now, utc, readAt = generated.plusSeconds(1)))
    }
}
