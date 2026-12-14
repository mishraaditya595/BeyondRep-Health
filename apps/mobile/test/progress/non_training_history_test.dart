import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final start = DateTime.utc(2026, 12, 10, 10);

WorkoutSetRecord timed(String id, String exercise, int position) =>
    WorkoutSetRecord(
      uuid: id,
      exerciseUuid: exercise,
      position: position,
      kind: WorkoutSetKind.warmup,
      status: WorkoutSetStatus.completed,
      durationSeconds: 45,
      completedAtUtc: start,
    );

/// A stretch as this build saves it (blank snapshot, warm-up sets), and a
/// bench press with one warm-up and one working set.
WorkoutSessionRecord session({required String? stretchDefinition}) =>
    WorkoutSessionRecord(
      uuid: 'wk',
      name: 'Workout wk',
      status: WorkoutStatus.completed,
      startedAtUtc: start,
      completedAtUtc: start.add(const Duration(minutes: 40)),
      originalOffsetMinutes: 0,
      revision: 1,
      exercises: [
        WorkoutExerciseRecord(
          uuid: 'stretch',
          sessionUuid: 'wk',
          definitionUuid: stretchDefinition,
          nameSnapshot: 'Hamstring stretch',
          muscleSnapshot: '',
          position: 0,
        ),
        const WorkoutExerciseRecord(
          uuid: 'bench',
          sessionUuid: 'wk',
          definitionUuid: 'builtin.v1.bench-press',
          nameSnapshot: 'Bench press',
          muscleSnapshot: 'Chest',
          position: 1,
        ),
      ],
      sets: [
        timed('st-0', 'stretch', 0),
        timed('st-1', 'stretch', 1),
        WorkoutSetRecord(
          uuid: 'b-0',
          exerciseUuid: 'bench',
          position: 0,
          kind: WorkoutSetKind.warmup,
          status: WorkoutSetStatus.completed,
          reps: 10,
          loadGrams: 40000,
          completedAtUtc: start,
        ),
        WorkoutSetRecord(
          uuid: 'b-1',
          exerciseUuid: 'bench',
          position: 1,
          kind: WorkoutSetKind.working,
          status: WorkoutSetStatus.completed,
          reps: 6,
          loadGrams: 60000,
          completedAtUtc: start,
        ),
      ],
    );

void main() {
  for (final definition in ['builtin.v1.hamstring-stretch', null]) {
    testWidgets('a stretch reads Set 1 and Set 2, '
        '${definition == null ? 'without' : 'with'} a definition', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 3000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            completedWorkoutHistoryProvider.overrideWith(
              (ref) async => WorkoutHistorySnapshot(
                sessions: [session(stretchDefinition: definition)],
              ),
            ),
          ],
          child: MaterialApp(
            theme: BeyondRepTheme.build(Brightness.light),
            home: const WorkoutHistoryDetailPage(sessionUuid: 'wk'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Set 1, 45 s'), findsOneWidget);
      expect(find.bySemanticsLabel('Set 2, 45 s'), findsOneWidget);
      // Only the bench press warm-up is labelled a warm-up.
      expect(find.text('Warm-up'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Warm-up, 10 reps')), findsOne);
      semantics.dispose();
    });
  }
}
