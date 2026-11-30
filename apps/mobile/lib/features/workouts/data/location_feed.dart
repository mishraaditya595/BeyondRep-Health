/// The only file that talks to the `geolocator` plugin: when-in-use location
/// access, a position feed for outdoor activities and the Android
/// notification permission. Positions are returned to the caller and never
/// stored, logged or sent anywhere from here (route data stays on the phone).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../domain/activity.dart';
import '../domain/route_tracking.dart';

enum LocationAccessState {
  granted,
  approximateOnly,
  denied,
  deniedForever,
  serviceOff,
}

abstract interface class LocationAccess {
  Future<LocationAccessState> check();

  /// Asks the system once; never asks again after [LocationAccessState.deniedForever].
  Future<LocationAccessState> request();

  /// Opens the app settings, or the location settings when the service is off.
  Future<void> openSettings();
}

abstract interface class LocationFeed {
  /// One subscription at a time. Cancelling stops the platform updates and,
  /// on Android, the foreground service.
  Stream<RouteFix> fixes(ActivityKind kind);
}

abstract interface class NotificationPermission {
  /// Android 13 and later only; a no-op elsewhere.
  Future<void> requestIfNeeded();
}

class GeolocatorLocationAccess implements LocationAccess {
  GeolocatorPlatform get _geo => GeolocatorPlatform.instance;

  @override
  Future<LocationAccessState> check() async {
    if (!await _geo.isLocationServiceEnabled()) {
      return LocationAccessState.serviceOff;
    }
    return _state(await _geo.checkPermission());
  }

  @override
  Future<LocationAccessState> request() async {
    if (!await _geo.isLocationServiceEnabled()) {
      return LocationAccessState.serviceOff;
    }
    var permission = await _geo.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.unableToDetermine) {
      permission = await _geo.requestPermission();
    }
    return _state(permission);
  }

  @override
  Future<void> openSettings() async {
    if (await _geo.isLocationServiceEnabled()) {
      await _geo.openAppSettings();
    } else {
      await _geo.openLocationSettings();
    }
  }

  Future<LocationAccessState> _state(LocationPermission permission) async {
    switch (permission) {
      case LocationPermission.denied:
      case LocationPermission.unableToDetermine:
        return LocationAccessState.denied;
      case LocationPermission.deniedForever:
        return LocationAccessState.deniedForever;
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        return await _geo.getLocationAccuracy() ==
                LocationAccuracyStatus.reduced
            ? LocationAccessState.approximateOnly
            : LocationAccessState.granted;
    }
  }
}

/// Position settings per platform: best accuracy every second, a fitness
/// activity type with the background indicator on iOS and an ongoing
/// foreground-service notification on Android.
LocationSettings locationSettingsFor(TargetPlatform platform) {
  switch (platform) {
    case TargetPlatform.android:
      return AndroidSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 0,
        intervalDuration: const Duration(seconds: 1),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'BeyondRep is recording your route',
          notificationText:
              'Outdoor activity in progress. Your route stays on this phone.',
          setOngoing: true,
          enableWakeLock: true,
        ),
      );
    case TargetPlatform.iOS:
      return AppleSettings(
        accuracy: LocationAccuracy.best,
        activityType: ActivityType.fitness,
        distanceFilter: 0,
        pauseLocationUpdatesAutomatically: false,
        showBackgroundLocationIndicator: true,
        allowBackgroundLocationUpdates: true,
      );
    default:
      return const LocationSettings(accuracy: LocationAccuracy.best);
  }
}

class GeolocatorLocationFeed implements LocationFeed {
  GeolocatorLocationFeed({TargetPlatform Function()? platform})
    : _platform = platform ?? (() => defaultTargetPlatform);

  final TargetPlatform Function() _platform;

  @override
  Stream<RouteFix> fixes(ActivityKind kind) => GeolocatorPlatform.instance
      .getPositionStream(locationSettings: locationSettingsFor(_platform()))
      .where((position) => !position.isMocked)
      .map(
        (position) => RouteFix(
          latitude: position.latitude,
          longitude: position.longitude,
          timeMs: position.timestamp.toUtc().millisecondsSinceEpoch,
          accuracyMeters: position.accuracy,
        ),
      );
}

const _notificationChannel = MethodChannel('beyondrep/notifications');

class ChannelNotificationPermission implements NotificationPermission {
  @override
  Future<void> requestIfNeeded() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _notificationChannel.invokeMethod<bool>('request');
    } on PlatformException {
      // The activity may be gone; the ongoing notice is a courtesy, not a gate.
    } on MissingPluginException {
      // No native handler (tests, other platforms).
    }
  }
}

final locationAccessProvider = Provider<LocationAccess>(
  (ref) => GeolocatorLocationAccess(),
);

final locationFeedProvider = Provider<LocationFeed>(
  (ref) => GeolocatorLocationFeed(),
);

final notificationPermissionProvider = Provider<NotificationPermission>(
  (ref) => ChannelNotificationPermission(),
);
