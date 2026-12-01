import 'dart:math' as math;

import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final la = _luminance(a);
  final lb = _luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

void main() {
  test('every metric colour passes 4.5:1 on its surfaces', () {
    final dark = BeyondRepTheme.build(Brightness.dark);
    final light = BeyondRepTheme.build(Brightness.light);
    const darkSurfaces = [Color(0xFF171E24), Color(0xFF0B0F13)];
    const lightSurfaces = [
      Color(0xFFFFFFFF),
      Color(0xFFF2F4F2),
      Color(0xFFEAF0EA),
    ];
    for (final metric in NsMetric.values) {
      for (final s in darkSurfaces) {
        expect(
          _contrast(dark.metricColor(metric), s),
          greaterThanOrEqualTo(4.5),
          reason: '$metric dark on $s',
        );
      }
      for (final s in lightSurfaces) {
        expect(
          _contrast(light.metricColor(metric), s),
          greaterThanOrEqualTo(4.5),
          reason: '$metric light on $s',
        );
      }
    }
  });

  test('metricColor follows brightness', () {
    final dark = BeyondRepTheme.build(Brightness.dark);
    final light = BeyondRepTheme.build(Brightness.light);
    expect(dark.metricColor(NsMetric.time), const Color(0xFFFFD54A));
    expect(light.metricColor(NsMetric.time), const Color(0xFF8A6400));
    expect(dark.metricColor(NsMetric.sleep), BeyondRepPalette.sleepDark);
    expect(light.metricColor(NsMetric.sleep), BeyondRepPalette.sleepLight);
  });

  test('heart is not the destructive colour', () {
    final dark = BeyondRepTheme.build(Brightness.dark);
    expect(dark.metricColor(NsMetric.heart), isNot(BeyondRepPalette.redDark));
  });

  test('light canvas', () {
    expect(
      BeyondRepTheme.build(Brightness.light).scaffoldBackgroundColor,
      const Color(0xFFF2F4F2),
    );
  });
}
