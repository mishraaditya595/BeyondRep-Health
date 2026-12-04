import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The platform side of home screen widgets (ADR-0024): the snapshot file and
/// the links a widget tap opens the app with.
abstract interface class WidgetStore {
  /// Writes the snapshot JSON. A no-op once the platform said notImplemented.
  Future<void> publish(String json);

  Future<void> clear();

  /// The link that opened the app: returned at most once per process, so a
  /// scene reconnect cannot replay it after a later sign-in. Every call still
  /// drains the native side.
  Future<String?> takeLaunchLink();

  /// Links delivered while the app runs, as the raw string received.
  Stream<String> get links;
}

class MethodChannelWidgetStore implements WidgetStore {
  MethodChannelWidgetStore._() {
    _channel.setMethodCallHandler((call) async {
      final arg = call.arguments;
      if (call.method == 'link' && arg is String) _links.add(arg);
      return null;
    });
  }

  /// The only instance in the app: a second one would take over the native
  /// link handler silently.
  static final MethodChannelWidgetStore shared = MethodChannelWidgetStore._();

  @visibleForTesting
  factory MethodChannelWidgetStore.forTesting() => MethodChannelWidgetStore._();

  static const _channel = MethodChannel('beyondrep/widgets');
  final _links = StreamController<String>.broadcast();
  bool _unsupported = false;
  bool _launchLinkTaken = false;

  @override
  Stream<String> get links => _links.stream;

  @override
  Future<void> publish(String json) => _send('publish', json);

  @override
  Future<void> clear() => _send('clear', null);

  Future<void> _send(String method, String? argument) async {
    if (_unsupported) return;
    try {
      await _channel.invokeMethod<void>(method, argument);
    } on MissingPluginException {
      _unsupported = true;
    } catch (error) {
      // Never log values; the type only.
      debugPrint('widget store $method failed: ${error.runtimeType}');
    }
  }

  @override
  Future<String?> takeLaunchLink() async {
    try {
      final link = await _channel.invokeMethod<String>('takeLaunchLink');
      if (_launchLinkTaken) return null;
      _launchLinkTaken = link != null;
      return link;
    } catch (error) {
      debugPrint('widget store takeLaunchLink failed: ${error.runtimeType}');
      return null;
    }
  }
}

final widgetStoreProvider = Provider<WidgetStore>(
  (ref) => MethodChannelWidgetStore.shared,
);
