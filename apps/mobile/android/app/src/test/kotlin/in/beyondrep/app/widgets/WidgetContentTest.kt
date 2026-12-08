package `in`.beyondrep.app.widgets

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.util.Locale

class WidgetContentTest {
    private fun load(name: String): Snapshot {
        val json = checkNotNull(javaClass.classLoader!!.getResourceAsStream("valid/$name.json")) { name }
            .use { String(it.readBytes(), Charsets.UTF_8) }
        return checkNotNull(SnapshotReader.parse(json)) { "fixture $name" }
    }

    private val full = load("full")
    private val noon = Instant.parse("2026-12-04T10:40:00Z")

    private fun inputs(s: Snapshot?, now: Instant = noon, zone: ZoneId = ZoneOffset.UTC) =
        ContentInputs(s, now, zone, Locale.US)

    @Suppress("UNCHECKED_CAST")
    private fun <T> ready(c: Content<T>): Content.Ready<T> = c as Content.Ready<T>

    private fun withHealth(f: (Health) -> Health) = full.copy(health = f(full.health!!))

    @Test
    fun noSnapshotForEveryKind() {
        assertEquals(13, WidgetKind.entries.size)
        for (kind in WidgetKind.entries) {
            assertEquals("$kind", Content.NoSnapshot, WidgetContent.forKind(kind, inputs(null)))
        }
    }

    @Test
    fun energyFresh() {
        val r = ready(WidgetContent.energy(inputs(full)))
        assertEquals("72", r.body.score)
        assertEquals(Band.GOOD, r.body.band)
        assertEquals(MetricColour.ENERGY, r.body.colour)
        assertEquals("06:45", r.body.asOf)
        assertEquals(Links.energy(), r.link)
        assertNull(r.footer)
    }

    @Test
    fun energyLowUsesAmberTag() {
        val s = withHealth { h ->
            h.copy(energy = (h.energy as Energy.Scored).copy(band = Band.LOW, score = 31))
        }
        val b = ready(WidgetContent.energy(inputs(s))).body
        assertEquals(MetricColour.AMBER, b.tagColour)
        assertEquals(MetricColour.ENERGY, b.colour)
    }

    @Test
    fun energyLearning() {
        val b = ready(WidgetContent.energy(inputs(load("energy_learning")))).body
        assertEquals(Text(TextRes.DAYS_TO_LEARN, listOf("5")), b.learning)
        assertEquals(Format.MISSING, b.score)
    }

    @Test
    fun expiredHealthShowsMissing() {
        val r = ready(WidgetContent.energy(inputs(full, full.expiresAt)))
        assertEquals("—", r.body.score)
        assertEquals(Footer.UPDATE, r.footer)
        assertEquals(HealthState.EXPIRED, WidgetContent.healthState(full, full.expiresAt))
        assertTrue(WidgetContent.isExpired(full, full.expiresAt))
        assertEquals(HealthState.FRESH, WidgetContent.healthState(full, noon))
    }

    @Test
    fun expiredAfterZoneChange() {
        val now = full.expiresAt.plusSeconds(1)
        val r = ready(WidgetContent.energy(inputs(full, now, ZoneId.of("Pacific/Kiritimati"))))
        assertEquals("—", r.body.score)
        assertEquals(Footer.UPDATE, r.footer)
    }

    @Test
    fun notConnected() {
        val s = load("training_only")
        val e = ready(WidgetContent.energy(inputs(s)))
        assertEquals(Text(TextRes.CONNECT_HEALTH), e.body.message)
        val today = ready(WidgetContent.today(inputs(s))).body
        assertEquals("Upper A", today.session.title)
        assertEquals(HealthState.NOT_CONNECTED, WidgetContent.healthState(s, noon))
    }

    @Test
    fun staleShowsAsOf() {
        val s = withHealth { it.copy(stale = true) }
        assertTrue(ready(WidgetContent.energy(inputs(s))).body.stale)
        assertEquals(HealthState.STALE, WidgetContent.healthState(s, noon))
        val steps = ready(WidgetContent.activity(inputs(s))).body.stats[0]
        assertEquals(Text(TextRes.AS_OF, listOf("10:30")), steps.note)
    }

    @Test
    fun missingStepsIsDash() {
        val s = withHealth { h -> h.copy(activity = Activity(null, 310)) }
        val steps = ready(WidgetContent.activity(inputs(s))).body.stats[0]
        assertEquals("—", steps.value)
        assertTrue(steps.contentDescription.contains(Text(TextRes.NOT_AVAILABLE)))
        assertEquals("310", ready(WidgetContent.activity(inputs(s))).body.stats[1].value)
    }

    @Test
    fun weekBlockHiddenAfterRollover() {
        val now = Instant.parse("2026-12-06T00:05:00Z")
        assertTrue(!WidgetContent.weekCurrent(full, now, ZoneOffset.UTC))
        val w = ready(WidgetContent.weekly(inputs(full, now))).body
        assertNull(w.dots)
        assertEquals(Text(TextRes.VALUE, listOf("—")), w.summary)
        val n = ready(WidgetContent.nextWorkout(inputs(full, now))).body
        assertEquals("Upper A", n.title)
        assertEquals("—", (WidgetContent.volume(inputs(full, now)) as Content.Ready).body.stats[0].value)
    }

    @Test
    fun weekTargetText() {
        assertEquals(
            Text(TextRes.WEEK_OF_TARGET, listOf("2", "4")),
            ready(WidgetContent.weekly(inputs(full))).body.summary,
        )
        assertEquals(
            Text(TextRes.WEEK_DONE, listOf("2")),
            ready(WidgetContent.weekly(inputs(load("no_program")))).body.summary,
        )
        val w = ready(WidgetContent.weekly(inputs(full))).body
        assertEquals(listOf(0, 1, 0, 1, 0, 0, 0), w.dots)
        assertEquals(5, w.todayIndex)
        assertEquals("1h 35m", w.trainingTime)
    }

    @Test
    fun nextWorkoutResumeWhileActive() {
        val r = ready(WidgetContent.nextWorkout(inputs(full)))
        assertEquals(Links.active(), r.link)
        assertEquals(Text(TextRes.RESUME), r.body.label)
        val idle = full.copy(training = full.training.copy(activeSession = null))
        val i = ready(WidgetContent.nextWorkout(inputs(idle)))
        assertEquals(Links.next("22222222-2222-4222-8222-222222222222"), i.link)
        assertEquals(Text(TextRes.POSITION_OF, listOf("2", "4")), i.body.position)
        assertEquals("Chest, Back, Shoulders", i.body.muscles)
        val np = ready(WidgetContent.nextWorkout(inputs(load("no_program").let {
            it.copy(training = it.training.copy(activeSession = null))
        })))
        assertEquals(Links.train(), np.link)
        assertEquals(Text(TextRes.CHOOSE_PROGRAM), np.body.message)
        assertEquals(Links.active(), ready(WidgetContent.nextWorkout(inputs(load("no_program")))).link)
    }

    @Test
    fun recoveryTopSixByLoad() {
        val groups = (1..8).map { RecoveryGroup("G$it", it * 100 % 900, it % 2 == 0) }
        val s = full.copy(training = full.training.copy(recovery = groups))
        val r = ready(WidgetContent.recovery(inputs(s)))
        assertEquals(6, r.body.rows.size)
        val loads = r.body.rows.map { it.loadFraction }
        assertEquals(loads.sortedDescending(), loads)
        assertEquals(Footer.ESTIMATE, r.footer)
        assertEquals(Links.recovery(), r.link)
        val expired = ready(WidgetContent.recovery(inputs(s, s.expiresAt)))
        assertEquals(Footer.ESTIMATE, expired.footer)
    }

    @Test
    fun recoveryRowsGetFatigueColours() {
        val groups = listOf(
            RecoveryGroup("A", 150, false),
            RecoveryGroup("B", 400, false),
            RecoveryGroup("C", 699, false),
            RecoveryGroup("D", 700, false),
            RecoveryGroup("E", 50, true),
        )
        val s = full.copy(training = full.training.copy(recovery = groups))
        val byGroup = ready(WidgetContent.recovery(inputs(s))).body.rows.associate { it.group to it.colour }
        assertEquals(MetricColour.FATIGUE_LIGHT, byGroup["A"])
        assertEquals(MetricColour.FATIGUE_MODERATE, byGroup["B"])
        assertEquals(MetricColour.FATIGUE_MODERATE, byGroup["C"])
        assertEquals(MetricColour.FATIGUE_HEAVY, byGroup["D"])
        assertEquals(MetricColour.TRAINING, byGroup["E"])
        assertNull(WidgetContent.fatigueColour(50, true))
        assertEquals(MetricColour.FATIGUE_HEAVY, WidgetContent.fatigueColour(700, false))
    }

    @Test
    fun recoveryDescriptionSpeaksLevelBeforeLoad() {
        val s = full.copy(training = full.training.copy(recovery = listOf(RecoveryGroup("Chest", 640, false))))
        val d = ready(WidgetContent.recovery(inputs(s))).body.contentDescription
        val load = d.indexOf(Text(TextRes.LOAD_PERCENT, listOf("64%")))
        assertTrue(load > 0)
        assertEquals(Text(TextRes.FATIGUE_MODERATE), d[load - 1])
    }

    @Test
    fun metricHealthWithoutConnection() {
        val r = ready(WidgetContent.metric(inputs(load("training_only")), Metric.STEPS))
        assertEquals(Text(TextRes.CONNECT_HEALTH), r.body.stats[0].message)
        assertEquals(Links.activity(), r.link)
    }

    @Test
    fun metricVolumeAndStreak() {
        assertEquals("8,400 kg", ready(WidgetContent.metric(inputs(full), Metric.VOLUME)).body.stats[0].value)
        val st = ready(WidgetContent.metric(inputs(full), Metric.STREAK))
        assertEquals("3", st.body.stats[0].value)
        assertEquals(Links.progress(), st.link)
    }

    @Test
    fun metricKeys() {
        assertEquals(Metric.WEIGHT, Metric.fromKey("weight"))
        assertEquals(Metric.ENERGY, Metric.fromKey(null))
        assertEquals(Metric.ENERGY, Metric.fromKey("nonsense"))
        for (m in Metric.entries) assertEquals(m, Metric.fromKey(m.key))
    }

    @Test
    fun sleepAndOverview() {
        val sl = ready(WidgetContent.sleep(inputs(full)))
        assertEquals("7h 15m", sl.body.asleep)
        assertEquals("81", sl.body.score)
        assertEquals(listOf("1h 10m", "1h 35m", "4h 30m"), sl.body.bars.map { it.value })
        val ov = ready(WidgetContent.healthOverview(inputs(full)))
        assertEquals(7, ov.body.stats.size)
        assertEquals("78.4 kg", ov.body.stats[6].value)
        assertEquals(Links.health(), ov.link)
        val exp = ready(WidgetContent.healthOverview(inputs(full, full.expiresAt)))
        assertTrue(exp.body.stats.all { it.value == "—" })
        assertEquals(Footer.UPDATE, exp.footer)
    }

    @Test
    fun todayComposesEverything() {
        val r = ready(WidgetContent.today(inputs(full)))
        assertEquals(Links.today(), r.link)
        assertEquals(Links.active(), r.body.session.link)
        assertEquals("72", r.body.energy.score)
        assertEquals("7h 15m", r.body.sleep.value)
        assertEquals(listOf("6,400", "54"), r.body.extras.map { it.value })
        assertNotNull(r.body.contentDescription.firstOrNull())
    }

    @Test
    fun noWordingLeaks() {
        val banned = Regex("plan|readiness|rest day", RegexOption.IGNORE_CASE)
        assertTrue(TextRes.entries.none { banned.containsMatchIn(it.name) })
    }

    @Test
    fun activeSessionHidesNextWorkoutDetails() {
        val active = full.training.activeSession!!.copy(title = "Run", kind = "activity", source = "watch")
        val s = full.copy(training = full.training.copy(activeSession = active))
        val b = ready(WidgetContent.nextWorkout(inputs(s))).body
        assertEquals("Run", b.title)
        assertEquals(Text(TextRes.RESUME), b.label)
        assertNull(b.program)
        assertNull(b.position)
        assertNull(b.counts)
        assertNull(b.muscles)
        val t = ready(WidgetContent.today(inputs(s))).body.session
        assertEquals("Run", t.title)
        assertNull(t.position)
    }

    @Test
    fun noSnapshotTextAndLink() {
        assertEquals(Text(TextRes.OPEN_TO_SET_UP), WidgetContent.noSnapshotText)
        assertEquals(Links.today(), WidgetContent.noSnapshotLink)
    }

    @Test
    fun notConnectedBeatsExpired() {
        val s = load("training_only")
        assertEquals(HealthState.NOT_CONNECTED, WidgetContent.healthState(s, s.expiresAt.plusSeconds(5)))
        val r = ready(WidgetContent.energy(inputs(s, s.expiresAt.plusSeconds(5))))
        assertEquals(Text(TextRes.CONNECT_HEALTH), r.body.message)
        assertNull(r.footer)
    }

    @Test
    fun learningWhenExpiredShowsMissing() {
        val s = load("energy_learning")
        val r = ready(WidgetContent.energy(inputs(s, s.expiresAt)))
        assertEquals("—", r.body.score)
        assertNull(r.body.learning)
        assertEquals(Footer.UPDATE, r.footer)
    }

    @Test
    fun learningSingularDay() {
        val s = withHealth { it.copy(energy = Energy.Learning(1)) }
        assertEquals(Text(TextRes.DAY_TO_LEARN), ready(WidgetContent.energy(inputs(s))).body.learning)
    }

    @Test
    fun staleWeightKeepsAsOfAndDate() {
        val s = withHealth { it.copy(stale = true) }
        val w = ready(WidgetContent.body(inputs(s))).body.stats[0]
        assertEquals(Text(TextRes.AS_OF, listOf("10:30")), w.note)
        assertEquals(Text(TextRes.VALUE, listOf("Dec 3")), w.detail)
    }

    @Test
    fun recoveryDescriptionAlwaysEndsWithEstimate() {
        val empty = full.copy(training = full.training.copy(recovery = emptyList()))
        assertEquals(
            Text(TextRes.ESTIMATED_RECOVERY),
            ready(WidgetContent.recovery(inputs(empty))).body.contentDescription.last(),
        )
        val d = ready(WidgetContent.recovery(inputs(full))).body.contentDescription
        assertEquals(Text(TextRes.ESTIMATED_RECOVERY), d.last())
        assertTrue(d.contains(Text(TextRes.LOAD_PERCENT, listOf("64%"))))
        assertTrue(d.contains(Text(TextRes.RECOVERED)))
    }

    private val staleAsOf = Text(TextRes.AS_OF, listOf("06:45"))

    @Test
    fun metricEnergyStaleShowsAsOf() {
        val fresh = ready(WidgetContent.metric(inputs(full), Metric.ENERGY)).body.stats[0]
        assertNull(fresh.note)
        val stale = withHealth { it.copy(stale = true) }
        val stat = ready(WidgetContent.metric(inputs(stale), Metric.ENERGY)).body.stats[0]
        assertEquals(staleAsOf, stat.note)
    }

    @Test
    fun todayStaleCarriesNote() {
        assertNull(ready(WidgetContent.today(inputs(full))).body.energy.staleNote)
        val stale = withHealth { it.copy(stale = true) }
        assertEquals(staleAsOf, ready(WidgetContent.today(inputs(stale))).body.energy.staleNote)
    }

    @Test
    fun healthOverviewShowsAsOfWhenOnlyEnergyIsStale() {
        val s = withHealth { it.copy(stale = true, sleep = null, heart = null, activity = null, body = null) }
        val stats = ready(WidgetContent.healthOverview(inputs(s))).body.stats
        assertEquals(staleAsOf, stats[0].note)
    }

    @Test
    fun restingHrAndHrvCarryUnits() {
        val stats = ready(WidgetContent.heart(inputs(full))).body.stats
        assertEquals(Text(TextRes.UNIT_BPM), stats[0].unit)
        assertEquals(Text(TextRes.UNIT_MS), stats[1].unit)
        assertNull(ready(WidgetContent.activity(inputs(full))).body.stats[0].unit)
        assertTrue(stats[0].contentDescription.contains(Text(TextRes.UNIT_BPM)))
        assertTrue(stats[1].contentDescription.contains(Text(TextRes.UNIT_MS)))
    }
}
