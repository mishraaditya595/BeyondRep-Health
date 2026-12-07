import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dark getters', () {
    final theme = BeyondRepTheme.build(Brightness.dark);
    expect(theme.cautionColor, BeyondRepPalette.amberDark);
    expect(theme.accentSoftColor, BeyondRepPalette.accentSoftDark);
    expect(theme.strongSpan, const TextStyle(fontWeight: FontWeight.w700));
  });

  test('light getters', () {
    final theme = BeyondRepTheme.build(Brightness.light);
    expect(theme.cautionColor, BeyondRepPalette.amberLight);
    expect(theme.accentSoftColor, BeyondRepPalette.accentSoftLight);
  });
}
