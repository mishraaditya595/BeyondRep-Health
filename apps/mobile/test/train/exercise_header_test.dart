import 'dart:io';

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/features/catalog/application/exercise_image_providers.dart';
import 'package:beyondrep/features/train/exercise_name_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

const _id = 'builtin.v1.parallel bar dip';
const _name = 'Parallel bar dip';

void main() {
  late GoRouter router;

  Future<void> mount(
    WidgetTester tester,
    ExerciseHeader header, {
    double width = 390,
    double textScale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 800);
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Padding(padding: const EdgeInsets.all(16), child: header),
          ),
        ),
        GoRoute(
          path: '/train/exercises/:id',
          builder: (_, state) => Scaffold(
            body: Text('exercise page ${state.pathParameters['id']}'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          exerciseImageFramesProvider.overrideWith(
            (ref, id) async => const <File>[],
          ),
        ],
        child: MaterialApp.router(
          theme: BeyondRepTheme.build(Brightness.light),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String location() =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  const opened = '/train/exercises/builtin.v1.parallel%20bar%20dip';

  testWidgets('the text block is centred on the picture', (tester) async {
    await mount(
      tester,
      const ExerciseHeader(
        name: _name,
        definitionUuid: _id,
        equipment: 'Bodyweight',
      ),
    );
    final picture = tester.getRect(find.byType(NsExerciseImage));
    expect(picture.size, const Size(52, 52));
    final name = tester.getRect(find.text(_name));
    final equipment = tester.getRect(find.text('Bodyweight'));
    final textCentre = (name.top + equipment.bottom) / 2;
    expect(textCentre, closeTo(picture.center.dy, 1));
    expect(equipment.bottom, lessThanOrEqualTo(picture.bottom));
    expect(name.left, greaterThan(picture.right));
  });

  testWidgets('the picture size can be set', (tester) async {
    await mount(
      tester,
      const ExerciseHeader(
        name: _name,
        definitionUuid: _id,
        equipment: 'Bodyweight',
        thumbnailSize: 44,
      ),
    );
    expect(tester.getSize(find.byType(NsExerciseImage)), const Size(44, 44));
  });

  testWidgets('the catch-all Other equipment is not shown', (tester) async {
    await mount(
      tester,
      const ExerciseHeader(
        name: _name,
        definitionUuid: _id,
        equipment: 'Bodyweight, Other',
      ),
    );
    expect(find.text('Bodyweight'), findsOneWidget);
    expect(find.textContaining('Other'), findsNothing);
  });

  testWidgets('no equipment means no second line', (tester) async {
    await mount(
      tester,
      const ExerciseHeader(name: _name, definitionUuid: _id, equipment: ''),
    );
    final texts = find.descendant(
      of: find.byType(ExerciseHeader),
      matching: find.byType(Text),
    );
    expect(texts, findsOneWidget);
    expect(find.text(_name), findsOneWidget);
  });

  for (final part in ['picture', 'name', 'equipment']) {
    testWidgets('tapping the $part opens the exercise page', (tester) async {
      await mount(
        tester,
        const ExerciseHeader(
          name: _name,
          definitionUuid: _id,
          equipment: 'Bodyweight',
        ),
      );
      final target = switch (part) {
        'picture' => find.byType(NsExerciseImage),
        'name' => find.text(_name),
        _ => find.text('Bodyweight'),
      };
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(location(), opened);
      expect(find.text('exercise page $_id'), findsOneWidget);
    });
  }

  testWidgets('picture and text are one labelled button of at least 48 dp', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await mount(
      tester,
      const ExerciseHeader(
        name: _name,
        definitionUuid: _id,
        equipment: 'Bodyweight, Other',
      ),
    );
    final label = find.bySemanticsLabel('Open $_name');
    expect(label, findsOneWidget);
    final node = tester.getSemantics(label);
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.value, 'Bodyweight');
    expect(find.bySemanticsLabel(_name), findsNothing);
    final target = find.ancestor(
      of: find.text(_name),
      matching: find.byType(InkWell),
    );
    expect(target, findsOneWidget);
    expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testWidgets('a short header is still a 48 dp tap target', (tester) async {
    await mount(
      tester,
      const ExerciseHeader(
        name: _name,
        definitionUuid: _id,
        equipment: '',
        thumbnailSize: 44,
      ),
    );
    final target = find.ancestor(
      of: find.text(_name),
      matching: find.byType(InkWell),
    );
    expect(target, findsOneWidget);
    expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
  });

  testWidgets('large text wraps in full on a narrow phone', (tester) async {
    const long = 'Dumbbell incline shoulder raise with pause';
    await mount(
      tester,
      const ExerciseHeader(
        name: long,
        definitionUuid: _id,
        equipment: 'Barbell, Bench, Plate',
        trailing: SizedBox(width: 48, height: 48),
      ),
      width: 320,
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.text(long), findsOneWidget);
    expect(find.text('Barbell, Bench, Plate'), findsOneWidget);
    final paragraphs = find.descendant(
      of: find.byType(ExerciseHeader),
      matching: find.byType(RichText),
    );
    expect(paragraphs, findsAtLeastNWidgets(2));
    for (final element in paragraphs.evaluate()) {
      final paragraph = element.renderObject! as RenderParagraph;
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: paragraph.text.toPlainText(),
      );
    }
  });

  testWidgets('without a definition nothing is a button or opens a page', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await mount(
      tester,
      const ExerciseHeader(
        name: _name,
        definitionUuid: null,
        equipment: 'Bodyweight',
      ),
    );
    expect(find.bySemanticsLabel('Open $_name'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ExerciseHeader),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel(_name), findsOneWidget);
    expect(find.bySemanticsLabel('Bodyweight'), findsOneWidget);
    for (final target in [
      find.byType(NsExerciseImage),
      find.text(_name),
      find.text('Bodyweight'),
    ]) {
      await tester.tap(target, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(location(), '/');
    }
    handle.dispose();
  });

  testWidgets('an empty definition is treated as none', (tester) async {
    await mount(
      tester,
      const ExerciseHeader(name: _name, definitionUuid: '', equipment: ''),
    );
    await tester.tap(find.text(_name));
    await tester.pumpAndSettle();
    expect(location(), '/');
  });

  testWidgets('the trailing widget is shown after the text', (tester) async {
    await mount(
      tester,
      const ExerciseHeader(
        name: _name,
        definitionUuid: _id,
        equipment: 'Bodyweight',
        trailing: SizedBox(key: ValueKey('trailing'), width: 48, height: 48),
      ),
    );
    final trailing = find.byKey(const ValueKey('trailing'));
    expect(trailing, findsOneWidget);
    expect(
      tester.getRect(trailing).left,
      greaterThanOrEqualTo(tester.getRect(find.text(_name)).right),
    );
  });
}
