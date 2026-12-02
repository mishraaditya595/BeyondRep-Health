import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/units/load_units.dart';
import 'package:beyondrep/features/health/domain/outside_workouts.dart';
import 'package:beyondrep/features/progress/training_day_sheet.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutSessionRecord _session(String name, DateTime start) =>
    WorkoutSessionRecord(
      uuid: 'u-$name',
      name: name,
      status: WorkoutStatus.completed,
      startedAtUtc: start,
      completedAtUtc: start.add(const Duration(minutes: 45)),
      originalOffsetMinutes: 0,
      revision: 1,
    );

void main() {
  testWidgets('lists rows by start and a row closes the sheet and opens it', (
    tester,
  ) async {
    String? opened;
    final late = _session('Late lift', DateTime(2026, 11, 20, 18).toUtc());
    final early = DateTime(2026, 11, 20, 7).toUtc();
    final run = OutsideWorkout(
      id: 'run-1',
      kind: OutsideWorkoutKind.running,
      start: early,
      end: early.add(const Duration(minutes: 30)),
      source: 'Synthetic app',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: BeyondRepTheme.build(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showTrainingDaySheet(
                context,
                date: DateTime.utc(2026, 11, 20),
                sessions: [late],
                outside: [run],
                unit: LoadUnit.kg,
                open: (route) => opened = route,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('20 Nov'), findsWidgets);
    expect(
      tester.getTopLeft(find.text('Running')).dy,
      lessThan(tester.getTopLeft(find.text('Late lift')).dy),
    );
    expect(find.text('From Synthetic app'), findsOneWidget);
    expect(find.text('7:00 AM'), findsOneWidget);
    expect(find.text('6:00 PM'), findsOneWidget);
    await tester.tap(find.text('Late lift'));
    await tester.pumpAndSettle();
    expect(opened, '/progress/workouts/u-Late lift');
    expect(find.text('Running'), findsNothing);
  });
}
