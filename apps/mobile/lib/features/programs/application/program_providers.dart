import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/clock.dart';
import '../../catalog/application/catalog_providers.dart';
import '../../catalog/application/exercise_choices_provider.dart';
import '../../catalog/domain/catalog_models.dart';
import '../../catalog/domain/catalog_programs.dart';
import '../../train/train_library_state.dart';
import '../../workouts/data/objectbox_workout_library_repository.dart';
import '../data/objectbox_program_outbox.dart';
import '../data/objectbox_program_repository.dart';
import '../data/program_notice_repository.dart';
import '../domain/program_notice.dart';
import '../domain/program_models.dart';
import '../domain/program_schedule.dart';
import '../domain/program_status.dart';
import '../../workouts/data/objectbox_workout_repository.dart';
import '../../workouts/domain/workout_library_models.dart';

/// Programs the phone can show from the cached catalogue.
final catalogProgramsProvider = Provider<List<CatalogProgram>>((ref) {
  final snapshot = safeCatalogState(() => ref.watch(catalogStateProvider))
      .snapshot;
  return snapshot == null ? const [] : browsablePrograms(snapshot);
});

/// The user's programs from the account store, newest first. Empty when the
/// store is not available. Invalidate after a write.
final localProgramsProvider = Provider.autoDispose<List<TrainingProgramRecord>>(
  (ref) {
    try {
      return ref.watch(programRepositoryProvider).listPrograms();
    } on Object {
      return const [];
    }
  },
);

final localProgramProvider = Provider.autoDispose
    .family<TrainingProgramRecord?, String>((ref, uuid) {
      try {
        final program = ref.watch(programRepositoryProvider).getProgram(uuid);
        return program == null || program.archivedAtMs != null ? null : program;
      } on Object {
        return null;
      }
    });

/// What Account & sync says about program backup.
class ProgramBackupStatus {
  const ProgramBackupStatus({
    this.pending = 0,
    this.rejected = 0,
    this.unknown = false,
  });

  /// Changes still waiting to reach the cloud.
  final int pending;

  /// Snapshots the server refused for good.
  final int rejected;

  /// The store could not be read: nothing can be said.
  final bool unknown;
}

/// Invalidated after each sync drain.
final programBackupStatusProvider = Provider.autoDispose<ProgramBackupStatus>((
  ref,
) {
  try {
    final outbox = ref.watch(programOutboxProvider);
    return ProgramBackupStatus(
      pending: outbox.pendingCount(),
      rejected: outbox.rejectedCount(),
    );
  } on Object {
    return const ProgramBackupStatus(unknown: true);
  }
});

/// Why restoring programs is paused (`invalid_change`, `newer_schema`), or
/// null.
final programRestoreBlockedCodeProvider = Provider.autoDispose<String?>((ref) {
  try {
    return ref.watch(programNoticeRepositoryProvider).blockedCode();
  } on Object {
    return null;
  }
});

/// Cloud notices for the Programs page. Empty when the store is unavailable.
final programNoticesProvider = Provider.autoDispose<List<ProgramNotice>>((ref) {
  try {
    return ref.watch(programNoticeRepositoryProvider).list();
  } on Object {
    return const [];
  }
});

/// Whether the cloud deleted this program (Your program says so instead of
/// "not available").
final programDeletedElsewhereProvider = Provider.autoDispose
    .family<bool, String>((ref, uuid) {
      try {
        return ref
            .watch(programNoticeRepositoryProvider)
            .isDeletedInCloud(uuid);
      } on Object {
        return false;
      }
    });

/// What the Train card for the active program shows.
class ActiveProgramCard {
  const ActiveProgramCard(
    this.program,
    this.todayWorkout, {
    this.unavailable = false,
  });
  final TrainingProgramRecord program;

  /// Name of today's workout, or null on a rest day or when it is
  /// [unavailable].
  final String? todayWorkout;

  /// Today's day points at a plan that is missing or archived.
  final bool unavailable;
}

final activeProgramCardProvider = Provider.autoDispose<ActiveProgramCard?>((
  ref,
) {
  final active = ref
      .watch(localProgramsProvider)
      .where((p) => p.isActive)
      .firstOrNull;
  if (active == null) return null;
  final planUuid = dayFor(active, ref.watch(localNowProvider)).planUuid;
  String? name;
  if (planUuid != null) {
    try {
      name = ref
          .watch(workoutLibraryRepositoryProvider)
          .getPlan(planUuid)
          ?.name;
    } on Object {
      name = null;
    }
  }
  return ActiveProgramCard(
    active,
    name,
    unavailable: planUuid != null && name == null,
  );
});

/// The active program's current week, computed fresh from the clock, the
/// program's plans and its finished sessions. Never stored.
class ProgramWeek {
  const ProgramWeek({
    required this.program,
    required this.localToday,
    required this.rows,
    required this.plans,
    required this.latestMissed,
    required this.nextTraining,
  });
  final TrainingProgramRecord program;
  final DateTime localToday;
  final List<ProgramWeekRow> rows;

  /// The program's available plans by UUID.
  final Map<String, WorkoutPlanRecord> plans;
  final ({DateTime date, ProgramDayRecord day})? latestMissed;
  final ({DateTime date, ProgramDayRecord day})? nextTraining;

  ProgramWeekRow? get todayRow => rows
      .where(
        (r) =>
            r.date ==
            DateTime(localToday.year, localToday.month, localToday.day),
      )
      .firstOrNull;
}

/// Null without an active program or when the store is unavailable.
/// Not tied to the workout provider (which only notifies when its value
/// changes): the active workout page invalidates this after every committed
/// action, program edits go through [invalidatePrograms], and
/// [localNowProvider] refreshes it on resume and at midnight.
final programWeekProvider = Provider.autoDispose<ProgramWeek?>((ref) {
  final active = ref
      .watch(localProgramsProvider)
      .where((p) => p.isActive)
      .firstOrNull;
  if (active == null) return null;
  final localToday = ref.watch(localNowProvider);
  try {
    final plans = ref
        .watch(programRepositoryProvider)
        .programPlans(active.uuid);
    final available = {for (final p in plans) p.uuid};
    final sessions = ref
        .watch(workoutRepositoryProvider)
        .listProgramSessions(active.uuid);
    return ProgramWeek(
      program: active,
      localToday: localToday,
      rows: programWeekStatus(
        program: active,
        localToday: localToday,
        sessions: sessions,
        availablePlanUuids: available,
      ),
      plans: {for (final p in plans) p.uuid: p},
      latestMissed: latestMissed(
        program: active,
        localToday: localToday,
        sessions: sessions,
        availablePlanUuids: available,
      ),
      nextTraining: nextTraining(
        program: active,
        localToday: localToday,
        availablePlanUuids: available,
      ),
    );
  } on Object catch (error) {
    // The type only: never values from the store.
    debugPrint('programWeekProvider failed: ${error.runtimeType}');
    return null;
  }
});

/// True when the program store cannot be read, or an active program exists
/// but its week could not be worked out. Today shows an error then, never
/// "No program yet".
final programsLoadFailedProvider = Provider.autoDispose<bool>((ref) {
  try {
    final programs = ref.watch(programRepositoryProvider).listPrograms();
    if (!programs.any((p) => p.isActive)) return false;
    return ref.watch(programWeekProvider) == null;
  } on Object {
    return true;
  }
});

/// Refresh every screen that shows programs or program plans.
/// The same reload for the sync coordinator, which only has a provider [Ref]:
/// cloud state (restore, deleted elsewhere, kept both) changed program rows.
void invalidateProgramsFrom(Ref ref) {
  ref.invalidate(localProgramsProvider);
  ref.invalidate(localProgramProvider);
  ref.invalidate(activeProgramCardProvider);
  ref.invalidate(programWeekProvider);
  ref.invalidate(programsLoadFailedProvider);
  ref.invalidate(trainLibraryProvider);
  ref.invalidate(programNoticesProvider);
  ref.invalidate(programDeletedElsewhereProvider);
  ref.invalidate(programBackupStatusProvider);
  ref.invalidate(programRestoreBlockedCodeProvider);
}

void invalidatePrograms(WidgetRef ref) {
  ref.invalidate(localProgramsProvider);
  ref.invalidate(localProgramProvider);
  ref.invalidate(activeProgramCardProvider);
  ref.invalidate(programWeekProvider);
  ref.invalidate(programsLoadFailedProvider);
  ref.invalidate(trainLibraryProvider);
}
