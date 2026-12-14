package `in`.beyondrep.app.watch

import android.content.Context
import android.net.Uri
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.google.android.gms.wearable.DataClient
import com.google.android.gms.wearable.DataMapItem
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.Period
import java.time.ZoneId
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlin.math.roundToLong

/**
 * Keeps the watch's sleep and steps current while the phone app is closed (ADR-0024 amendment
 * 2026-12-14). Every 15 minutes (WorkManager's minimum) it refreshes the phone's own
 * `/beyondrep/context/health_snapshot` Data Layer item from Health Connect with
 * [WatchHealthPatch]: today's steps and active energy on every run; last night's sleep and the
 * week's sleep and steps while today has no sleep, which a new day never has (at most once an hour).
 *
 * It does nothing without that item (signed out, health off in the app, no watch), without
 * Health Connect or without the background-read permission. The write happens under
 * [WatchContextLock] and only if the phone app has not replaced the item meanwhile. Nothing is
 * logged; a read that fails leaves the item as it is, and a missing value is never sent as 0.
 */
class WatchHealthWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext
        try {
            val dataClient = Wearable.getDataClient(app)
            val current = readItem(dataClient) ?: return Result.success()
            val zone = ZoneId.systemDefault()
            val readAt = Instant.now()
            val plan = WatchHealthPatch.readPlan(current.json, readAt, zone) ?: return Result.success()

            val client = HealthConnectClient.getOrCreate(app)
            val granted = client.permissionController.getGrantedPermissions()
            if (BACKGROUND !in granted) return Result.success()
            val canSteps = HealthPermission.getReadPermission(StepsRecord::class) in granted
            val canKcal = HealthPermission.getReadPermission(ActiveCaloriesBurnedRecord::class) in granted
            val canSleep = HealthPermission.getReadPermission(SleepSessionRecord::class) in granted

            val today = LocalDate.ofInstant(readAt, zone)
            val (steps, kcal) = todaySums(client, canSteps, canKcal, today, readAt, zone)

            // A new day has no sleep yet, so it reads too, but never more than once an hour.
            val fullRead = plan.missingSleep && fullReadDue(app, readAt)
            var nights: List<SleepNight>? = null
            var daily: Map<LocalDate, Long>? = null
            if (fullRead) {
                markFullRead(app, readAt)
                if (canSleep) nights = guarded { readNights(client, today, readAt, zone) }
                if (canSteps) daily = guarded { dailySteps(client, today, zone) }
            }

            val readings = WatchHealthReadings(steps, kcal, nights, daily)
            WatchContextLock.mutex.withLock {
                // The phone app may have written or deleted the item while Health Connect was read.
                val latest = readItem(dataClient) ?: return@withLock
                if (messageId(latest.json) != messageId(current.json)) return@withLock
                val now = Instant.now()
                val patched = WatchHealthPatch.patch(latest.json, readings, readAt, now, zone, UUID.randomUUID().toString())
                    ?: return@withLock
                val request = PutDataMapRequest.create(PATH)
                request.dataMap.putString(JSON_KEY, patched.json)
                val put = request.asPutDataRequest()
                if (patched.urgent) put.setUrgent()
                dataClient.putDataItem(put).await()
                Unit
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // No Play services or Health Connect, a permission revoked or a read failed: keep the item.
        }
        return Result.success()
    }

    private class Item(val json: String)

    private suspend fun readItem(dataClient: DataClient): Item? {
        val uri = Uri.Builder().scheme("wear").authority("*").path(PATH).build()
        val buffer = dataClient.getDataItems(uri).await()
        try {
            for (item in buffer) {
                val json = DataMapItem.fromDataItem(item).dataMap.getString(JSON_KEY) ?: continue
                return Item(json)
            }
            return null
        } finally {
            buffer.release()
        }
    }

    private fun messageId(json: String): String? = try {
        JSONObject(json).optString("message_id").ifEmpty { null }
    } catch (_: Exception) {
        null
    }

    private suspend fun todaySums(
        client: HealthConnectClient,
        canSteps: Boolean,
        canKcal: Boolean,
        today: LocalDate,
        now: Instant,
        zone: ZoneId,
    ): Pair<Long?, Long?> {
        // Only metrics whose read permission is granted: one without it fails the whole call.
        val metrics = buildSet {
            if (canSteps) add(StepsRecord.COUNT_TOTAL)
            if (canKcal) add(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL)
        }
        if (metrics.isEmpty()) return null to null
        val start = today.atStartOfDay(zone).toInstant()
        val sums = guarded {
            client.aggregate(AggregateRequest(metrics = metrics, timeRangeFilter = TimeRangeFilter.between(start, now)))
        } ?: return null to null
        val steps = sums[StepsRecord.COUNT_TOTAL]
        val kcal = sums[ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL]?.inKilocalories?.roundToLong()
        return steps to kcal
    }

    /** Nights ending in the 7 days to today; from 18:00 the evening before the first, as the app reads. */
    private suspend fun readNights(client: HealthConnectClient, today: LocalDate, now: Instant, zone: ZoneId): List<SleepNight> {
        val from = today.minusDays(7).atTime(18, 0).atZone(zone).toInstant()
        val sessions = mutableListOf<SleepSessionInput>()
        var pageToken: String? = null
        do {
            val response = client.readRecords(
                ReadRecordsRequest(
                    recordType = SleepSessionRecord::class,
                    timeRangeFilter = TimeRangeFilter.between(from, now),
                    pageToken = pageToken,
                ),
            )
            for (r in response.records) {
                sessions += SleepSessionInput(
                    start = r.startTime,
                    end = r.endTime,
                    sourceKey = r.metadata.dataOrigin.packageName,
                    stages = r.stages.map { SleepStageInput(it.startTime, it.endTime, it.stage) },
                )
            }
            pageToken = response.pageToken
        } while (!pageToken.isNullOrEmpty())
        return WatchSleepNights.build(WatchSleepNights.segmentsOf(sessions), zone)
    }

    /** Steps of each of the 6 days before today, by local day; a day with none is left out. */
    private suspend fun dailySteps(client: HealthConnectClient, today: LocalDate, zone: ZoneId): Map<LocalDate, Long> {
        val groups = client.aggregateGroupByPeriod(
            AggregateGroupByPeriodRequest(
                metrics = setOf(StepsRecord.COUNT_TOTAL),
                timeRangeFilter = TimeRangeFilter.between(
                    today.minusDays(6).atStartOfDay(),
                    today.atStartOfDay(),
                ),
                timeRangeSlicer = Period.ofDays(1),
            ),
        )
        return buildMap {
            for (g in groups) g.result[StepsRecord.COUNT_TOTAL]?.let { put(g.startTime.toLocalDate(), it) }
        }
    }

    private suspend fun <T> guarded(block: suspend () -> T): T? = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    /** At most one sleep and week read an hour while today has no sleep; only a time is kept. */
    private suspend fun fullReadDue(context: Context, now: Instant): Boolean = withContext(Dispatchers.IO) {
        val last = stampFile(context).takeIf { it.exists() }?.readText()?.trim()?.toLongOrNull()
            ?: return@withContext true
        Duration.between(Instant.ofEpochMilli(last), now) >= Duration.ofMinutes(60) || last > now.toEpochMilli()
    }

    private suspend fun markFullRead(context: Context, now: Instant) = withContext(Dispatchers.IO) {
        stampFile(context).writeText(now.toEpochMilli().toString())
    }

    private fun stampFile(context: Context) = File(context.noBackupFilesDir, "watch_health_full_read")

    companion object {
        private const val NAME = "beyondrep_watch_health"
        private const val PATH = "/beyondrep/context/health_snapshot"
        private const val JSON_KEY = "json"
        private const val BACKGROUND = "android.permission.health.READ_HEALTH_DATA_IN_BACKGROUND"

        /** One unique periodic request; keeps an existing one. */
        fun schedule(context: Context) {
            val request = PeriodicWorkRequestBuilder<WatchHealthWorker>(15, TimeUnit.MINUTES).build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.KEEP, request)
        }

        fun cancel(context: Context) {
            WorkManager.getInstance(context).cancelUniqueWork(NAME)
        }
    }
}
