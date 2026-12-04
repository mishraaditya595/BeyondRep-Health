import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/features/widgets/data/widget_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('beyondrep/widgets');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;

  void mock(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, (call) {
      calls.add(call);
      return handler(call);
    });
  }

  setUp(() => calls = []);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('publish sends the json', () async {
    mock((_) async => null);
    final store = MethodChannelWidgetStore.forTesting();
    await store.publish('{"a":1}');
    expect(calls.single.method, 'publish');
    expect(calls.single.arguments, '{"a":1}');
  });

  test('notImplemented makes later publishes no-ops without calling the '
      'channel', () async {
    mock((_) async => throw MissingPluginException());
    final store = MethodChannelWidgetStore.forTesting();
    await store.publish('{}');
    await store.publish('{}');
    expect(calls, hasLength(1));
  });

  test(
    'clear still tries after publish was unsupported and never throws',
    () async {
      mock((_) async => throw MissingPluginException());
      final store = MethodChannelWidgetStore.forTesting();
      await store.publish('{}');
      await store.clear();
      await store.clear();
      expect(calls.map((c) => c.method), ['publish', 'clear', 'clear']);
    },
  );

  test('a missing plugin on clear does not stop publish', () async {
    mock((call) async {
      if (call.method == 'clear') throw MissingPluginException();
      return null;
    });
    final store = MethodChannelWidgetStore.forTesting();
    await store.clear();
    await store.publish('{}');
    expect(calls.map((c) => c.method), ['clear', 'publish']);
  });

  test('clear sends clear', () async {
    mock((_) async => null);
    await MethodChannelWidgetStore.forTesting().clear();
    expect(calls.single.method, 'clear');
  });

  test('a failed native publish is reported, a failed clear is not', () async {
    mock((_) async => throw PlatformException(code: 'x'));
    final store = MethodChannelWidgetStore.forTesting();
    await expectLater(store.publish('{}'), throwsA(isA<PlatformException>()));
    await store.clear();
    expect(calls, hasLength(2));
  });

  test('takeLaunchLink returns the link, null on failure', () async {
    mock((_) async => 'beyondrep://open/today');
    expect(
      await MethodChannelWidgetStore.forTesting().takeLaunchLink(),
      'beyondrep://open/today',
    );
    mock((_) async => throw PlatformException(code: 'x'));
    expect(
      await MethodChannelWidgetStore.forTesting().takeLaunchLink(),
      isNull,
    );
    mock((_) async => throw MissingPluginException());
    expect(
      await MethodChannelWidgetStore.forTesting().takeLaunchLink(),
      isNull,
    );
  });

  test('takeLaunchLink returns a link at most once per process but always '
      'drains native', () async {
    var native = 0;
    mock((call) async {
      native++;
      return 'beyondrep://open/health/sleep';
    });
    final store = MethodChannelWidgetStore.forTesting();
    expect(await store.takeLaunchLink(), 'beyondrep://open/health/sleep');
    expect(await store.takeLaunchLink(), isNull);
    expect(await store.takeLaunchLink(), isNull);
    expect(native, 3);
  });

  test('links stream emits native link calls', () async {
    final store = MethodChannelWidgetStore.forTesting();
    final seen = <String>[];
    final sub = store.links.listen(seen.add);
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        const MethodCall('link', 'beyondrep://open/today'),
      ),
      (_) {},
    );
    await Future<void>.delayed(Duration.zero);
    expect(seen, ['beyondrep://open/today']);
    await sub.cancel();
  });
}
