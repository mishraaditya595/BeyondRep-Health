import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:beyondrep/features/train/rest_alerts/rest_alert_channel.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_vibration_setting.dart';

class _Channel extends RestAlertChannel {
  var opened = 0;
  @override
  Future<void> openExactAlarmSettings() async => opened++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('defaults to true', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(restVibrationEnabledProvider), isTrue);
    await settle();
    expect(container.read(restVibrationEnabledProvider), isTrue);
  });

  test('persists false and reloads false', () async {
    SharedPreferences.setMockInitialValues({});
    final first = ProviderContainer();
    addTearDown(first.dispose);
    await first.read(restVibrationEnabledProvider.notifier).setEnabled(false);
    expect(first.read(restVibrationEnabledProvider), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('rest_vibration_enabled'), isFalse);

    final second = ProviderContainer();
    addTearDown(second.dispose);
    expect(second.read(restVibrationEnabledProvider), isTrue);
    await settle();
    expect(second.read(restVibrationEnabledProvider), isFalse);
  });

  test(
    'a choice made before the saved value loads is not overwritten',
    () async {
      SharedPreferences.setMockInitialValues({'rest_vibration_enabled': true});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      // The load is in flight (waiting for the first microtask turn) when the
      // person flips the switch.
      container.read(restVibrationEnabledProvider);
      expect(prefs.getBool('rest_vibration_enabled'), isTrue);
      unawaited(
        container.read(restVibrationEnabledProvider.notifier).setEnabled(false),
      );
      await settle();
      await settle();
      expect(container.read(restVibrationEnabledProvider), isFalse);
    },
  );

  test('opening exact alarm settings goes through the channel', () async {
    SharedPreferences.setMockInitialValues({});
    final channel = _Channel();
    final container = ProviderContainer(
      overrides: [restAlertChannelProvider.overrideWithValue(channel)],
    );
    addTearDown(container.dispose);
    await container
        .read(restVibrationEnabledProvider.notifier)
        .openExactAlarmSettings();
    expect(channel.opened, 1);
  });
}
