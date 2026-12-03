package `in`.beyondrep.wear.workout

import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.core.activity.ActivityMessages
import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.core.activity.ActivityKind
import `in`.beyondrep.wear.core.activity.RoutePoint
import `in`.beyondrep.wear.core.activity.ActivityRoutePacket
import `in`.beyondrep.wear.core.activity.ActivityPhase
import `in`.beyondrep.wear.core.store.ActivityRow
import `in`.beyondrep.wear.exercise.ExerciseOwner
import `in`.beyondrep.wear.exercise.HealthServicesSensors
import `in`.beyondrep.wear.exercise.ServiceControl
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlin.math.roundToInt

/** One activity owner; all durable mutations use the graph's serial journal dispatcher. */
class ActivityRunner(
    private val graph: WatchGraph,
    private val sensors: HealthServicesSensors,
    private val service: ServiceControl,
    private val clock: () -> Instant = Instant::now,
) {
    private val scope = CoroutineScope(SupervisorJob() + graph.dispatcher)
    private val lock = Mutex()
    private val current = MutableStateFlow<ActivityRow?>(null)
    val state: StateFlow<ActivityRow?> = current
    private val problem = MutableStateFlow<String?>(null)
    val error: StateFlow<String?> = problem
    val isRecording: Boolean get() = current.value?.session?.heartbeatMillis != null
    private var readings: Job? = null
    private var routeReadings: Job? = null
    private val routeProblem = MutableStateFlow(false)
    val routeIncomplete: StateFlow<Boolean> = routeProblem
    private var observer: Job? = null
    private var nativeOwned = false
    private var terminal: ActivityRow? = null
    private var confirmedCommand: String? = null

    private suspend fun <T> platform(default: T, block: suspend () -> T): T = try {
        withTimeoutOrNull(10_000) { block() } ?: default
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) { default }

    fun observe() {
        if (observer?.isActive == true) return
        observer = scope.launch {
            graph.revision.collect {
                lock.withLock {
                    val row = current.value ?: return@withLock
                    if (graph.journal.binding()?.accountKey != row.accountKey) {
                        stopNative()
                        current.value = null
                        terminal = null
                        confirmedCommand = null
                    }
                }
            }
        }
    }

    suspend fun start(kind: ActivityKind, indoor: Boolean) = withContext(graph.dispatcher) {
        lock.withLock {
            if (isRecording) return@withLock
            if (graph.runner.state.value is RunnerState.Running) return@withLock
            if (platform(ExerciseOwner.OTHER_APP) { sensors.owner() } == ExerciseOwner.OTHER_APP) {
                problem.value = "Another workout app is recording. End it there first."
                return@withLock
            }
            val now = clock()
            val row = try {
                graph.journal.startActivity(UUID.randomUUID().toString(), kind, indoor, now.toEpochMilli(),
                    ZoneId.systemDefault().rules.getOffset(now).totalSeconds / 60)
            } catch (_: Exception) {
                problem.value = "Activity could not start."
                return@withLock
            }
            current.value = row
            terminal = null
            confirmedCommand = null
            routeProblem.value = false
            graph.bump()
            platform(Unit) { service.startForeground() }
            nativeOwned = platform(false) { sensors.startActivity(kind, indoor) }
            if (nativeOwned) listen()
        }
    }

    private fun listen() {
        readings?.cancel()
        routeReadings?.cancel()
        routeReadings = scope.launch {
            sensors.location.collect { sample ->
                lock.withLock {
                    val row = current.value ?: return@withLock
                    val elapsed = (sample.atMillis - row.session.startedAtMillis) / 100
                    if (!sample.lat.isFinite() || sample.lat !in -90.0..90.0 || !sample.lon.isFinite() || sample.lon !in -180.0..180.0 || !sample.accuracy.isFinite() || sample.accuracy !in 0.0..25.0 || elapsed !in 0..ActivityRoutePacket.MAX_ELAPSED.toLong()) return@withLock
                    try {
                        graph.journal.appendActivityRoutePoint(row.id, row.accountKey, RoutePoint((sample.lat * 1e7).roundToInt(), (sample.lon * 1e7).roundToInt(), elapsed.toInt(), (sample.accuracy * 10).roundToInt()), sample.atMillis, clock().toEpochMilli())
                    } catch (_: Exception) { routeProblem.value = true }
                }
            }
        }
        readings = scope.launch {
            sensors.distance.collect { value ->
                if (!value.isFinite() || value < 0 || value > 1_000_000) return@collect
                lock.withLock {
                    val row = current.value ?: return@withLock
                    val next = row.session.measure(value.roundToInt(), null, clock().toEpochMilli())
                    if (next != row.session) {
                        try {
                            current.value = graph.journal.updateActivity(row, next)
                            graph.bump()
                        } catch (_: Exception) {
                            // The previous durable checkpoint is still authoritative.
                        }
                    }
                }
            }
        }
    }

    suspend fun restore() = withContext(graph.dispatcher) {
        lock.withLock {
            if (isRecording) return@withLock
            val key = graph.journal.binding()?.accountKey ?: return@withLock
            val row = graph.journal.activeActivity(key) ?: return@withLock
            current.value = row
            routeProblem.value = false
            graph.journal.breakActivityRoute(row.id, key, clock().toEpochMilli())
            graph.bump()
            platform(Unit) { service.startForeground() }
            // Do not replace a lost native session with a new cumulative distance stream.
            if (platform(ExerciseOwner.NONE) { sensors.owner() } == ExerciseOwner.OURS) {
                nativeOwned = true
                platform(Unit) { sensors.attachActivity() }
                if (row.session.phase == ActivityPhase.PAUSED) platform(Unit) { sensors.pause() }
                listen()
            }
        }
    }

    suspend fun command(command: String) = withContext(graph.dispatcher) {
        lock.withLock {
            val row = current.value ?: return@withLock
            val now = maxOf(clock().toEpochMilli(), row.session.lastUpdatedAtMillis)
            val next = try {
                when (command) {
                    "pause" -> row.session.pause(now)
                    "resume" -> row.session.resume(now)
                    "finish" -> row.session.finish(now)
                    "discard" -> row.session.discard(now)
                    else -> return@withLock
                }
            } catch (_: IllegalArgumentException) { return@withLock }
            try {
                current.value = graph.journal.updateActivity(row, next)
            } catch (_: Exception) {
                problem.value = "Could not save the change. Try again."
                return@withLock
            }
            graph.bump()
            when (command) {
                "pause" -> if (nativeOwned) platform(Unit) { sensors.pause() }
                "resume" -> if (nativeOwned) platform(Unit) { sensors.resume() }
                "finish", "discard" -> {
                    terminal = current.value
                    stopNative()
                    if (command == "discard") current.value = null
                }
            }
        }
        graph.outbox.flush()
    }

    suspend fun snapshot(): WatchMessage? = withContext(graph.dispatcher) {
        lock.withLock {
            val row = current.value ?: terminal ?: return@withLock null
            if (graph.journal.binding()?.accountKey != row.accountKey) return@withLock null
            val now = maxOf(clock().toEpochMilli(), row.session.lastUpdatedAtMillis)
            if (row.session.heartbeatMillis == null && now - row.session.lastUpdatedAtMillis > 120_000) return@withLock null
            val log = graph.journal.commandLog(row.id)
            val confirmed = confirmedCommand?.let { id -> log.firstOrNull { it.commandId == id } }
            val ordered = log.filter { it.commandId != confirmed?.commandId } + listOfNotNull(confirmed)
            ActivityMessages.live(row.session, row.id, row.name, row.accountKey, UUID.randomUUID().toString(),
                now, row.sequence, ordered.filter { it.result == "applied" }.map { it.commandId },
                ordered.filter { it.result == "rejected" }.associate { it.commandId to (it.reason ?: "not_allowed") })
        }
    }

    suspend fun remote(message: WatchMessage): Boolean = withContext(graph.dispatcher) {
        lock.withLock {
            val command = (message.body as? WatchMessageBody.SessionCommandBody)?.command ?: return@withLock false
            val row = current.value ?: terminal ?: return@withLock false
            if (message.accountKey != row.accountKey || command.sessionId != row.id) return@withLock false
            val saved = graph.journal.applyActivityCommand(message, clock().toEpochMilli()) ?: return@withLock false
            confirmedCommand = command.commandId.lowercase()
            if (saved.session.phase != row.session.phase) {
                current.value = saved
                when (saved.session.phase) {
                    ActivityPhase.PAUSED -> if (nativeOwned) platform(Unit) { sensors.pause() }
                    ActivityPhase.ACTIVE -> if (nativeOwned) platform(Unit) { sensors.resume() }
                    ActivityPhase.COMPLETED, ActivityPhase.DISCARDED -> {
                        terminal = saved
                        stopNative()
                        if (saved.session.phase == ActivityPhase.DISCARDED) current.value = null
                    }
                }
            }
            graph.bump()
            true
        }
    }.also { if (it) graph.outbox.flush() }

    private suspend fun stopNative() {
        readings?.cancel()
        readings = null
        routeReadings?.cancel()
        routeReadings = null
        if (nativeOwned) platform(Unit) { sensors.end() }
        nativeOwned = false
        platform(Unit) { service.stop() }
    }

    fun dismiss() {
        scope.launch {
            lock.withLock {
                problem.value = null
                if (!isRecording) current.value = null
            }
        }
    }
}
