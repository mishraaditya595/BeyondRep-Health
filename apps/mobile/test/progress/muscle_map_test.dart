import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/features/progress/muscle_map.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/muscle_recovery.dart';
import 'package:beyondrep/features/progress/workout_history_state.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';

final _now = DateTime.utc(2026, 11, 24, 12);

WorkoutSessionRecord _workout(
  String id,
  Duration ago,
  Map<String, WorkoutSetStatus> muscles, {
  WorkoutStatus status = WorkoutStatus.completed,
  WorkoutSetKind kind = WorkoutSetKind.working,
}) {
  final at = _now.subtract(ago);
  final groups = muscles.keys.toList();
  return WorkoutSessionRecord(
    uuid: id,
    name: id,
    status: status,
    startedAtUtc: at.subtract(const Duration(minutes: 40)),
    completedAtUtc: status == WorkoutStatus.completed ? at : null,
    originalOffsetMinutes: 0,
    revision: 1,
    exercises: [
      for (var i = 0; i < groups.length; i++)
        WorkoutExerciseRecord(
          uuid: '$id-e$i',
          sessionUuid: id,
          nameSnapshot: 'Exercise $i',
          muscleSnapshot: groups[i],
          position: i,
        ),
    ],
    // Ten hard sets of ten saturate a group, so loads equal the fade.
    sets: [
      for (var i = 0; i < groups.length; i++)
        for (var n = 0; n < 10; n++)
          WorkoutSetRecord(
            uuid: '$id-s$i-$n',
            exerciseUuid: '$id-e$i',
            position: n,
            kind: kind,
            status: muscles[groups[i]]!,
            reps: muscles[groups[i]] == WorkoutSetStatus.completed ? 10 : null,
            rpe: muscles[groups[i]] == WorkoutSetStatus.completed ? 8 : null,
            completedAtUtc: muscles[groups[i]] == WorkoutSetStatus.completed
                ? at
                : null,
          ),
    ],
  );
}

void main() {
  _workedColourTests();
  _dotTests();
  _newMuscleShapeTests();
  test('clamps loads and treats missing muscles as recovered', () {
    const recovery = MuscleRecovery({Muscle.abs: 4});
    expect(recovery.loadOf(Muscle.abs), 1);
    expect(recovery.loadOf(Muscle.calves), 0);
  });

  group('fromWorkouts', () {
    test('maps catalog muscle groups and fades over its window', () {
      final recovery = MuscleRecovery.fromWorkouts([
        _workout('legs', const Duration(hours: 18), {
          'Legs': WorkoutSetStatus.completed,
        }),
        _workout('chest', const Duration(hours: 54), {
          ' chest ': WorkoutSetStatus.completed,
        }),
      ], _now);
      for (final m in [
        Muscle.quads,
        Muscle.hamstrings,
        Muscle.glutes,
        Muscle.calves,
      ]) {
        expect(recovery.loadOf(m), closeTo(.75, .001));
      }
      expect(recovery.loadOf(Muscle.chest), closeTo(.25, .001));
      expect(recovery.loadOf(Muscle.lats), 0);
      // The card names what was logged, not individual muscles.
      expect(recovery.groups.keys, unorderedEquals(['Legs', 'Chest']));
      expect(recovery.groups['Legs'], closeTo(.75, .001));
    });

    test('adds up a muscle trained twice, capped at 1', () {
      final recovery = MuscleRecovery.fromWorkouts([
        _workout('old', const Duration(hours: 60), {
          'Back': WorkoutSetStatus.completed,
        }),
        _workout('new', const Duration(hours: 6), {
          'Back': WorkoutSetStatus.completed,
        }),
      ], _now);
      expect(recovery.loadOf(Muscle.lats), 1);
    });

    test('ignores old, unfinished, skipped and warm-up work', () {
      final recovery = MuscleRecovery.fromWorkouts([
        _workout('old', const Duration(hours: 73), {
          'Arms': WorkoutSetStatus.completed,
        }),
        _workout('paused', const Duration(hours: 1), {
          'Core': WorkoutSetStatus.completed,
        }, status: WorkoutStatus.paused),
        _workout('skipped', const Duration(hours: 1), {
          'Shoulders': WorkoutSetStatus.skipped,
        }),
        _workout('warmup', const Duration(hours: 1), {
          'Chest': WorkoutSetStatus.completed,
        }, kind: WorkoutSetKind.warmup),
      ], _now);
      expect(recovery.load, isEmpty);
      expect(recovery.groups, isEmpty);
    });

    test('names a custom group it cannot draw instead of saying none', () {
      final recovery = MuscleRecovery.fromWorkouts([
        _workout('custom', const Duration(hours: 1), {
          'Full body': WorkoutSetStatus.completed,
          '  ': WorkoutSetStatus.completed,
        }),
      ], _now);
      expect(recovery.load, isEmpty);
      expect(recovery.groups.keys, ['Full body']);
    });

    test('accepts a custom group named after a drawn muscle', () {
      final recovery = MuscleRecovery.fromWorkouts([
        _workout('g', Duration.zero, {'Glutes': WorkoutSetStatus.completed}),
      ], _now);
      expect(recovery.load, {Muscle.glutes: 1.0});
      expect(recovery.groups, {'Glutes': 1.0});
    });
  });

  testWidgets('card draws front and back figures from workouts', (
    tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    expect(find.text('Muscle recovery'), findsOneWidget);
    expect(find.text('Muscle Recovery'), findsNothing);
    expect(find.text('Sample data'), findsNothing);
    expect(find.byType(MuscleMap), findsNWidgets(2));
    expect(find.textContaining('48 to 72 hours'), findsOneWidget);
  });

  testWidgets('after an RDL day the hamstrings are worked and quads are not', (
    tester,
  ) async {
    final at = _now;
    final rdl = WorkoutSessionRecord(
      uuid: 'rdl',
      name: 'RDL',
      status: WorkoutStatus.completed,
      startedAtUtc: at.subtract(const Duration(minutes: 40)),
      completedAtUtc: at,
      originalOffsetMinutes: 0,
      revision: 1,
      exercises: const [
        WorkoutExerciseRecord(
          uuid: 'e',
          sessionUuid: 'rdl',
          nameSnapshot: 'Romanian deadlift',
          muscleSnapshot: 'Legs',
          position: 0,
          primaryMusclesSnapshot: ['hamstrings', 'glutes'],
          secondaryMusclesSnapshot: ['lowerBack'],
        ),
      ],
      sets: [
        for (var i = 0; i < 10; i++)
          WorkoutSetRecord(
            uuid: 's$i',
            exerciseUuid: 'e',
            position: i,
            kind: WorkoutSetKind.working,
            status: WorkoutSetStatus.completed,
            reps: 10,
            rpe: 8,
            completedAtUtc: at,
          ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          completedWorkoutHistoryProvider.overrideWith(
            (ref) async => WorkoutHistorySnapshot(sessions: [rdl]),
          ),
          progressNowProvider.overrideWithValue(_now),
        ],
        child: const MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    await tester.pumpAndSettle();

    for (final map in tester.widgetList<MuscleMap>(find.byType(MuscleMap))) {
      expect(map.recovery.loadOf(Muscle.hamstrings), closeTo(1, .001));
      expect(map.recovery.loadOf(Muscle.glutes), closeTo(1, .001));
      expect(map.recovery.loadOf(Muscle.lowerBack), closeTo(.5, .001));
      expect(map.recovery.loadOf(Muscle.quads), 0);
    }
    expect(find.text('Heavy: Glutes, Hamstrings'), findsOneWidget);
    expect(find.text('Moderate: Lower back'), findsOneWidget);
  });

  testWidgets('figures are labelled front and back', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    expect(find.text('Front'), findsOneWidget);
    expect(find.text('Back'), findsOneWidget);
  });

  testWidgets('lists the recently trained muscle groups', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          muscleRecoveryProvider.overrideWithValue(
            const MuscleRecovery(
              {Muscle.lats: 1, Muscle.chest: .8, Muscle.abs: .2},
              groups: {'Core': .2, 'Back': 1, 'Chest': .8},
            ),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    // Grouped by level, heaviest first; anything inside the window is listed.
    expect(find.text('Heavy: Back, Chest'), findsOneWidget);
    expect(find.text('Light: Core'), findsOneWidget);
    expect(find.textContaining('Lats'), findsNothing);
  });

  testWidgets('says so when nothing was trained recently', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          muscleRecoveryProvider.overrideWithValue(const MuscleRecovery({})),
        ],
        child: const MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    expect(find.text('No muscle group trained recently'), findsOneWidget);
  });

  testWidgets('a group below the recovered threshold is not listed', (
    tester,
  ) async {
    Future<void> pump(double load) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          muscleRecoveryProvider.overrideWithValue(
            MuscleRecovery({Muscle.chest: load}, groups: {'Chest': load}),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    await pump(0.09);
    expect(find.text('No muscle group trained recently'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('Body map. No muscle group trained recently.'),
      ),
      findsOneWidget,
    );
    await pump(0.11);
    expect(find.text('Light: Chest'), findsOneWidget);
  });

  testWidgets('card legend wraps on a phone instead of overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    expect(find.text('Moderate'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card legend fills the card width on a phone', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(home: Scaffold(body: MuscleRecoveryCard())),
      ),
    );
    // The legend fills the card's width, so centring is relative to the card.
    final wrap = find.ancestor(
      of: find.text('Recovered'),
      matching: find.byType(Wrap),
    );
    expect(tester.getRect(wrap).center.dx, closeTo(195, 1));
    expect(tester.getSize(wrap).width, greaterThan(300));
  });
}

Widget _card(MuscleRecovery recovery, {ThemeData? theme}) => ProviderScope(
  overrides: [muscleRecoveryProvider.overrideWithValue(recovery)],
  child: MaterialApp(
    theme: theme,
    home: const Scaffold(body: MuscleRecoveryCard()),
  ),
);

const _levelled = MuscleRecovery(
  {Muscle.quads: .9, Muscle.glutes: .8, Muscle.chest: .5, Muscle.abs: .2},
  groups: {'Quads': .9, 'Glutes': .8, 'Chest': .5, 'Abs': .2, 'Neck': .15},
);

/// A `drawPoints` call painted in [colour].
bool Function(Symbol, List<dynamic>) _dotsOfColour(Color colour) =>
    (method, args) =>
        method == #drawPoints &&
        (args[2] as Paint).color.toARGB32() == colour.toARGB32();

void _workedColourTests() {
  for (final brightness in Brightness.values) {
    final theme = BeyondRepTheme.build(brightness);
    for (final (load, level) in [
      (.2, FatigueLevel.light),
      (.5, FatigueLevel.moderate),
      (.9, FatigueLevel.heavy),
    ]) {
      testWidgets(
        'muscles take their level colour ($brightness, ${level.name})',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: Scaffold(
                body: MuscleMap(
                  side: BodySide.front,
                  recovery: MuscleRecovery({Muscle.shoulders: load}),
                ),
              ),
            ),
          );
          expect(
            find.descendant(
              of: find.byType(MuscleMap),
              matching: find.byType(CustomPaint),
            ),
            // The bare-body dots, then the worked shoulder's dots.
            paints
              ..something(
                _dotsOfColour(
                  theme.colorScheme.onSurface.withValues(alpha: .14),
                ),
              )
              ..something(_dotsOfColour(theme.fatigueColor(level))),
          );
        },
      );
    }

    testWidgets(
      'legend lists Recovered, Light, Moderate and Heavy with their swatches ($brightness)',
      (tester) async {
        await tester.pumpWidget(_card(const MuscleRecovery({}), theme: theme));
        final expected = {
          'Recovered': theme.colorScheme.onSurface.withValues(alpha: .2),
          for (final level in FatigueLevel.values)
            level.label: theme.fatigueColor(level),
        };
        for (final entry in expected.entries) {
          final swatch = tester.widget<Container>(
            find.descendant(
              of: find
                  .ancestor(
                    of: find.text(entry.key),
                    matching: find.byType(Row),
                  )
                  .first,
              matching: find.byType(Container),
            ),
          );
          expect(
            (swatch.decoration! as BoxDecoration).color,
            entry.value,
            reason: entry.key,
          );
        }
        expect(find.text('Recently trained'), findsNothing);
      },
    );
  }

  testWidgets('groups the list by level, heaviest first', (tester) async {
    await tester.pumpWidget(_card(_levelled));
    expect(find.text('Heavy: Quads, Glutes'), findsOneWidget);
    expect(find.text('Moderate: Chest'), findsOneWidget);
    expect(find.text('Light: Abs, Neck'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Heavy: Quads, Glutes')).dy,
      lessThan(tester.getTopLeft(find.text('Moderate: Chest')).dy),
    );
    expect(
      tester.getTopLeft(find.text('Moderate: Chest')).dy,
      lessThan(tester.getTopLeft(find.text('Light: Abs, Neck')).dy),
    );
  });

  testWidgets('a level with no muscles has no line; ties go by name', (
    tester,
  ) async {
    await tester.pumpWidget(
      _card(const MuscleRecovery({}, groups: {'Hamstrings': 1, 'Glutes': 1})),
    );
    expect(find.text('Heavy: Glutes, Hamstrings'), findsOneWidget);
    expect(find.textContaining('Moderate:'), findsNothing);
    expect(find.textContaining('Light:'), findsNothing);
  });

  testWidgets('a load on a cut point takes the higher level', (tester) async {
    await tester.pumpWidget(
      _card(const MuscleRecovery({}, groups: {'Chest': .4, 'Abs': .7})),
    );
    expect(find.text('Heavy: Abs'), findsOneWidget);
    expect(find.text('Moderate: Chest'), findsOneWidget);
  });

  testWidgets('names levels for screen readers', (tester) async {
    await tester.pumpWidget(_card(_levelled));
    expect(
      // The card's own title is merged into the same node.
      find.bySemanticsLabel(
        RegExp(
          RegExp.escape(
            'Body map. Heavy fatigue: Quads, Glutes. Moderate fatigue: '
            'Chest. Light fatigue: Abs, Neck.',
          ),
        ),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(_card(const MuscleRecovery({})));
    expect(
      find.bySemanticsLabel(
        RegExp('Body map. No muscle group trained recently.'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('legend and three level lines wrap at 2x text on 320 dp', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [muscleRecoveryProvider.overrideWithValue(_levelled)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: MuscleRecoveryCard()),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    for (final label in ['Recovered', 'Light', 'Moderate', 'Heavy']) {
      expect(find.text(label), findsOneWidget);
    }
  });
}

const _newMuscles = {Muscle.adductors, Muscle.hipFlexors, Muscle.neck};

void _newMuscleShapeTests() {
  group('new muscle shapes', () {
    final sides = {
      BodySide.front: {Muscle.adductors, Muscle.hipFlexors, Muscle.neck},
      BodySide.back: {Muscle.neck},
    };
    for (final entry in sides.entries) {
      for (final muscle in entry.value) {
        test('${muscle.name} is drawn on the ${entry.key.name} figure inside '
            'the 100 x 215 space', () {
          final paths = bodyShapes(entry.key)[muscle];
          expect(paths, isNotNull);
          expect(paths, isNotEmpty);
          for (final path in paths!) {
            final box = path.getBounds();
            expect(box.isEmpty, isFalse);
            expect(box.width, greaterThan(2));
            expect(box.height, greaterThan(2));
            expect(box.left, greaterThanOrEqualTo(0));
            expect(box.top, greaterThanOrEqualTo(0));
            // Shapes describe the left half; the painter mirrors them.
            expect(box.right, lessThanOrEqualTo(50));
            expect(box.bottom, lessThanOrEqualTo(215));
          }
        });
      }
    }

    test('adductors and hip flexors are front only, neck is on both', () {
      expect(bodyShapes(BodySide.back).keys, isNot(contains(Muscle.adductors)));
      expect(
        bodyShapes(BodySide.back).keys,
        isNot(contains(Muscle.hipFlexors)),
      );
      expect(bodyShapes(BodySide.back).keys, contains(Muscle.neck));
    });

    for (final side in BodySide.values) {
      test(
        'no new shape overlaps another muscle on the ${side.name} figure',
        () {
          final shapes = bodyShapes(side);
          // The figure is symmetric, so the left half is enough.
          for (final muscle in _newMuscles.where(shapes.containsKey)) {
            final mine = shapes[muscle]!;
            final box = mine
                .map((p) => p.getBounds())
                .reduce((a, b) => a.expandToInclude(b));
            for (var x = box.left; x <= box.right; x += .25) {
              for (var y = box.top; y <= box.bottom; y += .25) {
                final at = Offset(x, y);
                if (!mine.any((p) => p.contains(at))) continue;
                for (final other in shapes.keys.where((m) => m != muscle)) {
                  expect(
                    shapes[other]!.any((p) => p.contains(at)),
                    isFalse,
                    reason: '${muscle.name} overlaps ${other.name} at $x, $y',
                  );
                }
              }
            }
          }
        },
      );
    }
  });

  testWidgets('the card announces the new muscles by name', (tester) async {
    await tester.pumpWidget(
      _card(
        const MuscleRecovery(
          {Muscle.adductors: .9, Muscle.neck: .5, Muscle.hipFlexors: .2},
          groups: {'Adductors': .9, 'Neck': .5, 'Hip flexors': .2},
        ),
      ),
    );
    expect(
      find.bySemanticsLabel(
        RegExp(
          RegExp.escape(
            'Body map. Heavy fatigue: Adductors. Moderate fatigue: Neck. '
            'Light fatigue: Hip flexors.',
          ),
        ),
      ),
      findsOneWidget,
    );
    expect(find.text('Heavy: Adductors'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('a worked new muscle takes its level colour ($brightness)', (
      tester,
    ) async {
      final theme = BeyondRepTheme.build(brightness);
      final scheme = theme.colorScheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: MuscleMap(
              side: BodySide.front,
              recovery: const MuscleRecovery({Muscle.neck: .9}),
            ),
          ),
        ),
      );
      final idle = scheme.onSurface.withValues(alpha: .28);
      final painted = find.descendant(
        of: find.byType(MuscleMap),
        matching: find.byType(CustomPaint),
      );
      // Bare-body dots, unworked muscles and the worked neck each get a batch.
      for (final colour in [
        scheme.onSurface.withValues(alpha: .14),
        idle,
        theme.fatigueColor(FatigueLevel.heavy),
      ]) {
        expect(painted, paints..something(_dotsOfColour(colour)));
      }
    });
  }
}

void _dotTests() {
  for (final side in BodySide.values) {
    for (final pitch in [2.0, 4.0]) {
      test(
        'every drawn muscle has dots on the ${side.name} figure at $pitch',
        () {
          final counts = muscleDotCounts(side, pitch);
          // The coarse lattice is for the tiny stats strip, where the neck
          // and hip flexors are smaller than one dot.
          for (final muscle in bodyShapes(side).keys) {
            if (pitch > 2 &&
                {Muscle.neck, Muscle.hipFlexors}.contains(muscle)) {
              continue;
            }
            expect(counts[muscle] ?? 0, greaterThan(0), reason: muscle.name);
          }
        },
      );

      test(
        'the ${side.name} figure mirrors: an even number of dots at $pitch',
        () {
          expect(totalDots(side, pitch) % 2, 0);
        },
      );
    }
  }

  test('where shapes overlap the later muscle keeps its dots, as drawn', () {
    // Biceps and triceps overlap the shoulder shapes' lower edge.
    expect(muscleDotCounts(BodySide.front)[Muscle.biceps]!, greaterThan(35));
    expect(muscleDotCounts(BodySide.back)[Muscle.triceps]!, greaterThan(35));
  });
}
