package `in`.beyondrep.app.widgets

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.TimeUnit

/**
 * Re-renders widgets when the snapshot expires (values turn to "—") or the week rolls over on
 * Sunday 00:00, whichever is first ([RefreshTime]), then schedules the next one. One unique
 * one-time request; no exact alarms, no polling, no health reads.
 */
class ExpiryWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        WidgetRefresher.updateAllWidgets(applicationContext)
        WidgetRefresher.guarded { schedule(applicationContext) }
        return Result.success()
    }

    companion object {
        private const val NAME = "beyondrep_widget_expiry"

        /** Schedules the next refresh, or cancels it when there is no snapshot. */
        suspend fun schedule(context: Context) {
            val snapshot = withContext(Dispatchers.IO) { SnapshotReader.read(snapshotFile(context)) }
            val now = Instant.now()
            val work = WorkManager.getInstance(context)
            val next = RefreshTime.next(snapshot, now, ZoneId.systemDefault())
            if (next == null) {
                work.cancelUniqueWork(NAME)
                return
            }
            val request = OneTimeWorkRequestBuilder<ExpiryWorker>()
                .setInitialDelay(next.toEpochMilli() - now.toEpochMilli(), TimeUnit.MILLISECONDS)
                .build()
            work.enqueueUniqueWork(NAME, ExistingWorkPolicy.REPLACE, request)
        }
    }
}
