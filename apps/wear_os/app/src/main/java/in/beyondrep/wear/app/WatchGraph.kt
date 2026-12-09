package `in`.beyondrep.wear.app

import android.content.Context
import `in`.beyondrep.wear.core.link.DataLayerRouter
import `in`.beyondrep.wear.core.link.FollowerRestDeadline
import `in`.beyondrep.wear.core.link.PhoneInbox
import `in`.beyondrep.wear.core.store.WatchJournal
import `in`.beyondrep.wear.link.DataItems
import `in`.beyondrep.wear.link.DataLayerLink
import `in`.beyondrep.wear.link.OutboxFlusher
import `in`.beyondrep.wear.link.WearDataItems
import `in`.beyondrep.wear.link.WearLiveLink
import `in`.beyondrep.wear.store.AndroidSqlDatabase
import `in`.beyondrep.wear.workout.ActivityRunner
import `in`.beyondrep.wear.exercise.HealthServicesSensors
import `in`.beyondrep.wear.exercise.WorkoutServiceControl
import `in`.beyondrep.wear.workout.RestHaptics
import `in`.beyondrep.wear.workout.RunnerFactory
import `in`.beyondrep.wear.workout.RunnerState
import `in`.beyondrep.wear.workout.WorkoutRunner
import `in`.beyondrep.wear.complication.ComplicationUpdates
import `in`.beyondrep.wear.passive.PassiveControl
import `in`.beyondrep.wear.passive.PassiveRegistration
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.withContext
import java.time.Instant
import java.util.concurrent.Executors

/**
 * The process-wide objects of the watch app. The journal's SQLite connection has one serial
 * owner: everything that touches it runs on [dispatcher]. [revision] changes after every journal
 * write, so screens recompute what they show.
 */
class WatchGraph(
    private val appContext: Context,
    databaseName: String = "beyondrep_watch.db",
    items: DataItems = WearDataItems(appContext.applicationContext),
    private val passive: PassiveControl = PassiveRegistration,
) {
    private val executor = Executors.newSingleThreadExecutor { runnable -> Thread(runnable, "beyondrep-journal") }
    val dispatcher: CoroutineDispatcher = executor.asCoroutineDispatcher()

    val journal = WatchJournal(AndroidSqlDatabase(appContext, databaseName))
    val inbox = PhoneInbox(journal)
    val router = DataLayerRouter(inbox)

    private val _revision = MutableStateFlow(0L)
    val revision: StateFlow<Long> = _revision

    fun bump() {
        _revision.value += 1
        scheduleComplicationUpdate()
    }

    private val updateScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var pendingUpdate: Job? = null
    private var lastBound: Boolean? = null

    /**
     * Complications and Tiles read the journal again 2 s after the last write (writes come in
     * bursts). When a binding appears, passive data is registered; when it is gone (sign-out,
     * account cleared), passive data stops.
     */
    private fun scheduleComplicationUpdate() {
        synchronized(this) {
            pendingUpdate?.cancel()
            pendingUpdate = updateScope.launch {
                delay(2_000)
                ComplicationUpdates.requestAll(appContext)
                val bound = try {
                    withContext(dispatcher) { journal.binding() != null }
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    return@launch
                }
                val wasBound = synchronized(this@WatchGraph) { lastBound }
                // A binding that appears (sign-in, or the first one this process sees) registers
                // the granted passive types through this graph; one that goes stops them. The
                // binding is remembered only once that finished, so a cancelled run tries again.
                if (wasBound == true && !bound) passive.unregister(appContext)
                if (wasBound != true && bound) passive.register(appContext, this@WatchGraph)
                synchronized(this@WatchGraph) { lastBound = bound }
            }
        }
    }

    /** Stops the pending complication update and the journal thread (tests; the app's graph lives as long as the process). */
    fun close() {
        updateScope.cancel()
        executor.shutdown()
    }

    private val _phoneReachable = MutableStateFlow(false)

    /** Whether a phone with BeyondRep is nearby right now (the sync line says "Phone not nearby" when not). */
    val phoneReachable: StateFlow<Boolean> = _phoneReachable

    fun setPhoneReachable(reachable: Boolean) {
        _phoneReachable.value = reachable
    }

    /** Puts queued workouts and their heart rate series for the phone until its ack arrives. */
    val outbox = OutboxFlusher(items, journal, dispatcher)

    val link = DataLayerLink(items, router, Instant::now, ::bump, outbox::flush)

    /**
     * Drops what outlived its retention: a binding the phone did not refresh for 90 days and heart
     * rate series of workouts that ended more than 7 days ago. Runs at app start.
     */
    suspend fun pruneStale(now: Instant = Instant.now()) {
        try {
            if (withContext(dispatcher) { journal.pruneStale(now.toEpochMilli()) }) bump()
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // Tried again at the next start.
        }
    }

    /** The workout on the watch: journal, Health Services session, foreground service. */
    val runner: WorkoutRunner by lazy { RunnerFactory.create(this, appContext) }

    val activityRunner: ActivityRunner by lazy {
        ActivityRunner(this, HealthServicesSensors(appContext), WorkoutServiceControl(appContext))
    }

    /** The link starts feeding the phone's rest deadline to the haptic as soon as it exists. */
    val live: WearLiveLink by lazy { WearLiveLink(this, appContext).also { followPhoneRest(it) } }

    private val hapticScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    val restHaptics: RestHaptics by lazy { RunnerFactory.createHaptics(appContext, hapticScope) }

    /**
     * Feeds the phone's rest deadline to the haptic while following; clears it only when a followed
     * workout ends. Skipped while the watch has its own session, so a stale follower state can never
     * cancel or replace the watch's own rest.
     */
    private fun followPhoneRest(link: WearLiveLink) {
        hapticScope.launch {
            var following = false
            link.follower.collect { state ->
                if (runner.state.value is RunnerState.Running || activityRunner.isRecording) return@collect
                if (state != null) {
                    following = true
                    restHaptics.onDeadline(FollowerRestDeadline.of(state.message.body))
                } else if (following) {
                    following = false
                    restHaptics.onDeadline(null)
                }
            }
        }
    }

    suspend fun restoreRecording() {
        live.start()
        activityRunner.restore()
        if (!activityRunner.isRecording) runner.restore()
        else outbox.flush()
    }

    companion object {
        @Volatile
        private var instance: WatchGraph? = null

        fun get(context: Context): WatchGraph =
            instance ?: synchronized(this) {
                instance ?: WatchGraph(context.applicationContext).also { instance = it }
            }
    }
}
