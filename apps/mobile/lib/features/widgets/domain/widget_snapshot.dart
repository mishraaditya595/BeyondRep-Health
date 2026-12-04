import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../watch/domain/contract_reader.dart';

/// The phone to widget snapshot (`contracts/widget_snapshot/v1`). A missing
/// value is an absent key, never 0 and never null. Decoding is strict: unknown
/// keys, wrong types and out-of-range values throw [FormatException]. Equality
/// is by [WidgetSnapshot.encode]; the value classes define no `==`.

/// Largest serialized snapshot (compact UTF-8 JSON).
const widgetSnapshotMaxBytes = 8192;

final _utcPattern = RegExp(
  r'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$',
);

/// Whole milliseconds, always with three fractional digits and `Z`.
String _utc(DateTime t) => DateTime.fromMillisecondsSinceEpoch(
  t.millisecondsSinceEpoch,
  isUtc: true,
).toIso8601String();

DateTime? _calendarDate(String s) {
  final y = int.parse(s.substring(0, 4));
  final m = int.parse(s.substring(5, 7));
  final d = int.parse(s.substring(8, 10));
  if (m < 1 || m > 12 || d < 1 || d > DateTime.utc(y, m + 1, 0).day) {
    return null;
  }
  return DateTime.utc(y, m, d);
}

FormatException _bad(String what) => FormatException('widget_snapshot: $what');

DateTime _readUtc(StrictObject o, String key) {
  final s = o.string(key, pattern: _utcPattern);
  o.dateTime(key); // calendar and clock ranges
  return DateTime.parse(s);
}

String _readDate(StrictObject o, String key) {
  final s = o.localDate(key);
  if (_calendarDate(s) == null) throw _bad('invalid date');
  return s;
}

Map<String, Object?> _clean(Map<String, Object?> m) => {
  for (final e in m.entries)
    if (e.value != null) e.key: e.value,
};

@immutable
class WidgetActiveSession {
  const WidgetActiveSession({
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

  Map<String, Object?> toJson() => _clean({
    'source': source,
    'kind': kind,
    'title': title,
    'started_at_utc': _utc(startedAtUtc),
    'paused': paused,
  });

  static WidgetActiveSession _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {'source', 'kind', 'title', 'started_at_utc'},
      optional: {'paused'},
    );
    return WidgetActiveSession(
      source: o.oneOf('source', {'phone', 'watch'}),
      kind: o.oneOf('kind', {'strength', 'activity'}),
      title: o.string('title', max: 60),
      startedAtUtc: _readUtc(o, 'started_at_utc'),
      paused: o.has('paused') ? o.boolean('paused') : null,
    );
  }
}

@immutable
class WidgetNextWorkout {
  const WidgetNextWorkout({
    required this.programUuid,
    required this.planUuid,
    required this.programTitle,
    required this.workoutTitle,
    required this.position,
    required this.roundLength,
    required this.exerciseCount,
    required this.setCount,
    this.muscleGroups,
  });

  final String programUuid;
  final String planUuid;
  final String programTitle;
  final String workoutTitle;
  final int position;
  final int roundLength;
  final int exerciseCount;
  final int setCount;
  final List<String>? muscleGroups;

  Map<String, Object?> toJson() => _clean({
    'program_uuid': programUuid,
    'plan_uuid': planUuid,
    'program_title': programTitle,
    'workout_title': workoutTitle,
    'position': position,
    'round_length': roundLength,
    'exercise_count': exerciseCount,
    'set_count': setCount,
    'muscle_groups': muscleGroups,
  });

  static WidgetNextWorkout _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {
        'program_uuid',
        'plan_uuid',
        'program_title',
        'workout_title',
        'position',
        'round_length',
        'exercise_count',
        'set_count',
      },
      optional: {'muscle_groups'},
    );
    final position = o.integer('position', min: 1, max: 30);
    final roundLength = o.integer('round_length', min: 1, max: 30);
    if (position > roundLength) throw _bad('position after round_length');
    List<String>? groups;
    if (o.has('muscle_groups')) {
      final list = o.list('muscle_groups', max: 4);
      if (list.isEmpty) throw _bad('muscle_groups empty');
      groups = [for (final g in list) _text(g, 24)];
    }
    return WidgetNextWorkout(
      programUuid: o.uuid('program_uuid'),
      planUuid: o.uuid('plan_uuid'),
      programTitle: o.string('program_title', max: 60),
      workoutTitle: o.string('workout_title', max: 60),
      position: position,
      roundLength: roundLength,
      exerciseCount: o.integer('exercise_count', max: 60),
      setCount: o.integer('set_count', max: 600),
      muscleGroups: groups,
    );
  }
}

String _text(Object? v, int max) {
  if (v is! String || v.isEmpty || v.runes.length > max) {
    throw _bad('invalid text');
  }
  return v;
}

@immutable
class WidgetWeek {
  const WidgetWeek({
    required this.weekStartLocalDate,
    required this.workoutsDone,
    required this.dayCounts,
    required this.trainingMinutes,
    required this.streakWeeks,
    this.target,
    this.volume,
  });

  /// A Sunday.
  final String weekStartLocalDate;
  final int workoutsDone;
  final int? target;

  /// Seven counts, Sunday first.
  final List<int> dayCounts;
  final int trainingMinutes;
  final int? volume;
  final int streakWeeks;

  Map<String, Object?> toJson() => _clean({
    'week_start_local_date': weekStartLocalDate,
    'workouts_done': workoutsDone,
    'target': target,
    'day_counts': dayCounts,
    'training_minutes': trainingMinutes,
    'volume': volume,
    'streak_weeks': streakWeeks,
  });

  static WidgetWeek _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {
        'week_start_local_date',
        'workouts_done',
        'day_counts',
        'training_minutes',
        'streak_weeks',
      },
      optional: {'target', 'volume'},
    );
    final start = _readDate(o, 'week_start_local_date');
    if (_calendarDate(start)!.weekday != DateTime.sunday) {
      throw _bad('week does not start on a Sunday');
    }
    final raws = o.list('day_counts');
    if (raws.length != 7) throw _bad('day_counts needs 7 items');
    final counts = [
      for (final c in raws)
        StrictObject({'v': c}, required: {'v'}).integer('v', max: 20),
    ];
    return WidgetWeek(
      weekStartLocalDate: start,
      workoutsDone: o.integer('workouts_done', max: 99),
      target: o.optionalInteger('target', min: 1, max: 30),
      dayCounts: List.unmodifiable(counts),
      trainingMinutes: o.integer('training_minutes', max: 10080),
      volume: o.optionalInteger('volume', min: 1),
      streakWeeks: o.integer('streak_weeks', max: 520),
    );
  }
}

@immutable
class WidgetRecoveryGroup {
  const WidgetRecoveryGroup({
    required this.group,
    required this.loadMilli,
    required this.recovered,
  });

  final String group;

  /// 0 to 1000; higher means more recent load.
  final int loadMilli;
  final bool recovered;

  Map<String, Object?> toJson() => {
    'group': group,
    'load_milli': loadMilli,
    'recovered': recovered,
  };

  static WidgetRecoveryGroup _from(Object? raw) {
    final o = StrictObject(raw, required: {'group', 'load_milli', 'recovered'});
    return WidgetRecoveryGroup(
      group: o.string('group', max: 24),
      loadMilli: o.integer('load_milli', max: 1000),
      recovered: o.boolean('recovered'),
    );
  }
}

@immutable
class WidgetLatestWorkout {
  const WidgetLatestWorkout({
    required this.title,
    required this.finishedLocalDate,
    required this.durationMinutes,
    required this.setCount,
  });

  final String title;
  final String finishedLocalDate;
  final int durationMinutes;
  final int setCount;

  Map<String, Object?> toJson() => {
    'title': title,
    'finished_local_date': finishedLocalDate,
    'duration_minutes': durationMinutes,
    'set_count': setCount,
  };

  static WidgetLatestWorkout _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {
        'title',
        'finished_local_date',
        'duration_minutes',
        'set_count',
      },
    );
    return WidgetLatestWorkout(
      title: o.string('title', max: 60),
      finishedLocalDate: _readDate(o, 'finished_local_date'),
      durationMinutes: o.integer('duration_minutes', max: 1440),
      setCount: o.integer('set_count', max: 600),
    );
  }
}

@immutable
class WidgetTraining {
  const WidgetTraining({
    required this.week,
    this.activeSession,
    this.nextWorkout,
    this.recovery,
    this.latestWorkout,
  });

  final WidgetActiveSession? activeSession;
  final WidgetNextWorkout? nextWorkout;
  final WidgetWeek week;
  final List<WidgetRecoveryGroup>? recovery;
  final WidgetLatestWorkout? latestWorkout;

  Map<String, Object?> toJson() => _clean({
    'active_session': activeSession?.toJson(),
    'next_workout': nextWorkout?.toJson(),
    'week': week.toJson(),
    'recovery': recovery == null
        ? null
        : [for (final g in recovery!) g.toJson()],
    'latest_workout': latestWorkout?.toJson(),
  });

  static WidgetTraining _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {'week'},
      optional: {
        'active_session',
        'next_workout',
        'recovery',
        'latest_workout',
      },
    );
    List<WidgetRecoveryGroup>? recovery;
    if (o.has('recovery')) {
      final list = o.list('recovery', max: 8);
      if (list.isEmpty) throw _bad('recovery empty');
      recovery = List.unmodifiable([
        for (final g in list) WidgetRecoveryGroup._from(g),
      ]);
    }
    return WidgetTraining(
      activeSession: o.has('active_session')
          ? WidgetActiveSession._from(o.map['active_session'])
          : null,
      nextWorkout: o.has('next_workout')
          ? WidgetNextWorkout._from(o.map['next_workout'])
          : null,
      week: WidgetWeek._from(o.map['week']),
      recovery: recovery,
      latestWorkout: o.has('latest_workout')
          ? WidgetLatestWorkout._from(o.map['latest_workout'])
          : null,
    );
  }
}

/// Either the score form or the learning form, never both.
@immutable
class WidgetEnergy {
  const WidgetEnergy.score({
    required int this.score,
    required String this.band,
    required String this.headline,
    required DateTime this.asOfUtc,
  }) : learningDaysLeft = null;

  const WidgetEnergy.learning({required int this.learningDaysLeft})
    : score = null,
      band = null,
      headline = null,
      asOfUtc = null;

  final int? score;

  /// `good`, `fair` or `low`.
  final String? band;
  final String? headline;
  final DateTime? asOfUtc;
  final int? learningDaysLeft;

  Map<String, Object?> toJson() => learningDaysLeft != null
      ? {'learning_days_left': learningDaysLeft}
      : {
          'score': score,
          'band': band,
          'headline': headline,
          'as_of_utc': _utc(asOfUtc!),
        };

  static WidgetEnergy _from(Object? raw) {
    if (raw is Map && raw.containsKey('learning_days_left')) {
      final o = StrictObject(raw, required: {'learning_days_left'});
      return WidgetEnergy.learning(
        learningDaysLeft: o.integer('learning_days_left', min: 1, max: 30),
      );
    }
    final o = StrictObject(
      raw,
      required: {'score', 'band', 'headline', 'as_of_utc'},
    );
    return WidgetEnergy.score(
      score: o.integer('score', max: 100),
      band: o.oneOf('band', {'good', 'fair', 'low'}),
      headline: o.string('headline', max: 24),
      asOfUtc: _readUtc(o, 'as_of_utc'),
    );
  }
}

@immutable
class WidgetSleep {
  const WidgetSleep({
    required this.asleepMinutes,
    this.score,
    this.deepMinutes,
    this.remMinutes,
    this.coreMinutes,
  });

  final int asleepMinutes;
  final int? score;
  final int? deepMinutes;
  final int? remMinutes;
  final int? coreMinutes;

  Map<String, Object?> toJson() => _clean({
    'asleep_minutes': asleepMinutes,
    'score': score,
    'deep_minutes': deepMinutes,
    'rem_minutes': remMinutes,
    'core_minutes': coreMinutes,
  });

  static WidgetSleep _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {'asleep_minutes'},
      optional: {'score', 'deep_minutes', 'rem_minutes', 'core_minutes'},
    );
    return WidgetSleep(
      asleepMinutes: o.integer('asleep_minutes', max: 1440),
      score: o.optionalInteger('score', max: 100),
      deepMinutes: o.optionalInteger('deep_minutes', max: 1440),
      remMinutes: o.optionalInteger('rem_minutes', max: 1440),
      coreMinutes: o.optionalInteger('core_minutes', max: 1440),
    );
  }
}

@immutable
class WidgetHeart {
  const WidgetHeart({this.restingBpm, this.hrvMs})
    : assert(restingBpm != null || hrvMs != null);

  final int? restingBpm;
  final int? hrvMs;

  Map<String, Object?> toJson() =>
      _clean({'resting_bpm': restingBpm, 'hrv_ms': hrvMs});

  static WidgetHeart _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {},
      optional: {'resting_bpm', 'hrv_ms'},
    );
    if (o.map.isEmpty) throw _bad('heart empty');
    return WidgetHeart(
      restingBpm: o.optionalInteger('resting_bpm', min: 25, max: 250),
      hrvMs: o.optionalInteger('hrv_ms', min: 1, max: 500),
    );
  }
}

@immutable
class WidgetActivity {
  const WidgetActivity({this.steps, this.activeKcal})
    : assert(steps != null || activeKcal != null);

  final int? steps;
  final int? activeKcal;

  Map<String, Object?> toJson() =>
      _clean({'steps': steps, 'active_kcal': activeKcal});

  static WidgetActivity _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {},
      optional: {'steps', 'active_kcal'},
    );
    if (o.map.isEmpty) throw _bad('activity empty');
    return WidgetActivity(
      steps: o.optionalInteger('steps', max: 200000),
      activeKcal: o.optionalInteger('active_kcal', max: 20000),
    );
  }
}

@immutable
class WidgetBody {
  const WidgetBody({required this.weightKg, required this.measuredLocalDate});

  final double weightKg;
  final String measuredLocalDate;

  Map<String, Object?> toJson() => {
    'weight_kg': weightKg,
    'measured_local_date': measuredLocalDate,
  };

  static WidgetBody _from(Object? raw) {
    final o = StrictObject(raw, required: {'weight_kg', 'measured_local_date'});
    final w = o.map['weight_kg'];
    if (w is! num || !w.isFinite || w < 20 || w > 400) {
      throw _bad('invalid weight');
    }
    return WidgetBody(
      weightKg: w.toDouble(),
      measuredLocalDate: _readDate(o, 'measured_local_date'),
    );
  }
}

/// Present only while health is connected and readable.
@immutable
class WidgetHealth {
  const WidgetHealth({
    this.stale = false,
    this.energy,
    this.sleep,
    this.heart,
    this.activity,
    this.body,
  });

  /// Serialized as `stale: true` only; false is an absent key.
  final bool stale;
  final WidgetEnergy? energy;
  final WidgetSleep? sleep;
  final WidgetHeart? heart;
  final WidgetActivity? activity;
  final WidgetBody? body;

  Map<String, Object?> toJson() => _clean({
    'connection': 'connected',
    'stale': stale ? true : null,
    'energy': energy?.toJson(),
    'sleep': sleep?.toJson(),
    'heart': heart?.toJson(),
    'activity': activity?.toJson(),
    'body': body?.toJson(),
  });

  static WidgetHealth _from(Object? raw) {
    final o = StrictObject(
      raw,
      required: {'connection'},
      optional: {'stale', 'energy', 'sleep', 'heart', 'activity', 'body'},
    );
    if (o.map['connection'] != 'connected') throw _bad('invalid connection');
    if (o.has('stale') && o.map['stale'] != true) throw _bad('invalid stale');
    return WidgetHealth(
      stale: o.has('stale'),
      energy: o.has('energy') ? WidgetEnergy._from(o.map['energy']) : null,
      sleep: o.has('sleep') ? WidgetSleep._from(o.map['sleep']) : null,
      heart: o.has('heart') ? WidgetHeart._from(o.map['heart']) : null,
      activity: o.has('activity')
          ? WidgetActivity._from(o.map['activity'])
          : null,
      body: o.has('body') ? WidgetBody._from(o.map['body']) : null,
    );
  }
}

@immutable
class WidgetSnapshot {
  const WidgetSnapshot({
    required this.accountKey,
    required this.generatedAtUtc,
    required this.localDate,
    required this.expiresAtUtc,
    required this.loadUnit,
    required this.uses24h,
    required this.training,
    this.health,
  });

  final String accountKey;
  final DateTime generatedAtUtc;
  final String localDate;
  final DateTime expiresAtUtc;

  /// `kg` or `lb`.
  final String loadUnit;
  final bool uses24h;
  final WidgetTraining training;
  final WidgetHealth? health;

  Map<String, Object?> toJson() => _clean({
    'schema_version': 1,
    'account_key': accountKey,
    'generated_at_utc': _utc(generatedAtUtc),
    'local_date': localDate,
    'expires_at_utc': _utc(expiresAtUtc),
    'units': {'load': loadUnit},
    'locale_hints': {'uses_24h': uses24h},
    'training': training.toJson(),
    'health': health?.toJson(),
  });

  /// Compact JSON. Throws [StateError] above [widgetSnapshotMaxBytes] (the
  /// builder trims first) and [FormatException] when the snapshot breaks a
  /// schema or cross-field rule, so an invalid snapshot is never written.
  String encode() {
    final s = jsonEncode(toJson());
    if (utf8.encode(s).length > widgetSnapshotMaxBytes) {
      throw StateError('widget snapshot over $widgetSnapshotMaxBytes bytes');
    }
    fromJson(jsonDecode(s) as Map<String, Object?>);
    return s;
  }

  /// Throws [FormatException] on any schema or cross-field violation.
  static WidgetSnapshot fromJson(Map<String, Object?> json) {
    try {
      return _decode(json);
    } on WatchContractException catch (e) {
      throw _bad(e.code);
    } on JsonUnsupportedObjectError {
      throw _bad('unsupported value');
    }
  }

  static WidgetSnapshot _decode(Map<String, Object?> json) {
    if (utf8.encode(jsonEncode(json)).length > widgetSnapshotMaxBytes) {
      throw _bad('over $widgetSnapshotMaxBytes bytes');
    }
    final o = StrictObject(
      json,
      required: {
        'schema_version',
        'account_key',
        'generated_at_utc',
        'local_date',
        'expires_at_utc',
        'units',
        'locale_hints',
        'training',
      },
      optional: {'health'},
    );
    if (o.integer('schema_version') != 1 || o.map['schema_version'] is! int) {
      throw _bad('unsupported schema_version');
    }
    final generated = _readUtc(o, 'generated_at_utc');
    final expires = _readUtc(o, 'expires_at_utc');
    if (!expires.isAfter(generated)) throw _bad('expiry not after generation');
    final localDate = _readDate(o, 'local_date');
    final units = o.object('units', required: {'load'});
    final hints = o.object('locale_hints', required: {'uses_24h'});
    final training = WidgetTraining._from(o.map['training']);
    final weekStart = _calendarDate(training.week.weekStartLocalDate)!;
    final days = _calendarDate(localDate)!.difference(weekStart).inDays;
    if (days < 0 || days > 6) throw _bad('local_date outside the week');
    return WidgetSnapshot(
      accountKey: o.accountKey(),
      generatedAtUtc: generated,
      localDate: localDate,
      expiresAtUtc: expires,
      loadUnit: units.oneOf('load', {'kg', 'lb'}),
      uses24h: hints.boolean('uses_24h'),
      training: training,
      health: o.has('health') ? WidgetHealth._from(o.map['health']) : null,
    );
  }
}
