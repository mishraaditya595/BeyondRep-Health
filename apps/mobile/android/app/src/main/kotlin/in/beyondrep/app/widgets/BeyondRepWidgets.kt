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
import `in`.beyondrep.app.widgets.ui.WeeklyLayout
import `in`.beyondrep.app.widgets.ui.WidgetSizes.LARGE
import `in`.beyondrep.app.widgets.ui.WidgetSizes.MEDIUM
import `in`.beyondrep.app.widgets.ui.WidgetSizes.SMALL
import `in`.beyondrep.app.widgets.ui.WidgetUi
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.unit.DpSize
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.glance.GlanceId
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.provideContent
import androidx.glance.currentState
import androidx.glance.state.GlanceStateDefinition
import androidx.glance.state.PreferencesGlanceStateDefinition
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant
import java.time.ZoneId

/** The snapshot file PR 1's WidgetBridge writes. Widgets only read it (ADR-0024). */
fun snapshotFile(context: Context): File = File(context.noBackupFilesDir, "widgets/snapshot.json")

/**
 * Bumped by [WidgetRefresher] and [ExpiryWorker] before `updateAll`. A running Glance session does
 * not call `provideGlance` again on update and only recomposes on state it reads, so every widget
 * reads this to re-read the file and the clock.
 */
object SnapshotSignal {
    private val state = MutableStateFlow(0L)
    val version: StateFlow<Long> = state

    fun bump() = state.update { it + 1 }
}

/** What a layout renders from: the snapshot (or null) and the clock at the time it was read. */
private class Loaded(val snapshot: Snapshot?, val now: Instant)

private suspend fun load(file: File): Loaded = withContext(Dispatchers.IO) {
    Loaded(SnapshotReader.read(file), Instant.now())
}

/**
 * Base for the 13 widgets: reads the snapshot on IO, builds content with the device clock and zone,
 * renders [Layout]. No values are written, copied or logged anywhere.
 */
abstract class BeyondRepWidget(sizes: Set<DpSize>) : GlanceAppWidget() {
    override val sizeMode: SizeMode = SizeMode.Responsive(sizes)

    @Composable
    protected abstract fun Layout(inputs: ContentInputs, ui: WidgetUi)

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val file = snapshotFile(context)
        val initial = load(file)
        val ui = WidgetUi.of(context)
        provideContent {
            val version by SnapshotSignal.version.collectAsState()
            val loaded by produceState(initial, version) { value = load(file) }
            Layout(ContentInputs(loaded.snapshot, loaded.now, ZoneId.systemDefault()), ui)
        }
    }
}

class TodayWidget : BeyondRepWidget(setOf(MEDIUM, LARGE)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = TodayLayout(WidgetContent.today(inputs), ui)
}

class NextWorkoutWidget : BeyondRepWidget(setOf(SMALL, MEDIUM)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = NextWorkoutLayout(WidgetContent.nextWorkout(inputs), ui)
}

class EnergyWidget : BeyondRepWidget(setOf(SMALL)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = EnergyLayout(WidgetContent.energy(inputs), ui)
}

class WeeklyWidget : BeyondRepWidget(setOf(MEDIUM)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = WeeklyLayout(WidgetContent.weekly(inputs), ui)
}

class RecoveryWidget : BeyondRepWidget(setOf(MEDIUM)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = RecoveryLayout(WidgetContent.recovery(inputs), ui)
}

class SleepWidget : BeyondRepWidget(setOf(SMALL, MEDIUM)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = SleepLayout(WidgetContent.sleep(inputs), ui)
}

class HealthOverviewWidget : BeyondRepWidget(setOf(LARGE)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) =
        HealthOverviewLayout(WidgetContent.healthOverview(inputs), ui)
}

class VolumeWidget : BeyondRepWidget(setOf(SMALL)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = VolumeLayout(WidgetContent.volume(inputs), ui)
}

class StreakWidget : BeyondRepWidget(setOf(SMALL)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = StreakLayout(WidgetContent.streak(inputs), ui)
}

class ActivityWidget : BeyondRepWidget(setOf(SMALL)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = ActivityLayout(WidgetContent.activity(inputs), ui)
}

class HeartWidget : BeyondRepWidget(setOf(SMALL)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = HeartLayout(WidgetContent.heart(inputs), ui)
}

class BodyWidget : BeyondRepWidget(setOf(SMALL)) {
    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) = BodyLayout(WidgetContent.body(inputs), ui)
}

/**
 * The configurable widget. Its Glance state holds only the chosen metric key (Task 5's setup screen
 * writes it); no key means Energy.
 */
class MetricWidget : BeyondRepWidget(setOf(SMALL)) {
    override val stateDefinition: GlanceStateDefinition<*> = PreferencesGlanceStateDefinition

    @Composable
    override fun Layout(inputs: ContentInputs, ui: WidgetUi) {
        val metric = Metric.fromKey(currentState(METRIC_KEY))
        MetricLayout(WidgetContent.metric(inputs, metric), ui)
    }

    companion object {
        val METRIC_KEY: Preferences.Key<String> = stringPreferencesKey("metric")
    }
}

/** Every widget, for [WidgetRefresher] and [ExpiryWorker]. */
object BeyondRepWidgets {
    fun all(): List<GlanceAppWidget> = listOf(
        TodayWidget(), NextWorkoutWidget(), EnergyWidget(), WeeklyWidget(), RecoveryWidget(), SleepWidget(),
        HealthOverviewWidget(), VolumeWidget(), StreakWidget(), ActivityWidget(), HeartWidget(), BodyWidget(),
        MetricWidget(),
    )
}

class TodayWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = TodayWidget()
}

class NextWorkoutWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = NextWorkoutWidget()
}

class EnergyWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = EnergyWidget()
}

class WeeklyWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = WeeklyWidget()
}

class RecoveryWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = RecoveryWidget()
}

class SleepWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = SleepWidget()
}

class HealthOverviewWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = HealthOverviewWidget()
}

class VolumeWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = VolumeWidget()
}

class StreakWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = StreakWidget()
}

class ActivityWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = ActivityWidget()
}

class HeartWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = HeartWidget()
}

class BodyWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = BodyWidget()
}

class MetricWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget: GlanceAppWidget = MetricWidget()
}
