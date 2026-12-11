import 'dart:io';

import 'package:beyondrep/core/design/exercise_image.dart';
import 'package:beyondrep/features/catalog/application/exercise_image_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host(
  Widget child, {
  List<File> frames = const [],
  bool disableAnimations = false,
  double textScale = 1,
  Brightness brightness = Brightness.light,
}) {
  return ProviderScope(
    overrides: [
      exerciseImageFramesProvider.overrideWith((ref, id) async => frames),
    ],
    child: MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: MediaQuery(
        data: MediaQueryData(
          disableAnimations: disableAnimations,
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(body: Center(child: child)),
      ),
    ),
  );
}

void main() {
  final dir = Directory.systemTemp.createTempSync('nsimg');
  final files = [
    for (var i = 0; i < 2; i++)
      File('${dir.path}/$i.webp')..writeAsBytesSync([0]),
  ];
  tearDownAll(() => dir.deleteSync(recursive: true));

  testWidgets('no drawing shows the fallback tile at the requested size', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(const NsExerciseImage(exerciseId: 'builtin.v1.x', size: 52)),
    );
    await tester.pump();
    expect(find.byKey(const Key('exercise-image-fallback')), findsOneWidget);
    expect(tester.getSize(find.byType(NsExerciseImage)), const Size(52, 52));
  });

  testWidgets('a custom exercise without an id shows the fallback tile', (
    tester,
  ) async {
    await tester.pumpWidget(host(const NsExerciseImage(exerciseId: null)));
    await tester.pump();
    expect(find.byKey(const Key('exercise-image-fallback')), findsOneWidget);
  });

  testWidgets('two frames crossfade', (tester) async {
    await tester.pumpWidget(
      host(const NsExerciseImage(exerciseId: 'builtin.v1.x'), frames: files),
    );
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.byType(FadeTransition), findsWidgets);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('reduced motion shows only the first frame', (tester) async {
    await tester.pumpWidget(
      host(
        const NsExerciseImage(exerciseId: 'builtin.v1.x'),
        frames: files,
        disableAnimations: true,
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
  });

  testWidgets('hero fills the width at 3:2', (tester) async {
    await tester.pumpWidget(
      host(
        const SizedBox(
          width: 300,
          child: NsExerciseImage(exerciseId: 'builtin.v1.x', hero: true),
        ),
      ),
    );
    await tester.pump();
    expect(tester.getSize(find.byType(NsExerciseImage)), const Size(300, 200));
  });

  testWidgets('a label makes it an image for screen readers, else decorative', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const NsExerciseImage(
          exerciseId: 'builtin.v1.x',
          semanticLabel: 'Face Pull',
        ),
      ),
    );
    await tester.pump();
    expect(find.bySemanticsLabel('Face Pull'), findsOneWidget);
    await tester.pumpWidget(
      host(const NsExerciseImage(exerciseId: 'builtin.v1.x')),
    );
    await tester.pump();
    expect(find.bySemanticsLabel('Face Pull'), findsNothing);
  });

  testWidgets('dark theme and 200% text do not overflow', (tester) async {
    await tester.pumpWidget(
      host(
        const NsExerciseImage(exerciseId: 'builtin.v1.x'),
        brightness: Brightness.dark,
        textScale: 2,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
