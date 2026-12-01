import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/core/design/layout.dart';

void main() {
  Future<double> measure(
    WidgetTester tester,
    double width,
    double bottom,
  ) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(bottom: bottom);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
    });
    late double value;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            value = navClearedBottomPadding(context);
            return const SizedBox();
          },
        ),
      ),
    );
    return value;
  }

  testWidgets('phone with a home indicator clears the tab bar', (t) async {
    expect(await measure(t, 390, 34), 130);
  });

  testWidgets('phone without an inset still clears the tab bar', (t) async {
    expect(await measure(t, 390, 0), 108);
  });

  testWidgets('rail layout only needs breathing room', (t) async {
    expect(await measure(t, 700, 20), 48);
  });
}
