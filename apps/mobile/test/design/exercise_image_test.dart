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

  final dim = find.byKey(const Key('exercise-image-dim'));

  testWidgets(
    'a dark-theme thumbnail draws its frames through one dim filter',
    (tester) async {
      await tester.pumpWidget(
        host(
          const NsExerciseImage(exerciseId: 'builtin.v1.x'),
          frames: files,
          brightness: Brightness.dark,
        ),
      );
      await tester.pump();
      expect(dim, findsOneWidget);
      expect(
        tester.widget<ColorFiltered>(dim).colorFilter,
        ColorFilter.matrix(
          NsExerciseImage.dimMatrix(
            saturation: NsExerciseImage.darkSaturation,
            brightness: NsExerciseImage.darkBrightness,
          ),
        ),
      );
      expect(
        find.descendant(of: dim, matching: find.byType(Image)),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: dim, matching: find.byType(ColoredBox)),
        findsWidgets,
      );
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('a light-theme thumbnail is not dimmed', (tester) async {
    await tester.pumpWidget(
      host(const NsExerciseImage(exerciseId: 'builtin.v1.x'), frames: files),
    );
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2));
    expect(dim, findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the dark-theme hero picture is shown as is', (tester) async {
    await tester.pumpWidget(
      host(
        const SizedBox(
          width: 300,
          child: NsExerciseImage(exerciseId: 'builtin.v1.x', hero: true),
        ),
        frames: files,
        brightness: Brightness.dark,
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2));
    expect(dim, findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the dark-theme fallback tile is not dimmed', (tester) async {
    await tester.pumpWidget(
      host(
        const NsExerciseImage(exerciseId: 'builtin.v1.x'),
        brightness: Brightness.dark,
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('exercise-image-fallback')), findsOneWidget);
    expect(dim, findsNothing);
  });

  group('dimMatrix', () {
    List<double> apply(List<double> m, List<double> rgba) => [
      for (var row = 0; row < 4; row++)
        m[row * 5] * rgba[0] +
            m[row * 5 + 1] * rgba[1] +
            m[row * 5 + 2] * rgba[2] +
            m[row * 5 + 3] * rgba[3] +
            m[row * 5 + 4],
    ];

    final m = NsExerciseImage.dimMatrix(
      saturation: NsExerciseImage.darkSaturation,
      brightness: NsExerciseImage.darkBrightness,
    );

    test('is a 4x5 matrix that leaves alpha unchanged', () {
      expect(m, hasLength(20));
      expect(m.sublist(15), [0, 0, 0, 1, 0]);
    });

    test('makes mid-grey a darker grey', () {
      final out = apply(m, [128, 128, 128, 255]);
      for (var c = 0; c < 3; c++) {
        expect(out[c], closeTo(0.85 * 128, 1e-9));
      }
      expect(out[3], 255);
    });

    test('pulls pure red towards grey', () {
      final out = apply(m, [255, 0, 0, 255]);
      expect(out[0], closeTo(0.85 * (0.3 * 0.2126 + 0.7) * 255, 1e-9));
      // Green and blue take red's luminance share, not their own.
      expect(out[1], closeTo(0.85 * 0.3 * 0.2126 * 255, 1e-9));
      expect(out[2], closeTo(0.85 * 0.3 * 0.2126 * 255, 1e-9));
      expect(out[3], 255);
    });

    test('full saturation and brightness is the identity', () {
      expect(NsExerciseImage.dimMatrix(saturation: 1, brightness: 1), [
        1, 0, 0, 0, 0, //
        0, 1, 0, 0, 0, //
        0, 0, 1, 0, 0, //
        0, 0, 0, 1, 0, //
      ]);
    });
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
