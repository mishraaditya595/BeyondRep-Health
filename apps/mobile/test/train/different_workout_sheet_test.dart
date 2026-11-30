import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/programs/application/program_providers.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:beyondrep/features/programs/domain/program_status.dart';
import 'package:beyondrep/features/train/different_workout_sheet.dart';
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

WorkoutPlanRecord _plan(String uuid, String name, int exercises) =>
    WorkoutPlanRecord(
      uuid: uuid,
      name: name,
      description: '',
      updatedAtMs: 1,
      exercises: [
        for (var i = 0; i < exercises; i++)
          PlanExerciseRecord(
            uuid: '$uuid-$i',
            exerciseUuid: 'ex-$i',
            position: i,
            targetSets: 3,
          ),
      ],
    );

/// A program starting Wednesday: day 0 Wed push, day 2 Fri pull, day 4 Sun
/// legs, plus "Arms" and "Abs" owned but on no day, and an archived "Old".
ProgramWeek _week({
  String? todayPlan = 'push',
  ProgramDayStatus status = ProgramDayStatus.today,
}) {
  final days = [
    const ProgramDayRecord(uuid: 'd0', dayIndex: 0, planUuid: 'push'),
    const ProgramDayRecord(uuid: 'd1', dayIndex: 1),
    const ProgramDayRecord(uuid: 'd2', dayIndex: 2, planUuid: 'pull'),
    const ProgramDayRecord(uuid: 'd3', dayIndex: 3),
    const ProgramDayRecord(uuid: 'd4', dayIndex: 4, planUuid: 'legs'),
    const ProgramDayRecord(uuid: 'd5', dayIndex: 5),
    const ProgramDayRecord(uuid: 'd6', dayIndex: 6),
  ];
  final program = TrainingProgramRecord(
    uuid: 'p',
    name: 'Synthetic',
    description: '',
    sourceId: 'custom',
    sourceRelease: 0,
    firstDayWeekday: 3,
    isActive: true,
    updatedAtMs: 1,
    days: days,
  );
  final today = DateTime(2026, 11, 25);
  final row = todayPlan == null
      ? (date: today, dayIndex: 0, day: days[1], status: status)
      : (date: today, dayIndex: 0, day: days[0], status: status);
  final plans = [
    _plan('push', 'Push', 4),
    _plan('pull', 'Pull', 1),
    _plan('legs', 'Legs', 5),
    _plan('arms', 'Arms', 2),
    _plan('abs', 'Abs', 3),
  ];
  return ProgramWeek(
    program: program,
    localToday: today,
    rows: [row],
    plans: {for (final p in plans) p.uuid: p},
    latestMissed: null,
    nextTraining: null,
  );
}

void main() {
  group('differentWorkoutChoices', () {
    test('lists the other workouts by first day, then name', () {
      expect(differentWorkoutChoices(_week()).map((p) => p.name), [
        'Pull',
        'Legs',
        'Abs',
        'Arms',
      ]);
    });

    test('ignores the order of the program days and the case of names', () {
      final week = _week();
      final shuffled = ProgramWeek(
        program: TrainingProgramRecord(
          uuid: 'p',
          name: 'Synthetic',
          description: '',
          sourceId: 'custom',
          sourceRelease: 0,
          firstDayWeekday: 3,
          isActive: true,
          updatedAtMs: 1,
          days: week.program.days.reversed.toList(),
        ),
        localToday: week.localToday,
        rows: week.rows,
        plans: {
          ...week.plans,
          'abs': _plan('abs', 'abs', 3),
          'arms': _plan('arms', 'Arms', 2),
        },
        latestMissed: null,
        nextTraining: null,
      );
      expect(differentWorkoutChoices(shuffled).map((p) => p.name), [
        'Pull',
        'Legs',
        'abs',
        'Arms',
      ]);
    });

    test('is empty on a rest day', () {
      expect(
        differentWorkoutChoices(
          _week(todayPlan: null, status: ProgramDayStatus.rest),
        ),
        isEmpty,
      );
    });

    test('is empty when today is done', () {
      expect(
        differentWorkoutChoices(_week(status: ProgramDayStatus.done)),
        isEmpty,
      );
    });

    test('leaves out archived workouts', () {
      final week = _week();
      final old = WorkoutPlanRecord(
        uuid: 'old',
        name: 'Old',
        description: '',
        updatedAtMs: 1,
        archivedAtMs: 5,
        exercises: const [],
      );
      final withOld = ProgramWeek(
        program: week.program,
        localToday: week.localToday,
        rows: week.rows,
        plans: {...week.plans, 'old': old},
        latestMissed: null,
        nextTraining: null,
      );
      expect(
        differentWorkoutChoices(withOld).map((p) => p.name),
        isNot(contains('Old')),
      );
    });
  });

  group('showDifferentWorkoutSheet', () {
    Future<List<String?>> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final picked = <String?>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => picked.add(
                  await showDifferentWorkoutSheet(context, week: _week()),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return picked;
    }

    testWidgets('shows the title, subtitle and one row per workout', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Do a different workout'), findsOneWidget);
      expect(
        find.text(
          "It counts as today's workout. Your schedule stays the same.",
        ),
        findsOneWidget,
      );
      expect(find.text('1 exercise · Friday'), findsOneWidget);
      expect(find.text('5 exercises · Sunday'), findsOneWidget);
      expect(find.text('3 exercises'), findsOneWidget);
      expect(find.text('2 exercises'), findsOneWidget);
    });

    testWidgets('tapping a row returns its UUID', (tester) async {
      final picked = await open(tester);
      await tester.tap(find.text('Legs'));
      await tester.pumpAndSettle();
      expect(picked, ['legs']);
    });
  });
}
