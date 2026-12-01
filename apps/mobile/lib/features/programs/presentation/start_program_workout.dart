import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../health/widgets/readiness_note.dart';
import '../../train/active_workout_state.dart';
import '../../watch/widgets/live_watch_auto_open.dart';
import '../application/program_providers.dart';

const _startFailedMessage =
    'Couldn\'t start this workout. Check the program and any unfinished '
    'workout.';

/// Starts [planUuid] of the active program [programUuid] and opens the
/// logger. Reports problems through [onFailed]; the caller keeps any busy
/// state.
Future<void> startProgramWorkoutFlow(
  BuildContext context,
  WidgetRef ref, {
  required String programUuid,
  required String planUuid,
  required void Function(String message) onFailed,
}) async {
  void startFailed() {
    onFailed(_startFailedMessage);
    ref.invalidate(activeWorkoutProvider);
  }

  if (openLiveWatchWorkoutInstead(context, ref)) return;
  final active = ref.read(activeWorkoutProvider);
  if (active.value != null || active.hasError) {
    startFailed();
    return;
  }
  if (!await confirmReadinessBeforeStart(context, ref) || !context.mounted) {
    return;
  }
  try {
    ref
        .read(workoutActionsProvider)
        .startProgramWorkout(programUuid: programUuid, planUuid: planUuid);
    ref.invalidate(activeWorkoutProvider);
    invalidatePrograms(ref);
  } on ProgramWorkoutChanged {
    // The routine changed since the screen was built: show the current one
    // instead of starting a workout that is no longer in it.
    invalidatePrograms(ref);
    onFailed('This workout changed. Check the program and try again.');
    return;
  } on Object {
    startFailed();
    // The program may have been archived or deactivated: show what is stored.
    invalidatePrograms(ref);
    return;
  }
  await context.push<void>('/train/workout');
}
