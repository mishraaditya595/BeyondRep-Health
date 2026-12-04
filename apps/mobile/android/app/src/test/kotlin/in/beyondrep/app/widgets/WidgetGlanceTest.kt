package `in`.beyondrep.app.widgets

import android.content.Context
import `in`.beyondrep.app.widgets.ui.ActivityLayout
import `in`.beyondrep.app.widgets.ui.BodyLayout
import `in`.beyondrep.app.widgets.ui.EnergyLayout
import `in`.beyondrep.app.widgets.ui.HealthOverviewLayout
import `in`.beyondrep.app.widgets.ui.HeartLayout
import `in`.beyondrep.app.widgets.ui.MetricLayout
import `in`.beyondrep.app.widgets.ui.NextWorkoutLayout
import `in`.beyondrep.app.widgets.ui.RecoveryLayout
import `in`.beyondrep.app.widgets.ui.SleepLayout
import `in`.beyondrep.app.widgets.ui.StreakLayout
import `in`.beyondrep.app.widgets.ui.TodayLayout
import `in`.beyondrep.app.widgets.ui.VolumeLayout
import `in`.beyondrep.app.widgets.ui.WEEK_DOT_TAG
import `in`.beyondrep.app.widgets.ui.WeeklyLayout
import `in`.beyondrep.app.widgets.ui.WidgetSizes
import `in`.beyondrep.app.widgets.ui.WidgetUi
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.glance.GlanceId
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.testing.unit.hasRunCallbackClickAction
import androidx.glance.appwidget.testing.unit.runGlanceAppWidgetUnitTest
import androidx.glance.testing.GlanceNodeMatcher
import androidx.glance.testing.unit.MappedNode
import androidx.glance.testing.unit.hasTestTag
import androidx.glance.testing.unit.hasTextEqualTo
import org.junit.Test
import java.time.Instant
import java.time.ZoneOffset
import java.util.Locale

/**
 * Renders layouts with glance-appwidget-testing, without Robolectric: [WidgetUi] stands in for the
 * Context (text) and the activity intent (a run-callback action carrying the link).
 */
class WidgetGlanceTest {
    private val full: Snapshot = run {
        val json = checkNotNull(javaClass.classLoader!!.getResourceAsStream("valid/full.json"))
            .use { String(it.readBytes(), Charsets.UTF_8) }
        checkNotNull(SnapshotReader.parse(json))
    }
    private val noon = Instant.parse("2026-12-04T10:40:00Z")

    private fun inputs(s: Snapshot?, now: Instant = noon) = ContentInputs(s, now, ZoneOffset.UTC, Locale.US)

    private val ui = WidgetUi(
        text = { p ->
            when (p.res) {
                TextRes.VALUE -> p.args.single()
                TextRes.OPEN_TO_SET_UP -> "Open BeyondRep to set up"
                else -> p.res.name + p.args
            }
        },
        open = { link -> actionRunCallback<LinkProbe>(actionParametersOf(LINK to link)) },
    )

    @Test
    fun todayMediumShowsSessionTitleAndEnergyScore() = runGlanceAppWidgetUnitTest {
        setAppWidgetSize(WidgetSizes.MEDIUM)
        provideComposable { TodayLayout(WidgetContent.today(inputs(full)), ui) }
        onNode(hasTextEqualTo("Upper A")).assertExists()
        onNode(hasTextEqualTo("72")).assertExists()
    }

    @Test
    fun todayMediumShowsAsOfWhenStale() = runGlanceAppWidgetUnitTest {
        val stale = full.copy(health = full.health!!.copy(stale = true))
        setAppWidgetSize(WidgetSizes.MEDIUM)
        provideComposable { TodayLayout(WidgetContent.today(inputs(stale)), ui) }
        onNode(hasTextEqualTo("AS_OF[06:45]")).assertExists()
    }

    @Test
    fun noSnapshotAsksToSetUp() = runGlanceAppWidgetUnitTest {
        setAppWidgetSize(WidgetSizes.SMALL)
        provideComposable { EnergyLayout(WidgetContent.energy(inputs(null)), ui) }
        onNode(hasTextEqualTo("Open BeyondRep to set up")).assertExists()
        onNode(hasRunCallbackClickAction<LinkProbe>(actionParametersOf(LINK to Links.today()))).assertExists()
    }

    @Test
    fun energyCardOpensEnergy() = runGlanceAppWidgetUnitTest {
        setAppWidgetSize(WidgetSizes.SMALL)
        provideComposable { EnergyLayout(WidgetContent.energy(inputs(full)), ui) }
        onNode(
            hasRunCallbackClickAction<LinkProbe>(actionParametersOf(LINK to "beyondrep://open/health/energy")),
        ).assertExists()
    }

    @Test
    fun weeklyDrawsAllSevenDots() = runGlanceAppWidgetUnitTest {
        setAppWidgetSize(WidgetSizes.MEDIUM)
        provideComposable { WeeklyLayout(WidgetContent.weekly(inputs(full)), ui) }
        onAllNodes(hasTestTag(WEEK_DOT_TAG)).assertCountEquals(7)
    }

    /**
     * Glance keeps only the first 10 children of a container and drops the rest without a warning
     * (RemoteViewsTranslator). Every layout, at every size, fresh, stale and expired, stays within it.
     */
    @Test
    fun noContainerHasMoreThanTenChildren() {
        val stale = full.copy(health = full.health!!.copy(stale = true))
        val expired = Instant.parse("2026-12-05T01:00:00Z")
        val cases = listOf(inputs(full), inputs(stale), inputs(full, expired), inputs(full.copy(health = null)))
        val small = WidgetSizes.SMALL
        val medium = WidgetSizes.MEDIUM
        val large = WidgetSizes.LARGE
        val layouts = listOf(
            Sized(listOf(medium, large)) { i -> TodayLayout(WidgetContent.today(i), ui) },
            Sized(listOf(small, medium)) { i -> NextWorkoutLayout(WidgetContent.nextWorkout(i), ui) },
            Sized(listOf(small)) { i -> EnergyLayout(WidgetContent.energy(i), ui) },
            Sized(listOf(medium)) { i -> WeeklyLayout(WidgetContent.weekly(i), ui) },
            Sized(listOf(medium)) { i -> RecoveryLayout(WidgetContent.recovery(i), ui) },
            Sized(listOf(small, medium)) { i -> SleepLayout(WidgetContent.sleep(i), ui) },
            Sized(listOf(large)) { i -> HealthOverviewLayout(WidgetContent.healthOverview(i), ui) },
            Sized(listOf(small)) { i -> VolumeLayout(WidgetContent.volume(i), ui) },
            Sized(listOf(small)) { i -> StreakLayout(WidgetContent.streak(i), ui) },
            Sized(listOf(small)) { i -> ActivityLayout(WidgetContent.activity(i), ui) },
            Sized(listOf(small)) { i -> HeartLayout(WidgetContent.heart(i), ui) },
            Sized(listOf(small)) { i -> BodyLayout(WidgetContent.body(i), ui) },
            Sized(listOf(small)) { i -> MetricLayout(WidgetContent.metric(i, Metric.WEIGHT), ui) },
        )
        val tooMany = GlanceNodeMatcher<MappedNode>("more than 10 children") { it.children().size > 10 }
        for (layout in layouts) {
            for (size in layout.sizes) {
                for (case in cases) {
                    runGlanceAppWidgetUnitTest {
                        setAppWidgetSize(size)
                        provideComposable { layout.render(case) }
                        onAllNodes(tooMany).assertCountEquals(0)
                    }
                }
            }
        }
    }

    private class Sized(val sizes: List<DpSize>, val render: @Composable (ContentInputs) -> Unit)

    class LinkProbe : ActionCallback {
        override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) = Unit
    }

    private companion object {
        val LINK = ActionParameters.Key<String>("link")
    }
}
