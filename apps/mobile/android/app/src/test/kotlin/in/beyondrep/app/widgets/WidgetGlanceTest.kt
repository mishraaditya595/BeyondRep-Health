package `in`.beyondrep.app.widgets

import android.content.Context
import `in`.beyondrep.app.widgets.ui.EnergyLayout
import `in`.beyondrep.app.widgets.ui.TodayLayout
import `in`.beyondrep.app.widgets.ui.WidgetSizes
import `in`.beyondrep.app.widgets.ui.WidgetUi
import androidx.glance.GlanceId
import androidx.glance.action.ActionParameters
import androidx.glance.action.actionParametersOf
import androidx.glance.appwidget.action.ActionCallback
import androidx.glance.appwidget.action.actionRunCallback
import androidx.glance.appwidget.testing.unit.hasRunCallbackClickAction
import androidx.glance.appwidget.testing.unit.runGlanceAppWidgetUnitTest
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

    private fun inputs(s: Snapshot?) = ContentInputs(s, noon, ZoneOffset.UTC, Locale.US)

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

    class LinkProbe : ActionCallback {
        override suspend fun onAction(context: Context, glanceId: GlanceId, parameters: ActionParameters) = Unit
    }

    private companion object {
        val LINK = ActionParameters.Key<String>("link")
    }
}
