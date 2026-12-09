package `in`.beyondrep.app.widgets

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.time.Instant
import java.time.ZoneId
import java.util.concurrent.TimeUnit

/** Guards read-modify-write and publish of the snapshot file inside the app process. */
object SnapshotFileLock

/**
 * Keeps today's steps and active energy in the widget snapshot current while the app is closed
 * (ADR-0024 amendment). Every 15 minutes (WorkManager's minimum) it reads two Health Connect
 * sums and patches only `health.activity` in the existing file with [SnapshotPatcher], then
 * redraws the widgets. It does nothing without a snapshot that has connected health, without
 * the background-read permission, or when Health Connect is unavailable. Nothing is logged or
 * kept; a sum Health Connect does not return leaves the file as it is, never 0.
 */
class HealthSnapshotWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext
        val file = snapshotFile(app)
        if (!file.exists()) return Result.success()
        try {
            val client = HealthConnectClient.getOrCreate(app)
            val granted = client.permissionController.getGrantedPermissions()
            if (BACKGROUND !in granted || HealthPermission.getReadPermission(StepsRecord::class) !in granted) {
                return Result.success()
            }
            val zone = ZoneId.systemDefault()
            val now = Instant.now()
            val start = now.atZone(zone).toLocalDate().atStartOfDay(zone).toInstant()
            val sums = client.aggregate(
                AggregateRequest(
                    metrics = setOf(StepsRecord.COUNT_TOTAL, ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL),
                    timeRangeFilter = TimeRangeFilter.between(start, now),
                ),
            )
            val steps = sums[StepsRecord.COUNT_TOTAL]
            val kcal = sums[ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL]?.inKilocalories?.toLong()
            val patched = withContext(Dispatchers.IO) {
                // Same lock as the bridge's publish, so a newer file from the app is never overwritten.
                synchronized(SnapshotFileLock) {
                    val current = file.readText(Charsets.UTF_8)
                    SnapshotPatcher.patch(current, steps, kcal, now, zone)?.also { write(file, it) }
                }
            }
            if (patched != null) WidgetRefresher.updateAllWidgets(app)
        } catch (_: Exception) {
            // Health Connect missing, a permission revoked or a read failed: keep the file.
        }
        return Result.success()
    }

    private fun write(file: File, json: String) {
        val temp = File(file.parentFile, "snapshot.json.tmp")
        FileOutputStream(temp).use { out ->
            out.write(json.toByteArray(Charsets.UTF_8))
            out.fd.sync()
        }
        if (!temp.renameTo(file)) {
            temp.delete()
            throw java.io.IOException()
        }
    }

    companion object {
        private const val NAME = "beyondrep_widget_health"
        private const val BACKGROUND = "android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND"

        /** One unique periodic request; keeps an existing one. */
        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<HealthSnapshotWorker>(15, TimeUnit.MINUTES).build()
            WorkManager.getInstance(context)
                .enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }
}
