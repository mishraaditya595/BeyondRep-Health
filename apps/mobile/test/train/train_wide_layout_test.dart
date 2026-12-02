import 'dart:io';

import 'package:beyondrep/objectbox.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'training_library_harness.dart';

const _wide = Size(1194, 834);

void main() {
  late Directory directory;
  late Store store;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('beyondrep-train-wide-');
    store = Store(getObjectBoxModel(), directory: directory.path);
  });

  tearDown(() {
    store.close();
    directory.deleteSync(recursive: true);
  });

  Future<void> openTrain(
    WidgetTester tester, {
    required bool program,
    Size size = _wide,
  }) async {
    if (program) seedLibraryProgram(store, 'prog.three');
    await pumpLibraryScreen(
      tester,
      store: store,
      directory: directory,
      location: '/train',
      size: size,
    );
  }

  testWidgets('wide Train puts workout cards side by side', (tester) async {
    await openTrain(tester, program: true);
    Offset cardTop(String name) => tester.getTopLeft(
      find.ancestor(of: find.text(name), matching: find.byType(Card)).first,
    );
    final first = cardTop('Synthetic push');
    final second = cardTop('Synthetic pull');
    expect(second.dy, closeTo(first.dy, 2));
    expect(second.dx, greaterThan(first.dx));
  });

  testWidgets('wide Train without a program keeps its card full width', (
    tester,
  ) async {
    await openTrain(tester, program: false);
    expect(find.text('Your program'), findsNothing);
    final card = find.ancestor(
      of: find.text('Start with a program'),
      matching: find.byType(Card),
    );
    expect(
      tester.getSize(card.first).width,
      tester.getSize(find.byType(ListView).first).width - 32,
    );
  });
}
