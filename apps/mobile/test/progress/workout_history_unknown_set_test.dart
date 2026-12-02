import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a set of an unknown kind reads Unknown in muted text', (
    tester,
  ) async {
    final start = DateTime.utc(2026, 10, 22, 10);
    final session = WorkoutSessionRecord(
      uuid: 'wk',
      name: 'Workout wk',
      status: WorkoutStatus.completed,
      startedAtUtc: start,
      completedAtUtc: start.add(const Duration(minutes: 40)),
      originalOffsetMinutes: 0,
      revision: 1,
      sets: [
        WorkoutSetRecord(
          uuid: 'odd',
          exerciseUuid: 'e1',
          position: 1,
          kind: WorkoutSetKind.unknown,
          status: WorkoutSetStatus.completed,
          reps: 5,
          loadGrams: 40000,
        ),
      ],
      exercises: [
        WorkoutExerciseRecord(
          uuid: 'e1',
          sessionUuid: 'wk',
          definitionUuid: 'builtin.v1.bench-press',
          nameSnapshot: 'Bench press',
          muscleSnapshot: 'Chest',
          position: 0,
        ),
      ],
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 3000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => WorkoutHistorySnapshot(sessions: [session]),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const WorkoutHistoryDetailPage(sessionUuid: 'wk'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('?'), findsNothing);
    final rich = tester.widget<RichText>(
      find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == '2 Unknown',
      ),
    );
    TextSpan? unknown;
    rich.text.visitChildren((span) {
      if (span is TextSpan && span.text == ' Unknown') unknown = span;
      return true;
    });
    expect(unknown, isNotNull);
    expect(
      unknown!.style?.color,
      Theme.of(tester.element(find.byType(Scaffold).first)).mutedColor,
    );
  });
}
