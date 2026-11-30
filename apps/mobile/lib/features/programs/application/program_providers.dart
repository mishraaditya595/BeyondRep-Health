import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../catalog/application/catalog_providers.dart';
import '../../catalog/application/exercise_choices_provider.dart';
import '../../catalog/domain/catalog_models.dart';
import '../../catalog/domain/catalog_programs.dart';
import '../../train/train_library_state.dart';
import '../data/objectbox_program_outbox.dart';
import '../data/objectbox_program_repository.dart';
import '../data/program_notice_repository.dart';
import '../domain/program_notice.dart';
import '../domain/program_models.dart';
import '../domain/program_routine.dart';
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
    this.nextWorkout, {
    this.unavailable = false,
  });
  final TrainingProgramRecord program;

  /// Name of the Next workout, or null for an empty routine or when it is
  /// [unavailable].
  final String? nextWorkout;

  /// Next points at a plan that is missing or archived.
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
  final routine = ref.watch(programRoutineProvider);
  final next = routine?.nextPlan;
  return ActiveProgramCard(
    active,
    next?.name,
    unavailable:
        routine != null && routine.nextPlanUuid != null && next == null,
  );
});

/// The active program as an ordered routine with its Next workout (ADR-0019),
/// computed fresh from the program, its plans and this phone's finished
/// sessions. Never stored.
class ProgramRoutineView {
  const ProgramRoutineView({
    required this.program,
    required this.plans,
    required this.nextPlanUuid,
  });
  final TrainingProgramRecord program;

  /// The program's available workouts in routine order.
  final List<WorkoutPlanRecord> plans;

  /// The workout after the last one finished from this program, wrapping
  /// around; null for an empty routine.
  final String? nextPlanUuid;

  WorkoutPlanRecord? get nextPlan =>
      plans.where((p) => p.uuid == nextPlanUuid).firstOrNull;
}

/// Null without an active program or when the store is unavailable.
/// Not tied to the workout provider (which only notifies when its value
/// changes): the active workout page invalidates this after every committed
/// action and program edits go through [invalidatePrograms].
final programRoutineProvider = Provider.autoDispose<ProgramRoutineView?>((ref) {
  final active = ref
      .watch(localProgramsProvider)
      .where((p) => p.isActive)
      .firstOrNull;
  if (active == null) return null;
  try {
    final plans = ref
        .watch(programRepositoryProvider)
        .programPlans(active.uuid);
    final sessions = ref
        .watch(workoutRepositoryProvider)
        .listProgramSessions(active.uuid);
    return ProgramRoutineView(
      program: active,
      plans: plans,
      nextPlanUuid: nextRoutinePlan([
        for (final p in plans) p.uuid,
      ], sessions.firstOrNull?.planUuid),
    );
  } on Object catch (error) {
    // The type only: never values from the store.
    debugPrint('programRoutineProvider failed: ${error.runtimeType}');
    return null;
  }
});

/// True when the program store cannot be read, or an active program exists
/// but its routine could not be worked out. Today shows an error then, never
/// "No program yet".
final programsLoadFailedProvider = Provider.autoDispose<bool>((ref) {
  try {
    final programs = ref.watch(programRepositoryProvider).listPrograms();
    if (!programs.any((p) => p.isActive)) return false;
    return ref.watch(programRoutineProvider) == null;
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
  ref.invalidate(programRoutineProvider);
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
  ref.invalidate(programRoutineProvider);
  ref.invalidate(programsLoadFailedProvider);
  ref.invalidate(trainLibraryProvider);
}
