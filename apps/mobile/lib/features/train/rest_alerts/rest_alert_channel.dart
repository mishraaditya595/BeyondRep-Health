import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rest_alert_rule.dart';

/// Native bridge that schedules the rest timer buzzes while the app is
/// backgrounded. Every call swallows a missing or failing platform side.
class RestAlertChannel {
  const RestAlertChannel([
    this.channel = const MethodChannel('beyondrep/rest_alerts'),
  ]);
  final MethodChannel channel;

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<void> schedule(List<RestAlert> alerts) => _call<void>('schedule', [
    for (final alert in alerts)
      {'kind': alert.kind.name, 'at_ms': alert.atUtc.millisecondsSinceEpoch},
  ]);

  Future<void> cancelAll() => _call<void>('cancelAll');

  Future<bool> requestPermission() async =>
      await _call<bool>('requestPermission') == true;

  /// True where the platform has no such permission.
  Future<bool> exactAlarmsAllowed() async =>
      await _call<bool>('exactAlarmsAllowed') == true;

  Future<void> openExactAlarmSettings() =>
      _call<void>('openExactAlarmSettings');
}

final restAlertChannelProvider = Provider<RestAlertChannel>(
  (ref) => const RestAlertChannel(),
);

/// Refreshed by invalidating it when the account page resumes.
final exactAlarmsAllowedProvider = FutureProvider<bool>(
  (ref) => ref.watch(restAlertChannelProvider).exactAlarmsAllowed(),
);
