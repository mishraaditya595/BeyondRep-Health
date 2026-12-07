import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/contrast.dart';

void main() {
  test('dark neutrals are warm', () {
    const neutrals = {
      'darkCanvas': BeyondRepPalette.darkCanvas,
      'darkSurface': BeyondRepPalette.darkSurface,
      'darkSoft': BeyondRepPalette.darkSoft,
      'darkBorder': BeyondRepPalette.darkBorder,
      'darkMuted': BeyondRepPalette.darkMuted,
      'navInactiveDark': BeyondRepPalette.navInactiveDark,
    };
    neutrals.forEach((name, c) {
      expect(c.r >= c.g && c.g >= c.b && c.r > c.b, isTrue, reason: name);
    });
  });

  test('on-accent text passes AA', () {
    for (final b in Brightness.values) {
      final scheme = BeyondRepTheme.build(b).colorScheme;
      expect(
        contrast(scheme.onPrimary, scheme.primary),
        greaterThanOrEqualTo(4.5),
        reason: '$b',
      );
    }
  });

  test('accent text on accent soft passes AA', () {
    expect(
      contrast(BeyondRepPalette.copper, BeyondRepPalette.accentSoftDark),
      greaterThanOrEqualTo(4.5),
    );
    expect(BeyondRepPalette.accentSoftDark, const Color(0xFF382C25));
    expect(
      contrast(
        BeyondRepPalette.accentTextLight,
        BeyondRepPalette.accentSoftLight,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(BeyondRepPalette.accentTextLight, const Color(0xFF8F4A24));
    expect(BeyondRepPalette.accentSoftLight, const Color(0xFFFAEBDF));
  });

  test('theme primary is copper', () {
    expect(
      BeyondRepTheme.build(Brightness.dark).colorScheme.primary,
      BeyondRepPalette.copper,
    );
    expect(
      BeyondRepTheme.build(Brightness.light).colorScheme.primary,
      const Color(0xFFA05228),
    );
  });
}
