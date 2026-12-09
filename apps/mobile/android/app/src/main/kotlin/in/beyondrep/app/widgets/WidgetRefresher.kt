package `in`.beyondrep.app.widgets

import android.content.Context
import android.util.Log
import androidx.glance.appwidget.updateAll
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch

/**
 * Re-renders every widget after the app publishes or clears the snapshot, then schedules the
 * expiry refresh. Fire and forget: never throws, logs only an exception's type, never a value.
 */
object WidgetRefresher {
    private const val TAG = "BeyondRepWidgets"
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    fun refresh(context: Context) {
        val app = context.applicationContext
        scope.launch {
            updateAllWidgets(app)
            guarded { ExpiryWorker.schedule(app) }
            guarded { HealthSnapshotWorker.schedule(app) }
        }
    }

    /** Bumps [SnapshotSignal] so running sessions re-read, then updates each widget kind. */
    internal suspend fun updateAllWidgets(context: Context) {
        SnapshotSignal.bump()
        for (widget in BeyondRepWidgets.all()) guarded { widget.updateAll(context) }
    }

    internal suspend fun guarded(block: suspend () -> Unit) {
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, e.javaClass.simpleName)
        }
    }
}
