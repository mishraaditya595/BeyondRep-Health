import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'rest_alert_channel.dart';

/// Whether the rest timer buzzes 10 s before rest ends and when it ends.
/// On until the saved choice loads, so a slow read never silences the buzz.
class RestVibrationSetting extends Notifier<bool> {
  static const _key = 'rest_vibration_enabled';
  var _chosen = false;

  @override
  bool build() {
    unawaited(_load());
    return true;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getBool(_key);
      if (saved != null && ref.mounted && !_chosen) state = saved;
    } catch (_) {
      // A preferences failure keeps the default.
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _chosen = true;
    state = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, enabled);
    } catch (_) {
      // The choice still applies for this session.
    }
  }

  /// Opens the system page where exact alarms are allowed (Android).
  Future<void> openExactAlarmSettings() =>
      ref.read(restAlertChannelProvider).openExactAlarmSettings();
}

final restVibrationEnabledProvider =
    NotifierProvider<RestVibrationSetting, bool>(RestVibrationSetting.new);
