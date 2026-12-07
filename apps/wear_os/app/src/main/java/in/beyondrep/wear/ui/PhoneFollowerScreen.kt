package `in`.beyondrep.wear.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import `in`.beyondrep.wear.core.look.MetricColor
import `in`.beyondrep.wear.core.contracts.SetValues
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import `in`.beyondrep.wear.link.PhoneFollowerState
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.util.Locale

private fun JsonObject.string(key: String): String? = (get(key) as? JsonPrimitive)?.content

/** The phone owns this workout: controls send commands, never mutate the displayed snapshot. */
@Composable
fun PhoneFollowerScreen(
    state: PhoneFollowerState,
    nowMillis: Long,
    command: (String, SetValues?, String?, Int?) -> Unit,
) {
    val body = state.message.body as WatchMessageBody.SessionState
    val raw = body.raw
    val paused = raw.string("status") == "paused"
    val activity = raw["activity"] as? JsonObject
    val enabled = !state.stale && !state.pending
    val start = WatchTimestamp.milliseconds(raw.string("started_at_utc") ?: "") ?: nowMillis
    val end = if (paused) WatchTimestamp.milliseconds(raw.string("paused_at_utc") ?: "") ?: nowMillis else nowMillis
    val seconds = ((end - start) / 1000 - (raw.string("paused_seconds")?.toLongOrNull() ?: 0)).coerceAtLeast(0)
    val exercises = (raw["exercises"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
    val selected = raw.string("current_set_id")
    val current = exercises.firstNotNullOfOrNull { e ->
        (e["sets"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
            .firstOrNull { it.string("set_id") == selected }?.let { e to it }
    }
    val exercise = current?.first
    val set = current?.second
    val setId = set?.string("set_id")
    val timed = exercise?.string("kind") == "duration"
    val unit = set?.string("input_unit") ?: "kg"
    var reps by remember(setId) { mutableStateOf(set?.string("reps")?.toIntOrNull() ?: 1) }
    var duration by remember(setId) { mutableStateOf(set?.string("duration_seconds")?.toIntOrNull() ?: 30) }
    var grams by remember(setId) { mutableStateOf(set?.string("load_grams")?.toIntOrNull() ?: 0) }
    var confirm by remember(body.sessionId) { mutableStateOf<String?>(null) }
    fun send(name: String) = command(name, null, null, null)
    fun values(): SetValues? {
        val e = exercise ?: return null
        val s = set ?: return null
        return SetValues(s.string("set_id") ?: return null, e.string("exercise_id") ?: return null,
            s.string("position")?.toIntOrNull() ?: return null, s.string("kind") ?: "working", unit,
            reps = if (timed) null else reps, durationSeconds = if (timed) duration else null,
            loadGrams = if (timed) null else grams.takeIf { it > 0 })
    }
    ScalingLazyColumn(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item { BrTitle(raw.string("name") ?: "Workout") }
        // Spoken, not a tag: it is the only sign that the controls below do nothing.
        item {
            if (state.stale) {
                BrText("Phone out of reach", color = Palette.caution, align = TextAlign.Center)
            } else {
                BrTag("On your phone")
            }
        }
        item {
            LabelledMetric(
                "Elapsed", clockText(seconds), null, MetricColor.TIME,
                "Elapsed ${clockSpoken(seconds)}",
            )
        }
        if (state.pending) item { BrText("Waiting for phone", color = Palette.secondary) }
        state.error?.let { error -> item { BrText(error, align = TextAlign.Center, color = Palette.secondary) } }
        if (activity != null) {
            val km = activity.string("distance_meters")?.toIntOrNull()
                ?.let { String.format(Locale.getDefault(), "%.2f", it / 1000.0) }
            item {
                LabelledMetric(
                    "Distance", km, "km", MetricColor.DISTANCE,
                    if (km == null) "Distance unavailable" else "Distance $km kilometres",
                    size = MetricSize.MEDIUM,
                )
            }
            activity.string("moving_seconds")?.toLongOrNull()?.let { moving ->
                item {
                    LabelledMetric(
                        "Moving time", clockText(moving), null, MetricColor.TIME,
                        "Moving time ${clockSpoken(moving)}",
                        size = MetricSize.MEDIUM,
                    )
                }
            }
        } else if (exercise != null && set != null) {
            item { BrText(exercise.string("name") ?: "Exercise", align = TextAlign.Center) }
            if (timed) item {
                FollowerStepper("$duration s", enabled && !paused, { duration = (duration - 5).coerceAtLeast(1) },
                    { duration = (duration + 5).coerceAtMost(999999) })
            } else {
                item { FollowerStepper("$reps reps", enabled && !paused, { reps = (reps - 1).coerceAtLeast(0) },
                    { reps = (reps + 1).coerceAtMost(9999) }) }
                item {
                    val weight = if (unit == "lb") grams / 453.59237 else grams / 1000.0
                    val step = if (unit == "lb") 1134 else 2500
                    FollowerStepper(String.format(Locale.getDefault(), "%.1f %s", weight, unit), enabled && !paused,
                        { grams = (grams - step).coerceAtLeast(0) }, { grams = (grams + step).coerceAtMost(1000000) })
                }
            }
            item { BrButton("Log set", { values()?.let { command("log_set", it, null, null) } },
                Modifier.fillMaxWidth(0.86f), enabled && !paused, prominent = true) }
            item { BrButton("Skip set", { values()?.let { command("skip_set", it, null, null) } },
                Modifier.fillMaxWidth(0.86f), enabled && !paused) }
        } else {
            item { BrText("No planned set selected", align = TextAlign.Center) }
        }
        if (activity == null) {
            raw.string("rest_deadline_utc")?.let { deadline ->
                val remaining = ((WatchTimestamp.milliseconds(deadline) ?: nowMillis) - nowMillis).coerceAtLeast(0) / 1000
                item { BrText("Rest: $remaining s", color = Palette.time) }
                item { BrButton("Skip rest", { send("clear_rest") }, Modifier.fillMaxWidth(0.86f), enabled) }
            }
            val id = exercise?.string("exercise_id") ?: exercises.lastOrNull()?.string("exercise_id")
            if (id != null) item { BrButton("Add set", { command("add_set", null, id, null) }, Modifier.fillMaxWidth(0.86f), enabled && !paused) }
        }
        if (confirm != null) {
            item { BrText(if (confirm == "finish") "Finish on phone?" else "Request discard on phone?", align = TextAlign.Center) }
            item { BrButton("Confirm", { val action = confirm; confirm = null; action?.let(::send) }, Modifier.fillMaxWidth(0.86f), enabled) }
            item { BrButton("Cancel", { confirm = null }, Modifier.fillMaxWidth(0.86f)) }
        } else {
            item { BrButton(if (paused) "Resume" else "Pause", { send(if (paused) "resume" else "pause") }, Modifier.fillMaxWidth(0.86f), enabled) }
            item { BrButton("Finish", { confirm = "finish" }, Modifier.fillMaxWidth(0.86f), enabled) }
            item { BrButton("Discard", { confirm = "discard" }, Modifier.fillMaxWidth(0.86f), enabled, destructive = true) }
        }
    }
}

@Composable
private fun FollowerStepper(value: String, enabled: Boolean, minus: () -> Unit, plus: () -> Unit) {
    Row(Modifier.fillMaxWidth(0.88f), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
        BrButton("−", minus, Modifier.weight(1f), enabled, description = "Decrease $value")
        BrText(value, modifier = Modifier.weight(2f), align = TextAlign.Center)
        BrButton("+", plus, Modifier.weight(1f), enabled, description = "Increase $value")
    }
}
