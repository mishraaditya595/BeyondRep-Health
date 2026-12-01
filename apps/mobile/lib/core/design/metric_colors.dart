import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

/// The metric families that carry their own colour, so a number reads the
/// same on every screen.
enum NsMetric { training, time, distance, heart, energy, sleep, activity, body }

extension NsMetricColors on ThemeData {
  /// Foreground colour for [metric] in the current brightness.
  Color metricColor(NsMetric metric) {
    final dark = brightness == Brightness.dark;
    return switch (metric) {
      NsMetric.training =>
        dark ? BeyondRepPalette.trainingDark : BeyondRepPalette.trainingLight,
      NsMetric.time =>
        dark ? BeyondRepPalette.timeDark : BeyondRepPalette.timeLight,
      NsMetric.distance =>
        dark ? BeyondRepPalette.distanceDark : BeyondRepPalette.distanceLight,
      NsMetric.heart =>
        dark ? BeyondRepPalette.heartDark : BeyondRepPalette.heartLight,
      NsMetric.energy =>
        dark ? BeyondRepPalette.energyDark : BeyondRepPalette.energyLight,
      NsMetric.sleep =>
        dark ? BeyondRepPalette.sleepDark : BeyondRepPalette.sleepLight,
      NsMetric.activity =>
        dark ? BeyondRepPalette.activityDark : BeyondRepPalette.activityLight,
      NsMetric.body =>
        dark ? BeyondRepPalette.bodyDark : BeyondRepPalette.bodyLight,
    };
  }
}
