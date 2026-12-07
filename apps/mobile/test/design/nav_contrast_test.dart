import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/contrast.dart';

Color _over(Color top, Color bottom) => Color.alphaBlend(top, bottom);

void main() {
  test('dark active nav text passes AA on its pill', () {
    // The bar is translucent; a card scrolling under it is the brighter case.
    final bar = _over(
      BeyondRepPalette.navBackgroundDark,
      BeyondRepPalette.darkSoft,
    );
    final pill = _over(
      BeyondRepPalette.copper.withValues(
        alpha: BeyondRepPalette.navActiveAlphaDark,
      ),
      bar,
    );
    expect(contrast(BeyondRepPalette.copper, pill), greaterThanOrEqualTo(4.5));
    expect(contrast(pill, bar), greaterThanOrEqualTo(1.15));
  });

  test('light active nav pill passes AA and is visible on the bar', () {
    final bar = _over(
      BeyondRepPalette.navBackgroundLight,
      BeyondRepPalette.lightCanvas,
    );
    expect(
      contrast(
        BeyondRepPalette.navActiveLight,
        BeyondRepPalette.navActiveBackgroundLight,
      ),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(BeyondRepPalette.navActiveBackgroundLight, bar),
      greaterThanOrEqualTo(1.15),
    );
  });
}
