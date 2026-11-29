import 'dart:async';

import 'package:beyondrep/features/workouts/data/location_feed.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

class _FakeGeolocator extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  LocationPermission afterRequest = LocationPermission.whileInUse;
  LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise;
  bool serviceEnabled = true;
  int requests = 0;
  int settingsOpened = 0;
  int locationSettingsOpened = 0;
  LocationSettings? captured;
  final positions = StreamController<Position>();

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    permission = afterRequest;
    return permission;
  }

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracy;

  @override
  Future<bool> openAppSettings() async {
    settingsOpened++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsOpened++;
    return true;
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    captured = locationSettings;
    return positions.stream;
  }
}

Position _position({
  double lat = 12.5,
  double lon = 77.5,
  double accuracy = 6.5,
  bool mocked = false,
  DateTime? at,
}) => Position(
  latitude: lat,
  longitude: lon,
  timestamp: at ?? DateTime.utc(2026, 11, 29, 6, 30),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  isMocked: mocked,
);

void main() {
  late _FakeGeolocator fake;
  late GeolocatorLocationAccess access;

  setUp(() {
    fake = _FakeGeolocator();
    GeolocatorPlatform.instance = fake;
    access = GeolocatorLocationAccess();
  });

  test('whileInUse with precise accuracy is granted', () async {
    expect(await access.check(), LocationAccessState.granted);
  });

  test('reduced accuracy is approximateOnly', () async {
    fake.accuracy = LocationAccuracyStatus.reduced;
    expect(await access.check(), LocationAccessState.approximateOnly);
  });

  test('denied, deniedForever and service off map one to one', () async {
    fake.permission = LocationPermission.denied;
    expect(await access.check(), LocationAccessState.denied);
    fake.permission = LocationPermission.deniedForever;
    expect(await access.check(), LocationAccessState.deniedForever);
    fake.permission = LocationPermission.whileInUse;
    fake.serviceEnabled = false;
    expect(await access.check(), LocationAccessState.serviceOff);
  });

  test('request asks once when denied and reports the answer', () async {
    fake.permission = LocationPermission.denied;
    fake.afterRequest = LocationPermission.whileInUse;
    expect(await access.request(), LocationAccessState.granted);
    expect(fake.requests, 1);
  });

  test('request never asks again after deniedForever', () async {
    fake.permission = LocationPermission.deniedForever;
    expect(await access.request(), LocationAccessState.deniedForever);
    expect(fake.requests, 0);
  });

  test(
    'openSettings opens location settings only when service is off',
    () async {
      await access.openSettings();
      expect(fake.settingsOpened, 1);
      fake.serviceEnabled = false;
      await access.openSettings();
      expect(fake.locationSettingsOpened, 1);
      expect(fake.settingsOpened, 1);
    },
  );

  test('positions become fixes with UTC ms and accuracy', () async {
    final feed = GeolocatorLocationFeed();
    final fixes = <Object>[];
    final sub = feed.fixes(ActivityKind.run).listen(fixes.add);
    final at = DateTime.utc(2026, 11, 29, 6, 31, 2);
    fake.positions.add(_position(lat: 12.25, lon: 77.75, accuracy: 4, at: at));
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(fixes, hasLength(1));
    final fix = fixes.single as dynamic;
    expect(fix.latitude, 12.25);
    expect(fix.longitude, 77.75);
    expect(fix.timeMs, at.millisecondsSinceEpoch);
    expect(fix.accuracyMeters, 4);
  });

  test('mocked positions are dropped', () async {
    final feed = GeolocatorLocationFeed();
    final fixes = <Object>[];
    final sub = feed.fixes(ActivityKind.walk).listen(fixes.add);
    fake.positions.add(_position(mocked: true));
    fake.positions.add(_position(lat: 1));
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(fixes, hasLength(1));
  });

  test('the feed passes the fitness Apple settings and the Android '
      'notification', () {
    final apple = locationSettingsFor(TargetPlatform.iOS) as AppleSettings;
    expect(apple.accuracy, LocationAccuracy.best);
    expect(apple.activityType, ActivityType.fitness);
    expect(apple.distanceFilter, 0);
    expect(apple.pauseLocationUpdatesAutomatically, isFalse);
    expect(apple.showBackgroundLocationIndicator, isTrue);
    expect(apple.allowBackgroundLocationUpdates, isTrue);

    final android =
        locationSettingsFor(TargetPlatform.android) as AndroidSettings;
    expect(android.accuracy, LocationAccuracy.best);
    expect(android.distanceFilter, 0);
    expect(android.intervalDuration, const Duration(seconds: 1));
    final note = android.foregroundNotificationConfig!;
    expect(note.notificationTitle, 'BeyondRep is recording your route');
    expect(
      note.notificationText,
      'Outdoor activity in progress. Your route stays on this phone.',
    );
    expect(note.setOngoing, isTrue);
    expect(note.enableWakeLock, isTrue);
  });

  test('the feed hands the platform settings to the position stream', () async {
    final feed = GeolocatorLocationFeed(platform: () => TargetPlatform.iOS);
    final sub = feed.fixes(ActivityKind.cycle).listen((_) {});
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(fake.captured, isA<AppleSettings>());
  });
}
