package `in`.beyondrep.wear.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.height
import androidx.compose.ui.geometry.Offset
import `in`.beyondrep.wear.core.activity.RoutePoint
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import `in`.beyondrep.wear.core.activity.ActivityKind
import `in`.beyondrep.wear.core.activity.ActivityPhase
import `in`.beyondrep.wear.core.look.MetricColor
import `in`.beyondrep.wear.core.store.ActivityRow
import java.util.Locale

@Composable
fun ActivityPicker(start: (ActivityKind, Boolean) -> Unit, back: () -> Unit) {
    ScalingLazyColumn(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item { BrTitle("Start activity") }
        for (kind in ActivityKind.entries) {
            for (indoor in listOf(true, false)) {
                if (kind == ActivityKind.HIKE && indoor) continue
                val label = (if (indoor) "Indoor " else "Outdoor ") + kind.wireValue
                item { BrButton(label, { start(kind, indoor) }, Modifier.fillMaxWidth(0.88f)) }
            }
        }
        item { BrButton("Back", back, Modifier.fillMaxWidth(0.88f)) }
    }
}

@Composable
fun ActivityRecordingScreen(row: ActivityRow, nowMillis: Long, command: (String) -> Unit, dismiss: () -> Unit, route: List<List<RoutePoint>> = emptyList(), routeIncomplete: Boolean = false) {
    val session = row.session
    val ended = session.phase == ActivityPhase.COMPLETED
    val paused = session.phase == ActivityPhase.PAUSED
    var confirm by remember(row.id) { mutableStateOf<String?>(null) }
    val seconds = session.unpausedMillis(nowMillis) / 1000
    ScalingLazyColumn(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item { BrTitle(if (ended) "Saved on watch" else row.name) }
        // Each metric is read with its name; paused is a word, not only a button that says Resume.
        if (paused) item { BrText("Paused", color = Palette.caution, align = TextAlign.Center) }
        item {
            LabelledMetric(
                "Moving time", clockText(seconds), null, MetricColor.TIME,
                "Moving time ${clockSpoken(seconds)}",
            )
        }
        item {
            val km = session.distanceMeters
                ?.let { String.format(Locale.getDefault(), "%.2f", it / 1000.0) }
            LabelledMetric(
                "Distance", km, "km", MetricColor.DISTANCE,
                if (km == null) "Distance unavailable" else "Distance $km kilometres",
                size = MetricSize.MEDIUM,
            )
        }
        if (routeIncomplete) item { BrText("Route capture incomplete", align = TextAlign.Center) }
        if (ended) {
            if (!session.indoor) item { if (route.isNotEmpty()) ActivityRouteOutline(route) else BrText("Route unavailable", align = TextAlign.Center) }
            item { BrButton("Done", dismiss, Modifier.fillMaxWidth(0.88f), prominent = true) }
        } else if (confirm != null) {
            item { BrText(if (confirm == "finish") "Save this activity?" else "Discard this activity?", align = TextAlign.Center) }
            item { BrButton("Confirm", { val action = confirm; confirm = null; action?.let(command) }, Modifier.fillMaxWidth(0.88f)) }
            item { BrButton("Cancel", { confirm = null }, Modifier.fillMaxWidth(0.88f)) }
        } else {
            item { BrButton(if (paused) "Resume" else "Pause", { command(if (paused) "resume" else "pause") }, Modifier.fillMaxWidth(0.88f), prominent = true) }
            item { BrButton("Finish", { confirm = "finish" }, Modifier.fillMaxWidth(0.88f)) }
            item { BrButton("Discard", { confirm = "discard" }, Modifier.fillMaxWidth(0.88f), destructive = true) }
        }
    }
}

/** Segment breaks stay visible; no map requests, location logging or straight-line gap joins. */
@Composable
fun ActivityRouteOutline(route: List<List<RoutePoint>>) {
    val points = route.flatten()
    if (points.isEmpty()) return
    val spoken = "Route outline, ${points.size} points"
    val minX = points.minOf { it.longitudeE7 }.toDouble()
    val minY = points.minOf { it.latitudeE7 }.toDouble()
    val spanX = (points.maxOf { it.longitudeE7 } - minX).coerceAtLeast(1.0)
    val maxY = points.maxOf { it.latitudeE7 }.toDouble()
    val spanY = (maxY - minY).coerceAtLeast(1.0)
    Canvas(
        Modifier.fillMaxWidth(0.8f).height(94.dp)
            .semantics(mergeDescendants = true) { contentDescription = spoken },
    ) {
        val scale = minOf(size.width / spanX, size.height / spanY)
        fun at(p: RoutePoint) = Offset(((p.longitudeE7 - minX) * scale + (size.width - spanX * scale) / 2).toFloat(),
            ((maxY - p.latitudeE7.toDouble()) * scale + (size.height - spanY * scale) / 2).toFloat())
        for (segment in route) {
            if (segment.size == 1) drawCircle(Palette.ink, radius = 2.dp.toPx(), center = at(segment.first()))
            else for (i in 1 until segment.size) drawLine(Palette.ink, at(segment[i - 1]), at(segment[i]), 2.dp.toPx())
        }
    }
}

@Composable
fun ActivityHistoryScreen(rows: List<ActivityRow>, selected: ActivityRow?, route: List<List<RoutePoint>>,
                          select: (ActivityRow) -> Unit, delete: () -> Unit, back: () -> Unit) {
    var confirm by remember(selected?.id) { mutableStateOf(false) }
    ScalingLazyColumn(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item { BrTitle(selected?.name ?: "Activity history") }
        if (selected == null) {
            if (rows.isEmpty()) item { BrText("No saved activities") }
            for (row in rows) {
                val date = java.time.Instant.ofEpochMilli(row.session.startedAtMillis).atZone(java.time.ZoneId.systemDefault()).toLocalDate()
                item { BrButton("${row.name} · $date", { select(row) }, Modifier.fillMaxWidth(0.88f)) }
            }
        } else {
            if (route.isEmpty()) item { BrText("Route unavailable") }
            else {
                item { ActivityRouteOutline(route) }
                if (confirm) {
                    item { BrText("Delete this local route? It may be the only copy.", align = TextAlign.Center) }
                    item { BrButton("Delete route", delete, Modifier.fillMaxWidth(0.88f), destructive = true) }
                    item { BrButton("Cancel", { confirm = false }, Modifier.fillMaxWidth(0.88f)) }
                } else item { BrButton("Delete local route", { confirm = true }, Modifier.fillMaxWidth(0.88f)) }
            }
        }
        item { BrButton("Back", back, Modifier.fillMaxWidth(0.88f)) }
    }
}
