import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final scale in [1.0, 2.0]) {
    for (final size in NsMetricSize.values) {
      testWidgets('widthOf equals the rendered width ($size, x$scale)', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(3000, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        late double measured;
        await tester.pumpWidget(
          MaterialApp(
            theme: BeyondRepTheme.build(Brightness.light),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: Builder(
                  builder: (context) {
                    measured = NsMetricValue.widthOf(
                      context,
                      '1,234.5',
                      unit: 'ml/kg/min',
                      size: size,
                    );
                    return NsMetricValue(
                      '1,234.5',
                      unit: 'ml/kg/min',
                      metric: NsMetric.heart,
                      size: size,
                    );
                  },
                ),
              ),
            ),
          ),
        );
        final rendered = tester.getSize(find.byType(NsMetricValue)).width;
        expect(measured, closeTo(rendered, 0.01));
      });
    }
  }
}
