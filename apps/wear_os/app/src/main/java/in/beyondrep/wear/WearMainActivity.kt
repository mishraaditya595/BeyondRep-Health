package `in`.beyondrep.wear

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.wear.ambient.AmbientLifecycleObserver
import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.complication.ComplicationUpdates
import `in`.beyondrep.wear.core.complication.ROUTE_EXTRA
import `in`.beyondrep.wear.core.complication.WatchLink
import `in`.beyondrep.wear.passive.PassiveRegistration
import `in`.beyondrep.wear.link.PhoneReachability
import `in`.beyondrep.wear.ui.RootScreen
import `in`.beyondrep.wear.ui.WatchViewModel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId

/**
 * Home and Train over what the phone sent, and the workout screens. Starting a workout asks for
 * the sensor permissions once; a denial still records.
 */
class WearMainActivity : ComponentActivity() {
    private val graph by lazy { WatchGraph.get(this) }
    private val reachability by lazy { PhoneReachability(this) { graph.setPhoneReachable(it) } }

    private val viewModel: WatchViewModel by viewModels {
        object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T =
                WatchViewModel(graph, Instant::now, ZoneId::systemDefault) as T
        }
    }

    private val ambientObserver by lazy {
        AmbientLifecycleObserver(
            this,
            object : AmbientLifecycleObserver.AmbientLifecycleCallback {
                override fun onEnterAmbient(ambientDetails: AmbientLifecycleObserver.AmbientDetails) =
                    viewModel.setAmbient(true)

                override fun onExitAmbient() = viewModel.setAmbient(false)

                override fun onUpdateAmbient() = viewModel.onAmbientUpdate()
            },
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        lifecycle.addObserver(ambientObserver)
        // A complication or Tile tap names the screen; a recreated activity already showed it.
        if (savedInstanceState == null) openRoute(intent)
        setContent { RootScreen(viewModel) }
        // Health values expire at local midnight. Boot and zone or clock changes reschedule through
        // BootReceiver and TimeChangeReceiver; this covers a fresh install and a cleared schedule.
        ComplicationUpdates.scheduleMidnight(this)
        // Idempotent: the runner follows account changes once per process, not once per activity.
        graph.runner.observe()
        graph.activityRunner.observe()
        lifecycleScope.launch {
            // The phone coming within reach: put what is waiting for it.
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                graph.phoneReachable.collect { if (it) { graph.outbox.flush(); graph.live.join(); graph.live.publish(true) } }
            }
        }
        lifecycleScope.launch {
            // Old heart rate series and a silent binding go before anything else is read.
            graph.pruneStale()
            // Passive steps and heart rate for the watch face, with the permissions granted now.
            PassiveRegistration.register(this@WearMainActivity)
            // A workout the system interrupted comes back from the journal.
            try {
                graph.restoreRecording()
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Exception) {
                // Not user actionable; the next launch tries again.
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        openRoute(intent)
    }

    private fun openRoute(intent: Intent?) {
        WatchLink.fromRoute(intent?.getStringExtra(ROUTE_EXTRA))?.let(viewModel::open)
    }

    override fun onResume() {
        super.onResume()
        reachability.start()
        lifecycleScope.launch {
            // Items the phone left while the app was not running.
            try {
                withContext(graph.dispatcher) { graph.link.catchUp() }
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (_: Exception) {
                // Not user actionable; the next resume reads again.
            }
            reachability.refresh()
            graph.outbox.flush()
            graph.live.join()
        }
    }

    override fun onPause() {
        reachability.stop()
        super.onPause()
    }
}
