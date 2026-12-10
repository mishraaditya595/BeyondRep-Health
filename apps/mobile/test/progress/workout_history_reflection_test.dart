import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/inputs.dart';
import 'package:beyondrep/core/storage/objectbox_store_provider.dart';
import 'package:beyondrep/features/progress/data/objectbox_workout_history_repository.dart';
import 'package:beyondrep/features/progress/domain/workout_history_models.dart';
import 'package:beyondrep/features/progress/workout_history_detail_page.dart';
import 'package:beyondrep/features/sync/workout_upload_coordinator.dart';
import 'package:beyondrep/features/workouts/data/objectbox_workout_outbox.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const workout = '00000000-0000-4000-8000-000000002201';

class ImmediateHistory extends ObjectBoxWorkoutHistoryRepository {
  ImmediateHistory(super.store);
  @override
  Future<WorkoutHistorySnapshot> readCompletedAsync() async => readCompleted();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Store store;
  final time = DateTime.utc(2026, 10, 24, 9).millisecondsSinceEpoch;

  void seed({
    int feel = 0,
    String note = '',
    String? activityKind,
    int? effort,
    String origin = 'northstar_phone',
    bool tracked = true,
  }) {
    store.box<WorkoutSessionEntity>().put(
      WorkoutSessionEntity(
        uuid: workout,
        name: 'Back training',
        status: 'completed',
        origin: origin,
        revision: 1,
        startedAtMs: time,
        completedAtMs: time + 1800000,
        originalOffsetMinutes: 330,
        updatedAtMs: time,
        feel: feel,
        note: note,
        activityKind: activityKind,
        activityIndoor: activityKind == null ? null : true,
        activityEffort: effort,
      ),
    );
    if (tracked) {
      store.runInTransaction(TxMode.write, () {
        ObjectBoxWorkoutOutbox(store).enqueueCompletedInTransaction(workout);
      });
    }
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('beyondrep-reflect-ui-');
    store = Store(getObjectBoxModel(), directory: dir.path);
  });

  tearDown(() {
    store.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> mount(
    WidgetTester tester, {
    Map<String, WorkoutSyncFlag> flags = const {},
    Set<String> untracked = const {},
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size size = const Size(800, 1600),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          objectBoxStoreProvider.overrideWithValue(store),
          workoutHistoryRepositoryProvider.overrideWithValue(
            ImmediateHistory(store),
          ),
          workoutSyncFlagsProvider.overrideWithValue(flags),
          workoutUntrackedProvider.overrideWithValue(untracked),
          workoutUploadCoordinatorProvider.overrideWith(
            (ref) => throw StateError('No upload in widget test'),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const WorkoutHistoryDetailPage(sessionUuid: workout),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  WorkoutSessionEntity stored() =>
      store.box<WorkoutSessionEntity>().getAll().single;

  testWidgets('detail shows Felt 7/10 and the note', (tester) async {
    seed(feel: 7, note: 'Strong lifts');
    await mount(tester);
    expect(find.text('How it felt'), findsOneWidget);
    expect(find.text('Felt 7/10'), findsOneWidget);
    expect(find.text('Strong lifts'), findsOneWidget);
    expect(find.byTooltip('Edit how it felt'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Add how it felt'), findsNothing);
  });

  testWidgets('the pencil is a 48 dp button at the card top-right', (
    tester,
  ) async {
    seed(feel: 7);
    await mount(tester);
    final pencil = find.byTooltip('Edit how it felt');
    final size = tester.getSize(pencil);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
    final card = tester.getRect(
      find.ancestor(of: find.text('How it felt'), matching: find.byType(Card)),
    );
    expect(tester.getRect(pencil).right, greaterThan(card.right - 24));
    expect(tester.getRect(pencil).top, lessThan(card.top + 24));
  });

  testWidgets('empty shows Add how it felt and never 0', (tester) async {
    seed();
    await mount(tester);
    expect(find.text('Add how it felt'), findsOneWidget);
    expect(find.byTooltip('Edit how it felt'), findsNothing);
    expect(find.textContaining('Felt'), findsNothing);
    expect(find.textContaining('0/10'), findsNothing);
  });

  testWidgets('a note without a rating shows only the note', (tester) async {
    seed(note: 'Short on sleep');
    await mount(tester);
    expect(find.text('Short on sleep'), findsOneWidget);
    expect(find.textContaining('Felt'), findsNothing);
  });

  testWidgets('edit saves and shows the new values', (tester) async {
    seed(feel: 4, note: 'Tired');
    await mount(tester);
    await tester.tap(find.byTooltip('Edit how it felt'));
    await tester.pumpAndSettle();
    expect(find.text('How did it feel?'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '8'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Better  ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored().feel, 8);
    expect(stored().note, 'Better');
    expect(stored().revision, 2);
    expect(store.box<WorkoutSyncOutboxEntity>().count(), 2);
    expect(find.text('Felt 8/10'), findsOneWidget);
    expect(find.text('Better'), findsOneWidget);
  });

  testWidgets('tapping the chosen number clears the rating', (tester) async {
    seed(feel: 4);
    await mount(tester);
    await tester.tap(find.byTooltip('Edit how it felt'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '4'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored().feel, 0);
    expect(find.text('Add how it felt'), findsOneWidget);
  });

  testWidgets('conflict shows This workout changed. Check and save again.', (
    tester,
  ) async {
    seed(feel: 4);
    await mount(tester);
    await tester.tap(find.byTooltip('Edit how it felt'));
    await tester.pumpAndSettle();
    // The workout changes behind the open sheet (for example a restore).
    store.box<WorkoutSessionEntity>().put(
      stored()
        ..feel = 9
        ..revision = 2,
    );
    await tester.tap(find.widgetWithText(ChoiceChip, '8'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('This workout changed. Check and save again.'),
      findsOneWidget,
    );
    expect(stored().feel, 9);
    expect(stored().revision, 2);
    // The sheet reloaded: saving again now works on the new revision.
    await tester.tap(find.widgetWithText(ChoiceChip, '3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored().feel, 3);
    expect(stored().revision, 3);
  });

  testWidgets('edit disabled during conflict review', (tester) async {
    seed(feel: 4);
    await mount(tester, flags: {workout: WorkoutSyncFlag.needsReview});
    expect(find.text('Resolve the backup conflict first'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit how it felt'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('How did it feel?'), findsNothing);
  });

  testWidgets('edit disabled for an untracked workout', (tester) async {
    seed(feel: 4, tracked: false);
    await mount(tester, untracked: {workout});
    expect(
      find.text(
        'This older workout has no backup record, so it cannot be '
        'edited.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Edit how it felt'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('How did it feel?'), findsNothing);
  });

  testWidgets('an activity edits its effort and note', (tester) async {
    seed(activityKind: 'run', effort: 6, note: 'Windy');
    await mount(tester);
    expect(find.text('Windy'), findsOneWidget);
    expect(find.textContaining('Felt'), findsNothing);
    await tester.tap(find.byTooltip('Edit how it felt'));
    await tester.pumpAndSettle();
    expect(find.text('How hard was it?'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '8'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored().activityEffort, 8);
    expect(stored().feel, 0);
    expect(stored().note, 'Windy');
  });

  testWidgets('an activity effort without a note shows in the card', (
    tester,
  ) async {
    seed(activityKind: 'run', effort: 6);
    await mount(tester);
    expect(find.text('Effort 6/10'), findsOneWidget);
    expect(find.text('Add how it felt'), findsNothing);
  });

  testWidgets('the edit sheet groups the rating chips under a label', (
    tester,
  ) async {
    seed(feel: 4);
    await mount(tester);
    await tester.tap(find.byTooltip('Edit how it felt'));
    await tester.pumpAndSettle();
    final group = find.byWidgetPredicate(
      (w) => w is Semantics && w.properties.label == 'How did it feel?',
    );
    expect(
      find.descendant(of: group, matching: find.byType(NsChip)),
      findsNWidgets(10),
    );
  });

  testWidgets('a note that makes the backup too large says so', (tester) async {
    seed(feel: 4);
    String id(int n) =>
        '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
    // 900 sets in three exercises: past the 64 KiB backup limit.
    for (var e = 0; e < 3; e++) {
      store.box<WorkoutExerciseEntity>().put(
        WorkoutExerciseEntity(
          uuid: id(2300 + e),
          sessionUuid: workout,
          position: e,
          nameSnapshot: 'Seated row',
        ),
      );
      store.box<WorkoutSetEntity>().putMany([
        for (var i = 0; i < 300; i++)
          WorkoutSetEntity(
            uuid: id(10000 + e * 300 + i),
            exerciseUuid: id(2300 + e),
            position: i,
            kind: 'working',
            status: 'completed',
            reps: 8,
            loadGrams: 60000,
            completedAtMs: time + 60000,
            updatedAtMs: time + 60000,
          ),
      ]);
    }
    await mount(tester);
    await tester.tap(find.byTooltip('Edit how it felt'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'More');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('This note makes the workout too large to back up.'),
      findsOneWidget,
    );
    expect(stored().revision, 1);
    expect(stored().note, '');
  });

  testWidgets('an Apple Watch workout can be edited', (tester) async {
    seed(origin: 'beyondrep_watch');
    await mount(tester);
    await tester.tap(find.text('Add how it felt'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '6'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(stored().feel, 6);
    expect(find.text('Felt 6/10'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('sheet fits at 200% text in ${brightness.name}', (
      tester,
    ) async {
      seed(feel: 4, note: 'Tired');
      await mount(
        tester,
        brightness: brightness,
        textScale: 2,
        size: const Size(390, 800),
      );
      await tester.scrollUntilVisible(find.byTooltip('Edit how it felt'), 200);
      await tester.ensureVisible(find.byTooltip('Edit how it felt'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit how it felt'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Save'), findsOneWidget);
    });
  }

  testWidgets('wide detail pane shows the rating', (tester) async {
    seed(feel: 7, note: 'Strong lifts');
    await mount(tester, size: const Size(1200, 900));
    expect(find.text('Felt 7/10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
