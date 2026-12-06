package `in`.beyondrep.wear.complication

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.core.complication.ComplicationRefresh
import `in`.beyondrep.wear.core.glance.LocalDay
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.TimeUnit

/**
 * Runs just after local midnight: drops yesterday's passive row, asks complications and Tiles
 * for new content (yesterday's health shows "—") and schedules the next midnight.
 */
class MidnightWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val now = Instant.now()
        val zone = ZoneId.systemDefault()
        try {
            val graph = WatchGraph.get(applicationContext)
            withContext(graph.dispatcher) {
                graph.journal.binding()?.accountKey?.let { key ->
                    graph.journal.passiveToday(key, LocalDay.string(LocalDay.date(now, zone)))
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // The journal is not readable; the content check at read time still hides old values.
        }
        ComplicationUpdates.requestAll(applicationContext)
        // Appended after this run, so scheduling does not cancel the running worker.
        schedule(applicationContext, replace = false)
        return Result.success()
    }

    companion object {
        private const val NAME = "beyondrep_complication_midnight"

        /** [replace] reschedules (app start, boot, zone change); otherwise the next run follows this one. */
        fun schedule(context: Context, replace: Boolean, now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()) {
            val delay = ComplicationRefresh.millisUntilNextMidnight(now, zone) + 1_000L
            val request = OneTimeWorkRequestBuilder<MidnightWorker>().setInitialDelay(delay, TimeUnit.MILLISECONDS).build()
            try {
                WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(
                    NAME, if (replace) ExistingWorkPolicy.REPLACE else ExistingWorkPolicy.APPEND_OR_REPLACE, request,
                )
            } catch (_: Exception) {
                // WorkManager is not available (not initialized): the next app start schedules again.
            }
        }
    }
}
