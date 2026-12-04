package `in`.beyondrep.wear.link

import android.content.Context
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.Wearable
import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.core.contracts.SessionCommand
import `in`.beyondrep.wear.core.contracts.SetValues
import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.core.link.PhoneStateOrder
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.time.Instant
import java.util.UUID

data class PhoneFollowerState(val message: WatchMessage, val stale: Boolean, val pending: Boolean = false, val error: String? = null)

/** Live MessageClient only; no live state is ever placed in durable DataItems. */
class WearLiveLink(private val graph: WatchGraph, private val context: Context) {
    companion object {
        const val PATH = "/beyondrep/live/v1"
        const val MAX_BYTES = 99 * 1024
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val publishLock = Mutex()
    private var heartbeat: Job? = null
    private var observer: Job? = null
    private var lastSignature: String? = null
    private var lastSentAt = 0L
    private var lastJoin = 0L
    private val _follower = MutableStateFlow<PhoneFollowerState?>(null)
    val follower: StateFlow<PhoneFollowerState?> = _follower
    private data class Pending(val message: WatchMessage, val firstAt: Long, val lastAt: Long)
    // Pending command bookkeeping lives on the serial journal dispatcher.
    private var pending: Pending? = null

    /** True while the last publish found a live or recently ended local session. */
    @Volatile private var hadSnapshot = false

    @Synchronized
    fun start() {
        if (observer?.isActive != true) {
            // Event driven: a revision bump (start, pause, finish, phone state) restarts the heartbeat.
            observer = scope.launch {
                graph.revision.collect { refreshFollower(); publish(false); ensureHeartbeat() }
            }
        }
        ensureHeartbeat()
    }

    /** Polls only while something is live: a local session, a followed phone session or an unconfirmed command. */
    @Synchronized
    private fun ensureHeartbeat() {
        if (heartbeat?.isActive == true) return
        heartbeat = scope.launch {
            while (true) {
                refreshFollower()
                publish(false)
                retryCommand()
                if (!busy()) break
                val now = System.currentTimeMillis()
                if (now - lastJoin >= 30_000) { lastJoin = now; join() }
                delay(1000)
            }
        }
    }

    private suspend fun busy(): Boolean =
        hadSnapshot || withContext(graph.dispatcher) { pending != null || _follower.value != null }

    private suspend fun peer(): String? = try {
        Wearable.getCapabilityClient(context)
            .getCapability("beyondrep_phone_app", CapabilityClient.FILTER_REACHABLE)
            .await().nodes.filter { it.isNearby }.singleOrNull()?.id
    } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

    private suspend fun send(message: WatchMessage): Boolean {
        val bytes = message.encode().toByteArray(Charsets.UTF_8)
        if (bytes.size !in 1..MAX_BYTES) return false
        return try {
            val target = peer() ?: return false
            Wearable.getMessageClient(context).sendMessage(target, PATH, bytes).await()
            true
        } catch (e: CancellationException) { throw e } catch (_: Exception) { false }
    }

    suspend fun receive(source: String, json: String) {
        if (peer() != source) return
        val message = try { WatchMessage.decode(json) } catch (_: Exception) { return }
        val bound = withContext(graph.dispatcher) { graph.journal.binding()?.accountKey }
        if (message.accountKey != bound) return
        start()
        when (message.body) {
            is WatchMessageBody.SessionState -> {
                val stored = withContext(graph.dispatcher) {
                    val saved = graph.journal.savePhoneState(message, System.currentTimeMillis())
                    if (saved) graph.bump()
                    saved
                }
                if (stored) refreshFollower()
            }
            is WatchMessageBody.SessionCommandBody -> {
                // Restore first if a live command wakes the process.
                graph.restoreRecording()
                if (graph.activityRunner.remote(message) || graph.runner.remote(message)) publish(true)
            }
            is WatchMessageBody.Join -> publish(true)
            else -> Unit
        }
    }

    suspend fun publish(force: Boolean) = publishLock.withLock {
        val activity = graph.activityRunner.snapshot()
        val strength = graph.runner.liveSnapshot()
        fun active(m: WatchMessage?): Boolean =
            (m?.body as? WatchMessageBody.SessionState)?.let { PhoneStateOrder.value(it, "status") != "ended" } == true
        val message = when {
            active(activity) -> activity
            active(strength) -> strength
            else -> listOfNotNull(activity, strength).maxByOrNull { it.sentAtUtc }
        }
        hadSnapshot = message != null
        if (message == null) return@withLock
        val body = message.body as WatchMessageBody.SessionState
        val status = PhoneStateOrder.value(body, "status")
        val isActivity = body.raw.containsKey("activity")
        // GPS checkpoints need not trigger an immediate transmission. Lifecycle and command changes do.
        val signature = "${body.sessionId}:$status:" +
            (if (isActivity) "" else PhoneStateOrder.value(body, "last_sequence")) +
            ":${body.raw["applied_command_ids"]}:${body.raw["rejected_commands"]}"
        val now = System.currentTimeMillis()
        val period = if (isActivity && status == "active") 15_000L else 30_000L
        if (!force && signature == lastSignature && now - lastSentAt < period) return@withLock
        if (send(message)) { lastSignature = signature; lastSentAt = now }
        else { lastSignature = signature; lastSentAt = now }
    }

    suspend fun join() {
        val message = withContext(graph.dispatcher) {
            val key = graph.journal.binding()?.accountKey ?: return@withContext null
            if (graph.journal.activeActivity(key) != null || graph.journal.activeSession(key) != null) return@withContext null
            WatchMessage(UUID.randomUUID().toString(), Instant.now().toString(), key,
                WatchMessageBody.Join(graph.journal.follower()?.sessionId))
        } ?: return
        send(message)
    }

    private suspend fun refreshFollower() = withContext(graph.dispatcher) {
        val key = graph.journal.binding()?.accountKey
        val message = key?.let(graph.journal::phoneState)
        val body = message?.body as? WatchMessageBody.SessionState
        if (key == null || message == null || body == null || PhoneStateOrder.value(body, "status") == "ended") {
            pending = null
            _follower.value = null
            return@withContext
        }
        val received = graph.journal.phoneStateReceivedAt(key) ?: 0
        val stale = System.currentTimeMillis() - received >= 90_000
        if (System.currentTimeMillis() - received >= 6 * 60 * 60 * 1000L) {
            graph.journal.clearFollower()
            pending = null
            _follower.value = null
            return@withContext
        }
        var error = _follower.value?.takeIf { (it.message.body as? WatchMessageBody.SessionState)?.sessionId == body.sessionId }?.error
        pending?.let { p ->
            val c = (p.message.body as WatchMessageBody.SessionCommandBody).command
            if (c.sessionId != body.sessionId || p.message.accountKey != key) pending = null
            else {
                val applied = (body.raw["applied_command_ids"] as? JsonArray).orEmpty()
                val rejected = (body.raw["rejected_commands"] as? JsonArray).orEmpty()
                if (applied.any { (it as? JsonPrimitive)?.content == c.commandId }) {
                    pending = null; error = null
                } else if (rejected.any { ((it as? JsonObject)?.get("command_id") as? JsonPrimitive)?.content == c.commandId }) {
                    pending = null; error = "Phone refused the change."
                }
            }
        }
        _follower.value = PhoneFollowerState(message, stale, pending != null, error)
    }

    suspend fun command(name: String, set: SetValues? = null, exerciseId: String? = null, restSeconds: Int? = null) {
        val message = withContext(graph.dispatcher) {
            val state = _follower.value ?: return@withContext null
            if (state.stale || pending != null || graph.journal.binding()?.accountKey != state.message.accountKey) return@withContext null
            val body = state.message.body as WatchMessageBody.SessionState
            if (body.raw.containsKey("activity") && name !in setOf("pause", "resume", "finish", "discard")) return@withContext null
            val id = UUID.randomUUID().toString()
            val made = WatchMessage(id, Instant.now().toString(), state.message.accountKey,
                WatchMessageBody.SessionCommandBody(SessionCommand(body.sessionId, id, name, set, restSeconds, exerciseId)))
            val now = System.currentTimeMillis()
            pending = Pending(made, now, now)
            _follower.value = state.copy(pending = true, error = null)
            made
        } ?: return
        send(message)
    }

    private suspend fun retryCommand() {
        val message = withContext(graph.dispatcher) {
            val p = pending ?: return@withContext null
            val now = System.currentTimeMillis()
            if (now - p.firstAt >= 30_000) {
                pending = null
                _follower.value = _follower.value?.copy(pending = false, error = "Not confirmed by phone. Check the phone before trying again.")
                return@withContext null
            }
            if (now - p.lastAt < 5_000 || _follower.value?.stale != false) return@withContext null
            pending = p.copy(lastAt = now)
            p.message
        } ?: return
        send(message)
    }
}
