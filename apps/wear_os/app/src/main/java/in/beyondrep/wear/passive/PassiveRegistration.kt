package `in`.beyondrep.wear.passive

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import androidx.health.services.client.HealthServices
import androidx.health.services.client.data.DataType
import androidx.health.services.client.data.PassiveListenerConfig
import androidx.work.CoroutineWorker
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import `in`.beyondrep.wear.app.WatchGraph
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.guava.await
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Registers [PassiveDataService] with Health Services for today's steps (`STEPS_DAILY`, needs
 * `ACTIVITY_RECOGNITION`) and heart rate (`HEART_RATE_BPM`, needs `BODY_SENSORS` and, from API 33,
 * `BODY_SENSORS_BACKGROUND`), only the types whose permissions are granted and only while an
 * account is bound. Calories are not registered: Health Services' daily calories are total (resting
 * plus active), so the Active kcal complication uses the phone's value only.
 * Registrations do not survive a reboot, so [BootReceiver] registers again.
 */
interface PassiveControl {
    /** Registers the granted passive types while [graph]'s journal has a binding, or clears them. */
    suspend fun register(context: Context, graph: WatchGraph)

    /** Stops passive data. */
    suspend fun unregister(context: Context)
}

object PassiveRegistration : PassiveControl {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    private fun granted(context: Context, permission: String) =
        ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED

    /** The permissions the watch face values need; all granted means the Home card is not shown. */
    fun wanted(): List<String> = buildList {
        add(Manifest.permission.ACTIVITY_RECOGNITION)
        add(Manifest.permission.BODY_SENSORS)
        if (Build.VERSION.SDK_INT >= 33) add(Manifest.permission.BODY_SENSORS_BACKGROUND)
    }

    fun allGranted(context: Context): Boolean = wanted().all { granted(context, it) }

    private fun grantedTypes(context: Context): Set<DataType<*, *>> = buildSet {
        if (granted(context, Manifest.permission.ACTIVITY_RECOGNITION)) add(DataType.STEPS_DAILY)
        val background = Build.VERSION.SDK_INT < 33 || granted(context, Manifest.permission.BODY_SENSORS_BACKGROUND)
        if (granted(context, Manifest.permission.BODY_SENSORS) && background) add(DataType.HEART_RATE_BPM)
    }

    /** [register] through the process's graph (activity, boot worker, permission results). */
    suspend fun register(context: Context) {
        val graph = try {
            WatchGraph.get(context.applicationContext)
        } catch (_: Exception) {
            return // The journal did not open: the next app start or boot tries again.
        }
        register(context, graph)
    }

    // Health Services calls never run on the main thread.
    override suspend fun register(context: Context, graph: WatchGraph) {
        val app = context.applicationContext
        withContext(Dispatchers.Default) { registerOffMain(app, graph) }
    }

    private suspend fun registerOffMain(app: Context, graph: WatchGraph) {
        try {
            val bound = withContext(graph.dispatcher) { graph.journal.binding() != null }
            val types = if (bound) grantedTypes(app) else emptySet()
            val client = HealthServices.getClient(app).passiveMonitoringClient
            val supported = if (types.isEmpty()) emptySet() else client.getCapabilitiesAsync().await().supportedDataTypesPassiveMonitoring
            val wanted = types.filter { it in supported }.toSet()
            if (wanted.isEmpty()) {
                client.clearPassiveListenerServiceAsync().await()
            } else {
                val config = PassiveListenerConfig.Builder().setDataTypes(wanted).build()
                client.setPassiveListenerServiceAsync(PassiveDataService::class.java, config).await()
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // Health Services unavailable or the journal locked: the next app start or boot tries again.
        }
    }

    /** [register] on a process scope, for callers that cannot wait (permission results, lost permissions). */
    fun registerAsync(context: Context) {
        val app = context.applicationContext
        scope.launch { register(app) }
    }

    /** Stops passive data (sign-out or binding loss). */
    override suspend fun unregister(context: Context) {
        try {
            val app = context.applicationContext
            withContext(Dispatchers.Default) {
                HealthServices.getClient(app).passiveMonitoringClient.clearPassiveListenerServiceAsync().await()
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // Nothing registered or Health Services unavailable.
        }
    }
}

/** Registers passive data after a reboot (enqueued by [BootReceiver]). */
class PassiveRegistrationWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        PassiveRegistration.register(applicationContext)
        return Result.success()
    }

    companion object {
        fun enqueue(context: Context) {
            try {
                WorkManager.getInstance(context.applicationContext)
                    .enqueue(OneTimeWorkRequestBuilder<PassiveRegistrationWorker>().build())
            } catch (_: Exception) {
                // WorkManager not available: the next app start registers.
            }
        }
    }
}
