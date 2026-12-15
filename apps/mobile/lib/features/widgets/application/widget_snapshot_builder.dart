import 'dart:convert';

import '../../../core/units/load_units.dart';
import '../../health/application/health_overview.dart';
import '../../health/domain/daily_series.dart';
import '../../health/domain/readiness.dart';
import '../../programs/application/program_providers.dart';
import '../../progress/domain/progress_overview.dart';
import '../../progress/domain/workout_history_models.dart';
import '../../progress/muscle_recovery.dart';
import '../../today/today_overview.dart';
import '../../watch/application/watch_snapshots.dart';
import '../../workouts/domain/workout_library_models.dart';
import '../../workouts/domain/workout_models.dart';
import '../domain/widget_snapshot.dart';

// Pure builder for the `widget_snapshot/v1` the phone hands to its home
// screen widgets. Reads no provider, store or platform; health values come
// from [buildHealthSnapshot] so the "today only" rules exist once. Every
// value is clamped to the contract bounds so the result always decodes.

/// What the publisher reads from the active workout providers.
class WidgetActiveInput {
  const WidgetActiveInput({
    required this.source,
    required this.kind,
    required this.title,
    required this.startedAtUtc,
    this.paused,
  });

  /// `phone` or `watch`.
  final String source;

  /// `strength` or `activity`.
  final String kind;
  final String title;
  final DateTime startedAtUtc;
  final bool? paused;
}

const _healthMessageId = '00000000-0000-4000-8000-000000000000';

/// Contract limits count code points; null when empty after trimming.
String? _title(String text, int max) {
  final runes = text.trim().runes;
  if (runes.isEmpty) return null;
  return String.fromCharCodes(runes.take(max));
}

int _clamp(num v, int min, int max) => v.clamp(min, max).toInt();

String _localDate(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-'
    '${t.month.toString().padLeft(2, '0')}-'
    '${t.day.toString().padLeft(2, '0')}';

WidgetSnapshot buildWidgetSnapshot({
  required String accountKey,
  required DateTime localNow,
  required DateTime nowUtc,
  required bool uses24h,
  required WorkoutHistorySnapshot history,
  required ProgramRoutineView? routine,
  required List<ExerciseRecord> exercises,
  required WidgetActiveInput? active,
  required MuscleRecovery recovery,
  required HealthOverview? overview,
  required bool healthStale,
  int maxBytes = widgetSnapshotMaxBytes,
  LoadUnit loadUnit = LoadUnit.kg,
}) {
  final unit = watchLoadUnit(loadUnit);

  final activeTitle = active == null ? null : _title(active.title, 60);
  final activeSession = active == null || activeTitle == null
      ? null
      : WidgetActiveSession(
          source: active.source,
          kind: active.kind,
          title: activeTitle,
          startedAtUtc: active.startedAtUtc,
          paused: active.paused,
        );

  final week = buildWidgetWeek(history, routine, localNow, unit);

  final recoveryGroups = buildWidgetRecovery(recovery);

  var next = buildWidgetNextWorkout(routine, exercises);
  var latest = _latest(history);

  WidgetSnapshot make(
    List<WidgetRecoveryGroup> groups,
    WidgetNextWorkout? nextWorkout,
    WidgetLatestWorkout? latestWorkout,
  ) => WidgetSnapshot(
    accountKey: accountKey,
    generatedAtUtc: nowUtc,
    localDate: _localDate(localNow),
    expiresAtUtc: DateTime(
      localNow.year,
      localNow.month,
      localNow.day + 1,
    ).toUtc(),
    loadUnit: unit,
    uses24h: uses24h,
    training: WidgetTraining(
      activeSession: activeSession,
      nextWorkout: nextWorkout,
      week: week,
      recovery: groups.isEmpty ? null : List.unmodifiable(groups),
      latestWorkout: latestWorkout,
    ),
    health: _health(accountKey, overview, localNow, healthStale),
  );

  bool fits(WidgetSnapshot s) =>
      utf8.encode(jsonEncode(s.toJson())).length <= maxBytes;

  // Over the cap: drop recovery items from the lowest load, then the next
  // workout's muscle groups, then the latest workout.
  final groups = [...recoveryGroups];
  var snapshot = make(groups, next, latest);
  while (!fits(snapshot) && groups.isNotEmpty) {
    groups.removeLast();
    snapshot = make(groups, next, latest);
  }
  if (!fits(snapshot) && next?.muscleGroups != null) {
    next = WidgetNextWorkout(
      programUuid: next!.programUuid,
      planUuid: next.planUuid,
      programTitle: next.programTitle,
      workoutTitle: next.workoutTitle,
      position: next.position,
      roundLength: next.roundLength,
      exerciseCount: next.exerciseCount,
      setCount: next.setCount,
    );
    snapshot = make(groups, next, latest);
  }
  if (!fits(snapshot) && latest != null) {
    latest = null;
    snapshot = make(groups, next, latest);
  }
  return snapshot;
}

/// Recovery groups with a load, largest first, at most 8; the same rule for
/// the phone widgets and the watches.
List<WidgetRecoveryGroup> buildWidgetRecovery(MuscleRecovery recovery) {
  // Largest load first; ties by name so the output is deterministic.
  final loaded =
      [
        for (final e in recovery.groups.entries)
          if (e.value.isFinite && e.value > 0 && _title(e.key, 24) != null) e,
      ]..sort((a, b) {
        final byLoad = b.value.compareTo(a.value);
        return byLoad != 0 ? byLoad : a.key.compareTo(b.key);
      });
  return [
    for (final e in loaded.take(8))
      WidgetRecoveryGroup(
        group: _title(e.key, 24)!,
        loadMilli: _clamp((e.value * 1000).floor(), 0, 1000),
        recovered: e.value < recoveredBelow,
      ),
  ];
}

/// The week of [localNow] (Sunday first) for the widgets and the watches.
WidgetWeek buildWidgetWeek(
  WorkoutHistorySnapshot history,
  ProgramRoutineView? routine,
  DateTime localNow,
  String unit,
) {
  final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
  final overview = weekOverview(history, today, outside: const []);
  final grams = overview.volumeGramReps;
  final volume = grams == null
      ? null
      : (unit == 'lb' ? grams / 453.59237 : grams / 1000).round();
  final planCount = routine?.plans.length ?? 0;
  return WidgetWeek(
    weekStartLocalDate: _localDate(weekDays(today).first),
    workoutsDone: _clamp(overview.sessions, 0, 99),
    target: planCount == 0 ? null : _clamp(planCount, 1, 30),
    dayCounts: [
      for (final c in sessionsPerDay(history, today)) _clamp(c, 0, 20),
    ],
    trainingMinutes: _clamp(overview.workoutTime.inMinutes, 0, 10080),
    volume: volume == null || volume < 1 ? null : volume,
    streakWeeks: _clamp(
      monthConsistency(history, today, today).weekStreak,
      0,
      520,
    ),
  );
}

WidgetNextWorkout? buildWidgetNextWorkout(
  ProgramRoutineView? routine,
  List<ExerciseRecord> exercises,
) {
  final plan = routine?.nextPlan;
  if (routine == null || plan == null) return null;
  // A title the contract cannot carry empty: leave the object out.
  final programTitle = _title(routine.program.name, 60);
  final workoutTitle = _title(plan.name, 60);
  if (programTitle == null || workoutTitle == null) return null;

  final byId = {for (final e in exercises) e.uuid: e};
  // Warm-ups and stretches are not training: no muscle group and no sets,
  // as in plan fit.
  final rows = [
    for (final row in plan.exercises)
      if (byId[row.exerciseUuid]?.isNonTraining != true) row,
  ]..sort((a, b) => a.position.compareTo(b.position));
  final groups = <String>[];
  for (final row in rows) {
    final raw = byId[row.exerciseUuid]?.muscleGroup;
    final group = raw == null ? null : _title(groupDisplayName(raw), 24);
    if (group != null && !groups.contains(group)) groups.add(group);
    if (groups.length == 4) break;
  }
  final roundLength = _clamp(routine.plans.length, 1, 30);
  final index = routine.plans.indexWhere((p) => p.uuid == plan.uuid);
  return WidgetNextWorkout(
    programUuid: routine.program.uuid,
    planUuid: plan.uuid,
    programTitle: programTitle,
    workoutTitle: workoutTitle,
    position: _clamp(index + 1, 1, roundLength),
    roundLength: roundLength,
    exerciseCount: _clamp(plan.exercises.length, 0, 60),
    setCount: _clamp(
      rows.fold<int>(
        0,
        (sum, e) => sum + (e.targetSets < 0 ? 0 : e.targetSets),
      ),
      0,
      600,
    ),
    muscleGroups: groups.isEmpty ? null : List.unmodifiable(groups),
  );
}

WidgetLatestWorkout? _latest(WorkoutHistorySnapshot history) {
  WorkoutSessionRecord? newest;
  for (final s in finishedSessions(history)) {
    if (newest == null || s.completedAtUtc!.isAfter(newest.completedAtUtc!)) {
      newest = s;
    }
  }
  if (newest == null) return null;
  final title = _title(newest.name, 60);
  if (title == null) return null;
  return WidgetLatestWorkout(
    title: title,
    finishedLocalDate: _localDate(originalLocalDay(newest)),
    durationMinutes: _clamp(sessionDuration(newest).inMinutes, 0, 1440),
    setCount: _clamp(
      newest.sets.where((s) => s.status == WorkoutSetStatus.completed).length,
      0,
      600,
    ),
  );
}

/// The short words a widget shows beside the energy score: at most 24 code
/// points, so nothing is cut.
String widgetEnergyHeadline(ReadinessBand band) => switch (band) {
  ReadinessBand.good => 'Good to train',
  ReadinessBand.fair => 'Watch your effort',
  ReadinessBand.low => 'Take it easier',
};

WidgetHealth? _health(
  String accountKey,
  HealthOverview? overview,
  DateTime localNow,
  bool stale,
) {
  if (overview == null) return null;
  final snap = buildHealthSnapshot(
    accountKey: accountKey,
    overview: overview,
    localNow: localNow,
    messageId: _healthMessageId,
  );

  WidgetEnergy? energy;
  final r = snap?.readiness;
  if (r != null) {
    final headline = widgetEnergyHeadline(
      ReadinessBand.values.byName(r['band']! as String),
    );
    energy = WidgetEnergy.score(
      score: _clamp(r['score']! as int, 0, 100),
      band: r['band']! as String,
      headline: headline,
      asOfUtc: DateTime.parse(snap!.asOfUtc),
    );
  } else if (currentEnergy(overview, localNow)?.start.result
      case ReadinessNotReady(:final daysUntilBaseline?)) {
    energy = WidgetEnergy.learning(
      learningDaysLeft: _clamp(daysUntilBaseline, 1, 30),
    );
  }

  WidgetSleep? sleep;
  final s = snap?.sleep;
  if (s != null) {
    int? minutes(String key) =>
        s[key] is int ? _clamp(s[key]! as int, 0, 1440) : null;
    sleep = WidgetSleep(
      asleepMinutes: minutes('asleep_minutes')!,
      score: s['score'] is int ? _clamp(s['score']! as int, 0, 100) : null,
      deepMinutes: minutes('deep_minutes'),
      remMinutes: minutes('rem_minutes'),
      coreMinutes: minutes('core_minutes'),
    );
  }

  // A reading outside the contract range is not a reading: leave it out.
  final bpm = snap?.restingHrBpm;
  final hrv = snap?.hrvMs;
  final restingBpm = bpm != null && bpm >= 25 && bpm <= 250 ? bpm : null;
  final hrvMs = hrv != null && hrv >= 1 && hrv <= 500 ? hrv : null;
  final heart = restingBpm == null && hrvMs == null
      ? null
      : WidgetHeart(restingBpm: restingBpm, hrvMs: hrvMs);

  final steps = snap?.steps;
  final kcal = snap?.activeEnergyKcal;
  final activity = steps == null && kcal == null
      ? null
      : WidgetActivity(
          steps: steps == null ? null : _clamp(steps, 0, 200000),
          activeKcal: kcal == null ? null : _clamp(kcal, 0, 20000),
        );

  WidgetBody? body;
  if (overview.body case SectionData(:final value)) {
    final w = value.weight;
    if (w != null && w.value.isFinite && w.value >= 20 && w.value <= 400) {
      body = WidgetBody(
        // Grams, not 0.1 kg: a weight typed in pounds converts back to the
        // same pounds on the widget (ADR-0028).
        weightKg: (w.value * 1000).roundToDouble() / 1000,
        measuredLocalDate: _localDate(dayOf(w.day)),
      );
    }
  }

  return WidgetHealth(
    stale: stale,
    energy: energy,
    sleep: sleep,
    heart: heart,
    activity: activity,
    body: body,
  );
}
