package `in`.beyondrep.wear.passive

import android.os.SystemClock
import androidx.health.services.client.PassiveListenerService
import androidx.health.services.client.data.DataPointContainer
import androidx.health.services.client.data.DataType
import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.complication.ComplicationUpdateWorker
import `in`.beyondrep.wear.complication.ComplicationUpdates
import `in`.beyondrep.wear.core.complication.UpdateThrottle
import `in`.beyondrep.wear.core.glance.LocalDay
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import kotlin.math.roundToInt

/**
 * Receives today's steps and heart rate from Health Services and keeps only the latest values in
 * the journal's `passive_today` row. Steps count for the local date their interval ends on, heart
 * rate for the date of its sample; a point from another date is dropped. Values never enter a
 * message, the outbox, a log or a notification. Complications are asked to update at most once
 * every 10 minutes; a batch inside that window asks once the window ends, so the face never keeps
 * an older count after the last batch.
 */
class PassiveDataService : PassiveListenerService() {
    override fun onNewDataPointsReceived(dataPoints: DataPointContainer) {
        val now = Instant.now()
        val zone = ZoneId.systemDefault()
        val today = LocalDay.date(now, zone)
        val boot = Instant.ofEpochMilli(now.toEpochMilli() - SystemClock.elapsedRealtime())
        val steps = dataPoints.getData(DataType.STEPS_DAILY)
            .map { it.value to it.getEndInstant(boot) }
            .filter { (_, end) -> LocalDay.date(end, zone) == today }
            .maxByOrNull { (_, end) -> end }
            ?.first
        val heart = dataPoints.getData(DataType.HEART_RATE_BPM)
            .map { it.value to it.getTimeInstant(boot) }
            .filter { (bpm, at) -> bpm > 0 && LocalDay.date(at, zone) == today }
            .maxByOrNull { (_, at) -> at }
        if (steps == null && heart == null) return
        val app = applicationContext
        scope.launch {
            try {
                val graph = WatchGraph.get(app)
                val saved = withContext(graph.dispatcher) {
                    val key = graph.journal.binding()?.accountKey ?: return@withContext null
                    graph.journal.savePassive(
                        key, LocalDay.string(today), steps?.toInt(), heart?.first?.roundToInt(), heart?.second?.toEpochMilli(),
                    )
                }
                when (saved) {
                    null -> PassiveRegistration.unregister(app)
                    true -> throttle.decide(System.currentTimeMillis())
                        ?.let { ComplicationUpdateWorker.scheduleAfter(app, it) }
                        ?: ComplicationUpdates.requestAll(app)
                    false -> Unit
                }
            } catch (_: Exception) {
                // The journal is not readable; the next batch tries again. Values are never logged.
            }
        }
    }

    override fun onPermissionLost() {
        // Register again with the types whose permissions remain.
        PassiveRegistration.registerAsync(applicationContext)
    }

    private companion object {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val throttle = UpdateThrottle()
    }
}
