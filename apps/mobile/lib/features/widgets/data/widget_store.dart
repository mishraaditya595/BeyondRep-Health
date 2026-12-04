import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The platform side of home screen widgets (ADR-0024): the snapshot file and
/// the links a widget tap opens the app with.
abstract interface class WidgetStore {
  /// Writes the snapshot JSON. A no-op once the platform said notImplemented;
  /// throws when the native write failed, so the caller can retry.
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
  Future<void> publish(String json) async {
    if (_unsupported) return;
    try {
      await _channel.invokeMethod<void>('publish', json);
    } on MissingPluginException {
      _unsupported = true;
    } catch (error) {
      // Never log values; the type only.
      debugPrint('widget store publish failed: ${error.runtimeType}');
      rethrow;
    }
  }

  /// Always tries: a clear must reach the platform even when publish is
  /// unsupported. Never throws.
  @override
  Future<void> clear() async {
    try {
      await _channel.invokeMethod<void>('clear');
    } on MissingPluginException {
      // No platform side.
    } catch (error) {
      debugPrint('widget store clear failed: ${error.runtimeType}');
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
