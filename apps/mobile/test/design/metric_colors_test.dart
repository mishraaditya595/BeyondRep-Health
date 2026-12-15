import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/contrast.dart';

void main() {
  seriesContrastTests();
  test('every metric colour passes 4.5:1 on its surfaces', () {
    final dark = BeyondRepTheme.build(Brightness.dark);
    final light = BeyondRepTheme.build(Brightness.light);
    const darkSurfaces = [
      Color(0xFF23211F),
      Color(0xFF171513),
      Color(0xFF2D2A27),
    ];
    const lightSurfaces = [
      Color(0xFFFFFFFF),
      Color(0xFFF5F0EA),
      Color(0xFFF4EEE7),
    ];
    for (final metric in NsMetric.values) {
      for (final s in darkSurfaces) {
        expect(
          contrast(dark.metricColor(metric), s),
          greaterThanOrEqualTo(4.5),
          reason: '$metric dark on $s',
        );
      }
      for (final s in lightSurfaces) {
        expect(
          contrast(light.metricColor(metric), s),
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
    expect(dark.metricColor(NsMetric.training), const Color(0xFFE49160));
    expect(light.metricColor(NsMetric.training), const Color(0xFFA05228));
    expect(dark.metricColor(NsMetric.activity), const Color(0xFF9BD27E));
    expect(light.metricColor(NsMetric.activity), const Color(0xFF3F7A22));
    expect(dark.metricColor(NsMetric.sleep), BeyondRepPalette.sleepDark);
    expect(light.metricColor(NsMetric.sleep), BeyondRepPalette.sleepLight);
  });

  test('trainingShade returns the copper ramp', () {
    final dark = BeyondRepTheme.build(Brightness.dark);
    final light = BeyondRepTheme.build(Brightness.light);
    expect(dark.trainingShade(NsTrainingShade.low), const Color(0xFF7A533C));
    expect(dark.trainingShade(NsTrainingShade.mid), const Color(0xFFA76E4C));
    expect(dark.trainingShade(NsTrainingShade.high), const Color(0xFFE49160));
    expect(light.trainingShade(NsTrainingShade.low), const Color(0xFFE9CDB8));
    expect(light.trainingShade(NsTrainingShade.mid), const Color(0xFFC98A63));
    expect(light.trainingShade(NsTrainingShade.high), const Color(0xFFA05228));
  });

  test('heart is not the destructive colour', () {
    final dark = BeyondRepTheme.build(Brightness.dark);
    expect(dark.metricColor(NsMetric.heart), isNot(BeyondRepPalette.redDark));
  });

  test('light canvas', () {
    expect(
      BeyondRepTheme.build(Brightness.light).scaffoldBackgroundColor,
      const Color(0xFFF5F0EA),
    );
  });

  test('fatigueColor follows brightness', () {
    final dark = BeyondRepTheme.build(Brightness.dark);
    final light = BeyondRepTheme.build(Brightness.light);
    expect(dark.fatigueColor(FatigueLevel.light), const Color(0xFFE8C8A0));
    expect(dark.fatigueColor(FatigueLevel.moderate), const Color(0xFFE49160));
    expect(dark.fatigueColor(FatigueLevel.heavy), const Color(0xFFDF5A42));
    expect(light.fatigueColor(FatigueLevel.light), const Color(0xFFE3BE8E));
    expect(light.fatigueColor(FatigueLevel.moderate), const Color(0xFFC0763F));
    expect(light.fatigueColor(FatigueLevel.heavy), const Color(0xFFA3361F));
  });

  test(
    'the three levels differ from each other and from the recovered fill',
    () {
      for (final brightness in Brightness.values) {
        final theme = BeyondRepTheme.build(brightness);
        final recovered = theme.colorScheme.onSurface.withValues(alpha: .2);
        final colours = [
          for (final level in FatigueLevel.values) theme.fatigueColor(level),
        ];
        expect({...colours}.length, 3, reason: '$brightness');
        expect(colours, isNot(contains(recovered)), reason: '$brightness');
      }
    },
  );
}

void seriesContrastTests() {
  test('every chart series colour passes 3:1 on card surfaces', () {
    for (final (theme, surfaces) in [
      (
        BeyondRepTheme.build(Brightness.dark),
        const [Color(0xFF23211F), Color(0xFF171513)],
      ),
      (
        BeyondRepTheme.build(Brightness.light),
        const [Color(0xFFFFFFFF), Color(0xFFF5F0EA)],
      ),
    ]) {
      for (var i = 0; i < 4; i++) {
        for (final s in surfaces) {
          expect(
            contrast(theme.seriesColor(i), s),
            greaterThanOrEqualTo(3.0),
            reason: 'series $i ${theme.brightness} on $s',
          );
        }
      }
    }
  });
}
