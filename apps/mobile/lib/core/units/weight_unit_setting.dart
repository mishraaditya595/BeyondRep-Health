import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'load_units.dart';

/// Kilograms or pounds for every weight the app shows or asks for (ADR-0028).
/// A device preference: not synced, not account data. Kilograms until the
/// saved choice loads, so a slow read never shows a mixed screen for long.
class WeightUnitSetting extends Notifier<LoadUnit> {
  static const _key = 'weight_unit';
  var _chosen = false;

  @override
  LoadUnit build() {
    unawaited(_load());
    return LoadUnit.kg;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = loadUnitFromStorage(prefs.getString(_key) ?? '');
      if (saved != LoadUnit.unknown && ref.mounted && !_chosen) state = saved;
    } catch (_) {
      // A preferences failure keeps kilograms.
    }
  }

  Future<void> choose(LoadUnit unit) async {
    if (unit == LoadUnit.unknown) throw ArgumentError.value(unit, 'unit');
    _chosen = true;
    state = unit;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, unit.name);
    } catch (_) {
      // The choice still applies for this session.
    }
  }
}

final weightUnitProvider = NotifierProvider<WeightUnitSetting, LoadUnit>(
  WeightUnitSetting.new,
);
