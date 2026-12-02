import 'dart:io';

import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/core/design/section.dart';
import 'package:beyondrep/features/catalog/domain/catalog_models.dart';
import 'package:beyondrep/features/catalog/domain/catalog_programs.dart';
import 'package:beyondrep/features/programs/domain/program_models.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:beyondrep/features/workouts/domain/workout_library_models.dart';
import 'package:beyondrep/features/catalog/domain/catalog_templates.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_repository.dart';
import 'package:beyondrep/features/programs/data/objectbox_program_restore_importer.dart';
import 'package:beyondrep/features/programs/data/program_sync_entities.dart';
import 'package:beyondrep/features/train/program_edit_page.dart';
import 'package:beyondrep/features/workouts/data/workout_entities.dart';
import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'program_test_support.dart';

Future<void> tapLow(WidgetTester tester, String text) async {
  await tester.scrollUntilVisible(
    find.text(text),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

class _FailsOnceAfterCommit extends ObjectBoxProgramRepository {
  _FailsOnceAfterCommit(super.store);
  final requests = <String>[];

  @override
  TrainingProgramRecord importProgram({
    required String requestUuid,
    required CatalogProgram program,
    required Map<String, List<TemplateRowInput>> templateRows,
    required Map<String, String> templateNames,
    Map<String, String> templateDescriptions = const {},
    required int release,
    required bool makeActive,
    required DateTime localToday,
  }) {
    requests.add(requestUuid);
    final result = super.importProgram(
      requestUuid: requestUuid,
      program: program,
      templateRows: templateRows,
      templateNames: templateNames,
      templateDescriptions: templateDescriptions,
      release: release,
      makeActive: makeActive,
      localToday: localToday,
    );
    if (requests.length == 1) throw StateError('lost after commit');
    return result;
  }
}

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-programs-ui-');
    store = Store(getObjectBoxModel(), directory: directory.path);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  /// Imports a synthetic program straight into the store.
  String seed(String id, {bool active = true}) {
    final snapshot = programsSnapshot();
    final program = browsablePrograms(snapshot).firstWhere((p) => p.id == id);
    final templates = {
      for (final t in program.workouts) t: programTemplate(snapshot, t)!,
    };
    return ObjectBoxProgramRepository(store)
        .importProgram(
          requestUuid: 'seed-${store.box<TrainingProgramEntity>().count()}',
          program: program,
          templateRows: {
            for (final e in templates.entries)
              e.key: templateRowInputs(e.value, snapshot),
          },
          templateNames: {
            for (final e in templates.entries) e.key: e.value.name,
          },
          release: 4,
          makeActive: active,
          localToday: DateTime(2026, 11, 25),
        )
        .uuid;
  }

  TrainingProgramEntity onlyProgram() =>
      store.box<TrainingProgramEntity>().getAll().single;

  Future<List<String>> open(
    WidgetTester tester,
    String initial, {
    Brightness brightness = Brightness.light,
    double textScale = 1,
    DateTime? now,
    DateTime Function()? clock,
    List<Override> overrides = const [],
  }) => pumpPrograms(
    tester,
    store: store,
    directory: directory,
    initial: initial,
    brightness: brightness,
    textScale: textScale,
    now: now,
    clock: clock,
    overrides: overrides,
  );

  group('programs list', () {
    testWidgets('lists programs with their summary and filters', (
      tester,
    ) async {
      await open(tester, '/train/programs');
      expect(find.text('Synthetic three-day'), findsOneWidget);
      expect(find.text('Synthetic six-day'), findsOneWidget);
      expect(
        find.textContaining('about 3 days a week · Beginner · about 40 min'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'six');
      await tester.pumpAndSettle();
      expect(find.text('Synthetic three-day'), findsNothing);
      expect(find.text('Synthetic six-day'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('Beginner'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic six-day'), findsNothing);
      expect(find.text('Synthetic three-day'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No matching programs.'), findsOneWidget);
    });

    group('filters', () {
      Future<void> pick(WidgetTester tester, List<String> labels) async {
        await tester.tap(find.byTooltip('Filters'));
        await tester.pumpAndSettle();
        for (final label in labels) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Show results'));
        await tester.pumpAndSettle();
      }

      testWidgets('goal, equipment and days per week narrow the list', (
        tester,
      ) async {
        await open(tester, '/train/programs');
        await pick(tester, ['Hypertrophy']);
        expect(find.text('Synthetic six-day'), findsOneWidget);
        expect(find.text('Synthetic three-day'), findsNothing);
        expect(find.text('Filters (1)'), findsOneWidget);
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(find.text('Synthetic three-day'), findsOneWidget);

        // Cable is only needed by the six-day program.
        await pick(tester, ['Barbell', 'Dumbbell']);
        expect(find.text('Synthetic three-day'), findsOneWidget);
        expect(find.text('Synthetic six-day'), findsNothing);
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();

        await pick(tester, ['6']);
        expect(find.text('Synthetic six-day'), findsOneWidget);
        expect(find.text('Synthetic three-day'), findsNothing);
      });

      testWidgets('days per week is single select and can be unselected', (
        tester,
      ) async {
        await open(tester, '/train/programs');
        await pick(tester, ['3', '6']);
        expect(find.text('Synthetic six-day'), findsOneWidget);
        expect(find.text('Synthetic three-day'), findsNothing);
        await pick(tester, ['6']);
        expect(find.text('Synthetic three-day'), findsOneWidget);
        expect(find.text('Synthetic six-day'), findsOneWidget);
      });

      testWidgets('no match says so', (tester) async {
        await open(tester, '/train/programs');
        await pick(tester, ['Hypertrophy', '3']);
        expect(find.text('Filters (2)'), findsOneWidget);
        expect(find.text('No matching programs.'), findsOneWidget);
      });

      for (final brightness in Brightness.values) {
        testWidgets('the sheet at text scale 2.0 (${brightness.name})', (
          tester,
        ) async {
          await open(
            tester,
            '/train/programs',
            textScale: 2,
            brightness: brightness,
          );
          await tester.tap(find.byTooltip('Filters'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.text('Show results'),
            100,
            scrollable: find
                .descendant(
                  of: find.byType(BottomSheet),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(tester.takeException(), isNull);
        });
      }
    });

    testWidgets('your programs are listed first and open', (tester) async {
      final uuid = seed('prog.three');
      await open(tester, '/train/programs');
      expect(find.text('Your programs'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      await tester.tap(find.text('Active'));
      await tester.pumpAndSettle();
      expect(find.byType(ProgramEditPage), findsOneWidget);
      expect(uuid, isNotEmpty);
    });

    testWidgets('Create program opens the builder and the intro says so', (
      tester,
    ) async {
      await open(tester, '/train/programs');
      expect(
        find.text(
          'Workouts in the order you do them. '
          'Add a ready-made one or create your own.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Create program'));
      await tester.pumpAndSettle();
      expect(find.text('CREATE'), findsOneWidget);
    });

    testWidgets('your own programs say so in the list', (tester) async {
      seed('prog.three');
      final snapshot = programsSnapshot();
      final template = snapshot.templates.firstWhere((t) => t.id == 'tpl.push');
      ObjectBoxProgramRepository(store).createProgram(
        requestUuid: 'custom-1',
        name: 'My own',
        description: '',
        workouts: [
          TemplateWorkoutSource(
            name: 'Mine',
            description: '',
            rows: templateRowInputs(template, snapshot),
            release: 4,
          ),
        ],
        makeActive: false,
        localToday: DateTime(2026, 11, 25),
      );
      await open(tester, '/train/programs');
      expect(find.text('Your own'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Not active'), findsNothing);
    });

    testWidgets('an active own program reads Active · your own', (
      tester,
    ) async {
      final snapshot = programsSnapshot();
      final template = snapshot.templates.firstWhere((t) => t.id == 'tpl.push');
      ObjectBoxProgramRepository(store).createProgram(
        requestUuid: 'custom-1',
        name: 'My own',
        description: '',
        workouts: [
          TemplateWorkoutSource(
            name: 'Mine',
            description: '',
            rows: templateRowInputs(template, snapshot),
            release: 4,
          ),
        ],
        makeActive: true,
        localToday: DateTime(2026, 11, 25),
      );
      await open(tester, '/train/programs');
      expect(find.text('Active · your own'), findsOneWidget);
    });

    testWidgets('an unavailable catalogue says so', (tester) async {
      await pumpPrograms(
        tester,
        store: store,
        directory: directory,
        initial: '/train/programs',
        state: unavailableCatalog(),
      );
      expect(find.text('Try again'), findsOneWidget);
    });
  });

  group('program detail', () {
    testWidgets('shows the workouts in order and expands one', (tester) async {
      await open(tester, '/train/programs/prog.three');
      expect(
        find.textContaining('1  Synthetic push · 2 exercises'),
        findsOneWidget,
      );
      expect(find.textContaining('2  Synthetic pull'), findsOneWidget);
      expect(find.textContaining('3  Synthetic hidden'), findsOneWidget);
      expect(
        find.textContaining('3 workouts · about 3 days a week'),
        findsOneWidget,
      );
      expect(find.textContaining('Rest'), findsNothing);
      expect(find.textContaining('Day '), findsNothing);
      expect(find.textContaining('4 × 6–8 reps'), findsNothing);
      await tester.ensureVisible(find.textContaining('1  Synthetic push'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('1  Synthetic push'));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 × 6–8 reps'), findsOneWidget);
      expect(find.textContaining('Rest 2 min 30 s'), findsOneWidget);
      expect(find.text('Pause at the bottom'), findsOneWidget);
      await tester.tap(find.textContaining('1  Synthetic push'));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 × 6–8 reps'), findsNothing);
    });

    testWidgets('the program name is a section heading', (tester) async {
      await open(tester, '/train/programs/prog.three');
      expect(
        find.widgetWithText(SectionHeading, 'Synthetic three-day'),
        findsOneWidget,
      );
    });

    testWidgets('the program builder has no ListTile', (tester) async {
      final uuid = seed('prog.three');
      await open(tester, '/train/programs/$uuid/edit');
      expect(find.byType(ProgramEditPage), findsOneWidget);
      expect(find.byType(ListTile), findsNothing);
      expect(find.byType(NsListRow), findsWidgets);
    });

    testWidgets('shows how to use the program, also at 200% text', (
      tester,
    ) async {
      await open(tester, '/train/programs/prog.three', textScale: 2);
      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.textContaining('How to use this program', findRichText: true),
        300,
        scrollable: scroll,
      );
      for (final text in [
        'Warm up',
        '2 reps in reserve',
        'Add load only',
        'Times are approximate',
      ]) {
        expect(find.textContaining(text, findRichText: true), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a program-only template is previewed', (tester) async {
      await open(tester, '/train/programs/prog.three');
      expect(find.textContaining('Synthetic hidden'), findsOneWidget);
    });

    testWidgets('a retired program is hidden and says it is no longer '
        'available', (tester) async {
      await open(tester, '/train/programs');
      expect(find.text('Synthetic retired program'), findsNothing);
      await open(tester, '/train/programs/prog.old');
      expect(find.text('This program is no longer available.'), findsOneWidget);
      expect(find.text('Add program'), findsNothing);
    });

    testWidgets('an unknown program is not available', (tester) async {
      await open(tester, '/train/programs/prog.nope');
      expect(find.text("This program isn't available."), findsOneWidget);
    });

    testWidgets('Add with no active program makes it active and opens it', (
      tester,
    ) async {
      await open(tester, '/train/programs/prog.three');
      await tester.tap(find.text('Add program'));
      await tester.pumpAndSettle();
      final program = onlyProgram();
      expect(program.isActive, isTrue);
      expect(store.box<WorkoutPlanEntity>().count(), 3);
      expect(find.byType(ProgramEditPage), findsOneWidget);
      expect(find.text('Added Synthetic three-day'), findsOneWidget);
      expect(find.text('Synthetic push'), findsOneWidget);
    });

    testWidgets('Add with another program active adds it inactive and says '
        'how to activate it', (tester) async {
      seed('prog.six');
      await open(tester, '/train/programs/prog.three');
      await tester.tap(find.text('Add program'));
      await tester.pumpAndSettle();
      final added = store.box<TrainingProgramEntity>().getAll().firstWhere(
        (p) => p.name == 'Synthetic three-day',
      );
      expect(added.isActive, isFalse);
      expect(
        find.text('Added Synthetic three-day. Make it active from the ⋯ menu.'),
        findsOneWidget,
      );
    });

    testWidgets('a double tap on Add gives one program', (tester) async {
      await open(tester, '/train/programs/prog.three');
      final add = find.text('Add program');
      await tester.tap(add);
      await tester.tap(add, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(store.box<TrainingProgramEntity>().count(), 1);
      expect(store.box<WorkoutPlanEntity>().count(), 3);
    });

    testWidgets('a retry after a failure reuses the request: one program', (
      tester,
    ) async {
      // The first add commits, then reports a failure (as if the app lost
      // the result). Tapping Add again must return that program, not make
      // a second one.
      final flaky = _FailsOnceAfterCommit(store);
      await pumpPrograms(
        tester,
        store: store,
        directory: directory,
        initial: '/train/programs/prog.three',
        programRepository: flaky,
      );
      await tester.tap(find.text('Add program'));
      await tester.pumpAndSettle();
      expect(
        find.text("Couldn't add this program. Try again."),
        findsOneWidget,
      );
      expect(store.box<TrainingProgramEntity>().count(), 1);
      await tester.tap(find.text('Add program'));
      await tester.pumpAndSettle();
      expect(store.box<TrainingProgramEntity>().count(), 1);
      expect(store.box<WorkoutPlanEntity>().count(), 3);
      expect(find.byType(ProgramEditPage), findsOneWidget);
      expect(flaky.requests.toSet(), hasLength(1));
      expect(flaky.requests, hasLength(2));
    });

    testWidgets('a second add later is numbered (2)', (tester) async {
      seed('prog.three');
      await open(tester, '/train/programs/prog.three');
      await tester.tap(find.text('Add program'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic three-day (2)'), findsOneWidget);
      expect(store.box<TrainingProgramEntity>().count(), 2);
      expect(
        store.box<TrainingProgramEntity>().getAll().where((p) => p.isActive),
        hasLength(1),
      );
    });
  });

  group('cloud notices', () {
    void notice(String kind, String name, {String detail = ''}) =>
        store.box<ProgramSyncNoticeEntity>().put(
          ProgramSyncNoticeEntity(
            programUuid: 'program-$kind',
            kind: kind,
            programName: name,
            detail: detail,
            createdAtMs: 1,
          ),
        );

    testWidgets('a deleted-elsewhere notice shows once and clears on OK', (
      tester,
    ) async {
      notice('deleted_elsewhere', 'Old split');
      await open(tester, '/train/programs');
      expect(
        find.text('Old split was deleted on another device.'),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('deleted on another device'), findsNothing);
      expect(store.box<ProgramSyncNoticeEntity>().count(), 0);
    });

    testWidgets('a kept-both notice names the program and clears on OK', (
      tester,
    ) async {
      notice('kept_both', 'Push pull', detail: 'Push pull (this phone)');
      await open(tester, '/train/programs');
      expect(
        find.text(
          'Push pull changed on another device. We kept both versions. '
          'Your copy is named Push pull (this phone).',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('We kept both versions'), findsNothing);
      expect(store.box<ProgramSyncNoticeEntity>().count(), 0);
    });

    testWidgets('no notice, no card', (tester) async {
      await open(tester, '/train/programs');
      expect(find.text('OK'), findsNothing);
    });

    testWidgets('an open program deleted on another device says so and goes '
        'back to Programs', (tester) async {
      final uuid = seed('prog.three');
      ObjectBoxProgramRestoreImporter(
        store,
        accountId: 'account-a',
      ).applyTombstone(uuid, serverRevision: 2, changeSeq: 3);
      await open(tester, '/train/programs/$uuid/edit');
      expect(
        find.text('This program was deleted on another device.'),
        findsOneWidget,
      );
      expect(find.text("This program isn't available."), findsNothing);
      await tester.tap(find.text('Back to programs'));
      await tester.pumpAndSettle();
      expect(find.text('Create program'), findsOneWidget);
    });

    testWidgets('a program that is just missing keeps the plain message', (
      tester,
    ) async {
      await open(tester, '/train/programs/no-such-program/edit');
      expect(find.text("This program isn't available."), findsOneWidget);
      expect(find.text('Back to programs'), findsNothing);
    });
  });

  group('train page', () {
    testWidgets('without a program Train offers Pick a program', (
      tester,
    ) async {
      await open(tester, '/train');
      expect(find.text('Start with a program'), findsOneWidget);
      expect(find.text('Your program'), findsNothing);
    });

    testWidgets('the active program lists its workouts with Next marked', (
      tester,
    ) async {
      seed('prog.three');
      await open(tester, '/train', now: DateTime(2026, 11, 25, 10));
      expect(find.text('Synthetic three-day'), findsOneWidget);
      expect(find.text('Synthetic push'), findsOneWidget);
      expect(find.text('Synthetic pull'), findsOneWidget);
      expect(find.text('Next'), findsOneWidget);
    });

    testWidgets('an archived first workout leaves the next one as Next', (
      tester,
    ) async {
      seed('prog.three');
      final plan = store.box<WorkoutPlanEntity>().getAll().firstWhere(
        (p) => p.name == 'Synthetic push',
      );
      plan.archivedAtMs = 1;
      store.box<WorkoutPlanEntity>().put(plan);
      await open(tester, '/train', now: DateTime(2026, 11, 25, 10));
      expect(find.text('Synthetic push'), findsNothing);
      final next = find.ancestor(
        of: find.text('Synthetic pull'),
        matching: find.byType(Card),
      );
      expect(
        find.descendant(of: next, matching: find.text('Next')),
        findsOneWidget,
      );
    });

    testWidgets('an empty routine asks to add a workout', (tester) async {
      ObjectBoxProgramRepository(store).createProgram(
        requestUuid: '33333333-3333-4333-8333-333333333333',
        name: 'Bare',
        description: '',
        workouts: const [],
        makeActive: true,
        localToday: DateTime(2026, 11, 25),
      );
      await open(tester, '/train');
      expect(find.text('Add a workout to Bare'), findsOneWidget);
      expect(find.byTooltip('Add a workout to Bare'), findsOneWidget);
      expect(find.byTooltip(RegExp('^Start ')), findsNothing);
    });

    testWidgets('Next is the one filled button on the page', (tester) async {
      seed('prog.three');
      await open(tester, '/train');
      expect(find.byType(FilledButton), findsOneWidget);
      final next = find.ancestor(
        of: find.text('Next'),
        matching: find.byType(Card),
      );
      expect(
        find.descendant(of: next, matching: find.byType(FilledButton)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: next, matching: find.byTooltip(RegExp('^Start '))),
        findsOneWidget,
      );
    });

    testWidgets('an inactive program shows the onboarding card', (
      tester,
    ) async {
      seed('prog.three', active: false);
      await open(tester, '/train');
      expect(find.text('Synthetic three-day'), findsNothing);
      expect(find.text('Start with a program'), findsOneWidget);
    });
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'text scale 2.0: six-day detail does not overflow (${brightness.name})',
      (tester) async {
        await open(
          tester,
          '/train/programs/prog.six',
          brightness: brightness,
          textScale: 2,
        );
        expect(tester.takeException(), isNull);
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.textContaining('4  Synthetic hidden'),
          200,
          scrollable: scrollable,
        );
        await tester.ensureVisible(find.textContaining('3  Synthetic seven'));
        await tester.pumpAndSettle();
        await tester.tap(find.textContaining('3  Synthetic seven'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
