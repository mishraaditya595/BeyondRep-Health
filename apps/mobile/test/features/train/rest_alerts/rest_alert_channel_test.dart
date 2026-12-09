import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:beyondrep/features/train/rest_alerts/rest_alert_channel.dart';
import 'package:beyondrep/features/train/rest_alerts/rest_alert_rule.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('beyondrep/rest_alerts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  tearDown(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, null);
  });

  void mock(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return handler(call);
    });
  }

  test('schedule encodes kind and epoch milliseconds', () async {
    mock((_) async => null);
    final warning = DateTime.utc(2026, 12, 9, 12, 0, 50);
    final end = DateTime.utc(2026, 12, 9, 12, 1);
    await const RestAlertChannel().schedule([
      RestAlert(kind: RestAlertKind.warning, atUtc: warning),
      RestAlert(kind: RestAlertKind.end, atUtc: end),
    ]);
    expect(calls.single.method, 'schedule');
    expect(calls.single.arguments, [
      {'kind': 'warning', 'at_ms': warning.millisecondsSinceEpoch},
      {'kind': 'end', 'at_ms': end.millisecondsSinceEpoch},
    ]);
  });

  test('cancelAll and openExactAlarmSettings call the channel', () async {
    mock((_) async => null);
    await const RestAlertChannel().cancelAll();
    await const RestAlertChannel().openExactAlarmSettings();
    expect(calls.map((c) => c.method), ['cancelAll', 'openExactAlarmSettings']);
  });

  test('booleans come from the platform', () async {
    mock((_) async => true);
    expect(await const RestAlertChannel().requestPermission(), isTrue);
    expect(await const RestAlertChannel().exactAlarmsAllowed(), isTrue);
  });

  test('PlatformException yields false and no-ops', () async {
    mock((_) async => throw PlatformException(code: 'x'));
    const rest = RestAlertChannel();
    expect(await rest.requestPermission(), isFalse);
    expect(await rest.exactAlarmsAllowed(), isFalse);
    await rest.schedule(const []);
    await rest.cancelAll();
    await rest.openExactAlarmSettings();
  });

  test('missing plugin yields false and no-ops', () async {
    const rest = RestAlertChannel();
    expect(await rest.requestPermission(), isFalse);
    expect(await rest.exactAlarmsAllowed(), isFalse);
    await rest.cancelAll();
  });
}
