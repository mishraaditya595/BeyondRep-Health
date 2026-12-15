import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

/// The metric families that carry their own colour, so a number reads the
/// same on every screen.
enum NsMetric { training, time, distance, heart, energy, sleep, activity, body }

/// Steps of the training copper ramp used by calendars and trend bars.
enum NsTrainingShade { low, mid, high }

/// How fatigued a muscle is, from its 0..1 recovery load (Light, Moderate,
/// Heavy). A recovered muscle has no level.
enum FatigueLevel {
  light('Light'),
  moderate('Moderate'),
  heavy('Heavy');

  const FatigueLevel(this.label);

  final String label;
}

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

  /// Colour of line [index] (0 to 3) when several lines share one chart:
  /// copper, sand, rose, taupe. Each passes 3:1 on the card surfaces.
  Color seriesColor(int index) {
    final dark = brightness == Brightness.dark;
    return switch (index % 4) {
      0 => metricColor(NsMetric.training),
      1 =>
        dark
            ? BeyondRepPalette.seriesSandDark
            : BeyondRepPalette.seriesSandLight,
      2 =>
        dark
            ? BeyondRepPalette.seriesRoseDark
            : BeyondRepPalette.seriesRoseLight,
      _ =>
        dark
            ? BeyondRepPalette.seriesTaupeDark
            : BeyondRepPalette.seriesTaupeLight,
    };
  }

  /// Copper ramp step for [shade] in the current brightness.
  Color trainingShade(NsTrainingShade shade) {
    final dark = brightness == Brightness.dark;
    return switch (shade) {
      NsTrainingShade.low =>
        dark
            ? BeyondRepPalette.trainingLowDark
            : BeyondRepPalette.trainingLowLight,
      NsTrainingShade.mid =>
        dark
            ? BeyondRepPalette.trainingMidDark
            : BeyondRepPalette.trainingMidLight,
      NsTrainingShade.high =>
        dark ? BeyondRepPalette.trainingDark : BeyondRepPalette.trainingLight,
    };
  }

  /// Flat fill of a muscle at fatigue [level] in the current brightness.
  Color fatigueColor(FatigueLevel level) {
    final dark = brightness == Brightness.dark;
    return switch (level) {
      FatigueLevel.light =>
        dark
            ? BeyondRepPalette.fatigueLightDark
            : BeyondRepPalette.fatigueLightLight,
      FatigueLevel.moderate =>
        dark
            ? BeyondRepPalette.fatigueModerateDark
            : BeyondRepPalette.fatigueModerateLight,
      FatigueLevel.heavy =>
        dark
            ? BeyondRepPalette.fatigueHeavyDark
            : BeyondRepPalette.fatigueHeavyLight,
    };
  }
}
