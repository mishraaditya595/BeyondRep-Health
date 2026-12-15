package `in`.beyondrep.app.watch

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** The sleep stages of `health_types.dart` that the phone's night rules use. */
enum class SleepStage { ASLEEP_UNSPECIFIED, LIGHT, DEEP, REM, AWAKE, IN_BED }

data class SleepSegment(val from: Instant, val to: Instant, val stage: SleepStage, val sourceKey: String)

/** One Health Connect stage: its span and `SleepSessionRecord` stage type. */
data class SleepStageInput(val from: Instant, val to: Instant, val type: Int)

/** One Health Connect `SleepSessionRecord`, with the package that wrote it. */
data class SleepSessionInput(val start: Instant, val end: Instant, val sourceKey: String, val stages: List<SleepStageInput>)

/** One source's main sleep for the local date it ended on. Minutes are whole, rounded down. */
data class SleepNight(
    val date: LocalDate,
    val start: Instant,
    val end: Instant,
    val sourceKey: String,
    val asleepMinutes: Int,
    val deepMinutes: Int,
    val lightMinutes: Int,
    val remMinutes: Int,
    val awakeMinutes: Int,
) {
    val hasStages: Boolean get() = deepMinutes + remMinutes > 0
}

/**
 * A port of the phone's `sleep_nights.dart` (`buildNights`, `sessionsWithoutStagesAsSleep`) and of
 * how `platform_health_reader.dart` reads Health Connect sleep through the `health` plugin, so the
 * watch gets the nights the phone app would send. The golden cases in
 * `contracts/watch_link/v1/cases/health` and `health_week` keep the three ports (Dart, Swift,
 * Kotlin) in step. Pure: no Android import.
 */
object WatchSleepNights {
    private val sessionGap: Duration = Duration.ofMinutes(60)
    private val asleepStages = setOf(SleepStage.LIGHT, SleepStage.DEEP, SleepStage.REM, SleepStage.ASLEEP_UNSPECIFIED)

    /**
     * Health Connect stage types as the `health` plugin maps them, keeping only the types the phone
     * reads: awake (1), sleeping (2), light (4), deep (5) and REM (6). Unknown (0), out of bed (3)
     * and awake in bed (7) are not read.
     */
    fun stageOf(type: Int): SleepStage? = when (type) {
        1 -> SleepStage.AWAKE
        2 -> SleepStage.ASLEEP_UNSPECIFIED
        4 -> SleepStage.LIGHT
        5 -> SleepStage.DEEP
        6 -> SleepStage.REM
        else -> null
    }

    /**
     * Each session as one in-bed segment (the plugin's SLEEP_SESSION) plus its read stages, then
     * [sessionsWithoutStagesAsSleep], as the phone app's Android sleep read does.
     */
    fun segmentsOf(sessions: List<SleepSessionInput>): List<SleepSegment> {
        val segments = mutableListOf<SleepSegment>()
        for (session in sessions) {
            segments += SleepSegment(session.start, session.end, SleepStage.IN_BED, session.sourceKey)
            for (stage in session.stages) {
                val mapped = stageOf(stage.type) ?: continue
                segments += SleepSegment(stage.from, stage.to, mapped, session.sourceKey)
            }
        }
        return sessionsWithoutStagesAsSleep(segments)
    }

    /**
     * Each in-bed segment that overlaps no other stage (asleep or awake) of the same source becomes
     * unspecified sleep over its span (no stages, so no score). Other segments pass through.
     */
    fun sessionsWithoutStagesAsSleep(segments: List<SleepSegment>): List<SleepSegment> {
        fun hasStages(session: SleepSegment) = segments.any {
            it.sourceKey == session.sourceKey && it.stage != SleepStage.IN_BED &&
                it.from.isBefore(session.to) && it.to.isAfter(session.from)
        }
        return segments.map {
            if (it.stage == SleepStage.IN_BED && !hasStages(it)) it.copy(stage = SleepStage.ASLEEP_UNSPECIFIED) else it
        }
    }

    /**
     * At most one night per local date, ascending. Per source and date the longest main-sleep
     * candidate wins; per date the source with most deep + REM + light, then most asleep, then the
     * smaller source key.
     */
    fun build(segments: List<SleepSegment>, zone: ZoneId): List<SleepNight> {
        val bySource = LinkedHashMap<String, MutableList<SleepSegment>>()
        for (s in segments) bySource.getOrPut(s.sourceKey) { mutableListOf() }.add(s)
        val byDate = HashMap<LocalDate, SleepNight>()
        for ((_, list) in bySource) {
            val perDate = HashMap<LocalDate, SleepNight>()
            for (session in sessions(list).filter { isMainSleepCandidate(it, zone) }) {
                val night = night(session, zone)
                val kept = perDate[night.date]
                if (kept == null || night.asleepMinutes > kept.asleepMinutes) perDate[night.date] = night
            }
            for (night in perDate.values) {
                val kept = byDate[night.date]
                if (kept == null || beats(night, kept)) byDate[night.date] = night
            }
        }
        return byDate.keys.sorted().map { byDate.getValue(it) }
    }

    private class Session(first: SleepSegment) {
        val start: Instant = first.from
        var end: Instant = first.to
        val asleep = mutableListOf(first)
        val other = mutableListOf<SleepSegment>()
    }

    private fun sessions(source: List<SleepSegment>): List<Session> {
        val sorted = source.sortedBy { it.from }
        val sessions = mutableListOf<Session>()
        for (s in sorted.filter { it.stage in asleepStages }) {
            val current = sessions.lastOrNull()
            if (current == null || Duration.between(current.end, s.from) > sessionGap) {
                sessions += Session(s)
            } else {
                current.asleep += s
                if (s.to.isAfter(current.end)) current.end = s.to
            }
        }
        // Awake and in bed attach to the first session whose padded window they overlap.
        for (s in sorted.filter { it.stage !in asleepStages }) {
            for (session in sessions) {
                if (s.from.isBefore(session.end.plus(sessionGap)) && s.to.isAfter(session.start.minus(sessionGap))) {
                    session.other += s
                    break
                }
            }
        }
        return sessions
    }

    private fun isMainSleepCandidate(s: Session, zone: ZoneId): Boolean {
        val end = s.end.atZone(zone)
        return end.hour >= 3 || end.toLocalDate().isAfter(s.start.atZone(zone).toLocalDate())
    }

    private fun night(s: Session, zone: ZoneId): SleepNight {
        val all = (s.asleep + s.other).sortedBy { it.from }
        fun stage(st: SleepStage) = mergedMinutes(all.filter { it.stage == st })
        return SleepNight(
            date = s.end.atZone(zone).toLocalDate(),
            start = s.start,
            end = s.end,
            sourceKey = s.asleep.first().sourceKey,
            asleepMinutes = mergedMinutes(s.asleep),
            deepMinutes = stage(SleepStage.DEEP),
            lightMinutes = stage(SleepStage.LIGHT),
            remMinutes = stage(SleepStage.REM),
            awakeMinutes = stage(SleepStage.AWAKE),
        )
    }

    /** Whole minutes covered, rounded down, counting overlapping or duplicate segments once. */
    internal fun mergedMinutes(segments: List<SleepSegment>): Int {
        var total = Duration.ZERO
        var start: Instant? = null
        var end: Instant? = null
        for (s in segments.sortedBy { it.from }) {
            if (!s.to.isAfter(s.from)) continue
            if (end == null || s.from.isAfter(end)) {
                if (start != null) total += Duration.between(start, end)
                start = s.from
                end = s.to
            } else if (s.to.isAfter(end)) {
                end = s.to
            }
        }
        if (start != null) total += Duration.between(start, end)
        return total.toMinutes().toInt()
    }

    private fun beats(a: SleepNight, b: SleepNight): Boolean {
        val staged = (a.deepMinutes + a.remMinutes + a.lightMinutes).compareTo(b.deepMinutes + b.remMinutes + b.lightMinutes)
        if (staged != 0) return staged > 0
        val asleep = a.asleepMinutes.compareTo(b.asleepMinutes)
        if (asleep != 0) return asleep > 0
        return a.sourceKey < b.sourceKey
    }
}
