package `in`.beyondrep.wear.complication

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.util.concurrent.TimeUnit

/**
 * Asks complications and Tiles to update once the passive throttle window ends. A passive batch
 * inside the window is saved but its update request would otherwise be dropped, leaving the face
 * on an older step count until a later batch; this delayed request shows the latest saved values.
 */
class ComplicationUpdateWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        ComplicationUpdates.requestAll(applicationContext)
        return Result.success()
    }

    companion object {
        private const val NAME = "beyondrep_complication_trailing"

        /**
         * One pending request is enough: it reads the journal when it runs, so later batches in the
         * same window keep it ([ExistingWorkPolicy.KEEP]) instead of moving it later.
         */
        fun scheduleAfter(context: Context, delayMs: Long) {
            val request = OneTimeWorkRequestBuilder<ComplicationUpdateWorker>()
                .setInitialDelay(delayMs, TimeUnit.MILLISECONDS)
                .build()
            try {
                WorkManager.getInstance(context.applicationContext).enqueueUniqueWork(NAME, ExistingWorkPolicy.KEEP, request)
            } catch (_: Exception) {
                // WorkManager is not available (not initialized): the next passive batch asks again.
            }
        }
    }
}
