# Phone activity tracking, stage 2 (outdoor GPS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Outdoor walks, runs, rides and hikes started on the phone measure distance and pace with GPS, keep recording with the screen locked, survive process death, and keep the route only on the phone.

**Architecture:** A pure-Dart `RouteTracker` turns raw fixes into accepted points, distance (sum of point-to-point haversine, so loops count), auto-pause time and a rolling speed. An `OutdoorRouteRecorder` (Riverpod notifier) runs while an outdoor activity is in progress, feeds the tracker from a `LocationFeed` (geolocator), and checkpoints points and the tracker snapshot to two new phone-only ObjectBox entities every 15 s or 20 points. `finishActivity` reads the route header inside its transaction, so the saved GPS distance and moving time come from durable state, not the UI. The cloud payload, validator and restore feed do not change: stage 1 already accepts `indoor: false` and `distance_source: "gps"`.

**Tech Stack:** Flutter 3.47.7, Riverpod 3, ObjectBox 5.3.2 (codegen), `geolocator` 14.1.2 (new dependency, MIT), Kotlin (one small notification-permission handler), iOS Info.plist, Python `tool/` guard tests.

**Spec:** `docs/superpowers/specs/2026-11-29-phone-activity-tracking-design.md` (sections "Distance, pace and GPS handling (outdoor)", "Location permissions and platform work", "Data model and data ownership", "Stages" item 2). Stage 1 plan for patterns: `docs/superpowers/plans/2026-11-29-phone-activity-tracking-stage-1.md`.

## Global Constraints

- Route data never leaves the phone: no outbox entry, no upload, no JSON export, no restore, no Health write of the route, no telemetry, no logging of coordinates. Only the summary distance (and `distance_source: "gps"`) goes in the existing `activity` object.
- When-in-use location only. Never declare `ACCESS_BACKGROUND_LOCATION`, `NSLocationAlwaysUsageDescription` or `NSLocationAlwaysAndWhenInUseUsageDescription`.
- iOS: `NSLocationWhenInUseUsageDescription`, `UIBackgroundModes` contains `location`, updates with `allowBackgroundLocationUpdates: true`, `showBackgroundLocationIndicator: true`, `activityType: fitness`, `pauseLocationUpdatesAutomatically: false`.
- Android: `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`; geolocator's own `GeolocatorLocationService` (type `location`) with an ongoing notification, started only while the app is in the foreground.
- The iOS build sets `BYPASS_PERMISSION_LOCATION_ALWAYS=1` (geolocator_apple's Swift package define), so the binary never links `requestAlwaysAuthorization` and App Store Connect does not ask for an Always purpose string.
- Distance is the sum of distances between consecutive accepted fixes, never start-to-end. No distance is counted across a segment break (manual pause, app restart, re-anchor).
- Pace (walk, run, hike: min/km) and speed (cycle: km/h) use moving time. Moving time = elapsed − manual pauses − auto-pauses.
- Missing is never zero: no accepted fix means no distance (dash), not 0 km. A route under 1 m saves no distance.
- Payload bounds unchanged: distance 1 m to 1,000 km (`maxActivityDistanceMeters`), typed 0.01 to 1,000 km.
- Hike is outdoor only; swim is pool (indoor) only; sports keep indoor = true and no GPS.
- The Apple Watch live link stays gated for every activity (stage 4).
- Component kit only (`lib/core/design/`): `showNsSheet`, `showNsConfirm`, `NsChip`, `NsStatusLine`, `NsTextField`, no raw dialogs or sheets. No user-visible "plan" or "readiness" (wording guards).
- ObjectBox: new entities only, UIDs additive, commit `objectbox.g.dart` and `objectbox-model.json`, old-database migration test.
- Synthetic data only; test coordinates are generated, never a real recorded route.

## Review Focus

1. **App killed mid-run, then reopened:** distance so far is kept, no distance is drawn across the gap, recording restarts on its own when the session page or Train is open. Pinned by Task 4 `recorder restores after restart with a segment break`.
2. **Finish tapped while fixes keep arriving, or the finish sheet cancelled:** fixes after the tap never count; cancelling resumes recording without a straight-line jump. Pinned by Task 4 `hold drops fixes after the finish tap` and `release after cancel resumes without bridging`.
3. **Location turned off or permission revoked mid-run:** the stream errors, the screen shows "GPS unavailable", the clocks keep running, nothing crashes, and recording retries when the app comes back to the foreground. Pinned by Task 4 `feed error marks unavailable and retries on resume`.
4. **Approximate location only (iOS Precise off, Android coarse only):** every fix is ~1 km wide, so the person is told before starting and offered Settings or indoors, never a silent 0 km run. Pinned by Task 5 `approximate location offers settings or indoors`.
5. **Late checkpoint after finish or discard:** a timer flush racing a finish or discard must not write route points to a completed or discarded session or change its distance. Pinned by Task 2 `append is refused once the session is not in progress`.

---

## File Structure

- Create `lib/features/workouts/domain/route_tracking.dart`: `RouteFix`, `RoutePoint`, `RouteTuning`, `RouteTracker`, `RouteTrackerSnapshot`, `haversineMeters`. Pure Dart, no Flutter.
- Create `lib/features/workouts/data/activity_route_entities.dart`: `ActivityRouteEntity` (header), `ActivityRouteChunkEntity` (packed points).
- Create `lib/features/workouts/data/activity_route_store.dart`: `RoutePointCodec`, `ObjectBoxActivityRouteStore`, `deleteActivityRouteInTransaction`, `activityRouteStoreProvider`.
- Create `lib/features/workouts/data/location_feed.dart`: `LocationAccess`, `LocationAccessState`, `LocationFeed`, `GeolocatorLocationFeed`, `NotificationPermission`, providers.
- Create `lib/features/train/outdoor_route_recorder.dart`: `OutdoorLiveState`, `GpsSignal`, `OutdoorRouteRecorder`, `outdoorRecorderProvider`.
- Create `lib/features/train/outdoor_location_flow.dart`: `chooseOutdoorOrIndoor(...)` permission and explanation sheets.
- Modify `lib/features/workouts/data/objectbox_live_workout_engine.dart` (finishActivity, discardWorkout), `objectbox_workout_outbox.dart:299`, `lib/features/sync/objectbox_workout_restore_importer.dart:555,864`, `lib/features/train/start_activity.dart`, `lib/features/train/activity_session_body.dart`, `lib/features/workouts/domain/activity_format.dart`, `lib/features/workouts/domain/live_workout_engine.dart` (doc comment), `pubspec.yaml`/`pubspec.lock`, `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/.../MainActivity.kt`, `ios/Runner/Info.plist`, `codemagic.yaml` (`mobile-ios-testflight` vars), docs.
- Tests: `test/workouts/route_tracking_test.dart`, `test/workouts/route_track_fixtures.dart` (synthetic track generator), `test/workouts/objectbox_activity_route_test.dart`, `test/workouts/objectbox_route_migration_test.dart`, `test/workouts/location_feed_test.dart`, `test/train/outdoor_route_recorder_test.dart`, `test/train/outdoor_location_flow_test.dart`, extend `test/train/start_activity_test.dart` and `test/train/activity_session_widget_test.dart`, `tool/test_location_permissions.py`.

---

### Task 1: Route tracking domain (filter, distance, auto-pause, pace)

**Files:**
- Create: `apps/mobile/lib/features/workouts/domain/route_tracking.dart`
- Test: `apps/mobile/test/workouts/route_tracking_test.dart`, `apps/mobile/test/workouts/route_track_fixtures.dart`

**Interfaces:**
- Consumes: `ActivityKind` (`lib/features/workouts/domain/activity.dart`).
- Produces:
  - `double haversineMeters(double lat1, double lon1, double lat2, double lon2)` (earth radius 6371008.8 m).
  - `class RouteFix { const RouteFix({required double latitude, required double longitude, required int timeMs, required double accuracyMeters}); }` (`timeMs` is UTC epoch ms).
  - `class RoutePoint { final RouteFix fix; final bool startsSegment; }`.
  - `class RouteTuning { maxAccuracyMeters, maxSpeedMps, autoPauseBelowMps, autoPauseAfterMs, paceWindowMs; static RouteTuning forKind(ActivityKind kind); }`.
  - `class RouteTrackerSnapshot { final double distanceMeters; final int autoPausedMs; final RouteFix? lastAccepted; }`.
  - `enum RouteFixVerdict { accepted, inaccurate, jitter, implausible }`.
  - `class RouteTracker { RouteTracker(RouteTuning tuning, {RouteTrackerSnapshot? restored}); RouteFixVerdict add(RouteFix fix); List<RoutePoint> takeAccepted(); void breakSegment(); double get distanceMeters; bool get autoPaused; int autoPausedMsAt(int nowMs); double? currentSpeedMps(int nowMs); int? get lastFixAtMs; double? get lastAccuracyMeters; RouteTrackerSnapshot snapshot(); }`

Starting values (tune only if a synthetic test below cannot pass; record any change in ADR-0018):

| Kind | maxAccuracyMeters | maxSpeedMps | autoPauseBelowMps |
|---|---|---|---|
| walk, hike | 25 | 4 | 0.5 |
| run | 25 | 12 | 0.8 |
| cycle | 25 | 30 | 1.5 |

`autoPauseAfterMs = 10000`, `paceWindowMs = 30000` for all. `forKind` throws `ArgumentError` for swim and sports.

Algorithm (the part the signature does not determine):
- Reject `accuracyMeters > maxAccuracyMeters` or a non-increasing `timeMs` as `inaccurate`.
- First fix of a segment (no anchor, or after `breakSegment()` / restore): accept, `startsSegment: true`, no distance.
- Otherwise `d = haversine(anchor, fix)`. `d < max(2, 0.5 * max(anchor.accuracy, fix.accuracy))` → `jitter` (anchor kept, so slow walking loses nothing: the next accepted fix measures from the anchor). `d / dt > maxSpeedMps` → `implausible`. Else accepted, `distance += d`, anchor = fix.
- Re-anchor: 5 `implausible` fixes in a row that are each plausible relative to the previous one → start a new segment at the latest (a bad first anchor must not block a whole run).
- Auto-pause: keep the accurate fixes of the last `autoPauseAfterMs`. When they span ≥ `autoPauseAfterMs` and the displacement from the oldest to the newest divided by the span is `< autoPauseBelowMps`, enter auto-pause starting at the oldest fix's time. While auto-paused, add no distance; resume on the first fix at least `max(10, 2 * fix.accuracy)` from the anchor, adding that one distance, and add `resumeTime − pauseStart` to `autoPausedMs`. `autoPausedMsAt(now)` includes an open auto-pause.
- `currentSpeedMps(now)`: accepted distance over the accepted fixes inside the last `paceWindowMs` divided by their time span; null when auto-paused, fewer than 2 fixes in the window, or the newest is older than 10 s.
- `breakSegment()` drops the anchor and the auto-pause window (an open auto-pause is closed at the last fix time).

- [ ] **Step 1: Write the synthetic track generator** in `test/workouts/route_track_fixtures.dart`: `List<RouteFix> trackLoop({int laps, double speedMps, double accuracy, double noiseMeters, int seed, int startMs})` (a 400 m track: two 100 m straights and two semicircles of radius 100/π, one fix per second, deterministic `Random(seed)` noise in metres converted to degrees at latitude 51.5), `List<RouteFix> standStill({int seconds, double noiseMeters, double accuracy, int seed, int startMs})`, `List<RouteFix> straightWalk({double meters, double speedMps, int gapFromSecond, int gapSeconds, int startMs})`.

- [ ] **Step 2: Write the failing tests** in `test/workouts/route_tracking_test.dart`:

```dart
test('haversine of 0.01 degree latitude is about 1112 m', () {
  expect(haversineMeters(51.5, 0, 51.51, 0), closeTo(1111.95, 0.5));
});
test('a 400 m track run 5 times measures 2000 m within 2%', () {
  final t = RouteTracker(RouteTuning.forKind(ActivityKind.run));
  for (final f in trackLoop(laps: 5, speedMps: 3.5, accuracy: 5, noiseMeters: 2, seed: 1, startMs: 0)) { t.add(f); }
  expect(t.distanceMeters, closeTo(2000, 40));
  expect(t.autoPausedMsAt(600000), 0);
});
test('a walk around the track counts every lap', () { /* laps: 3, speed 1.4, expect closeTo(1200, 36) */ });
test('standing still for a minute adds under 10 m and auto-pauses', () {
  final t = RouteTracker(RouteTuning.forKind(ActivityKind.walk));
  for (final f in standStill(seconds: 60, noiseMeters: 4, accuracy: 10, seed: 2, startMs: 0)) { t.add(f); }
  expect(t.distanceMeters, lessThan(10));
  expect(t.autoPaused, isTrue);
  expect(t.autoPausedMsAt(60000), inInclusiveRange(48000, 60000));
});
test('auto-pause ends when the person walks on and counts that step', () { /* stand 30 s then straightWalk 200 m: autoPaused false, distance closeTo(200, 10), autoPausedMs between 18000 and 30000 */ });
test('a 90 s tunnel gap in a 1 km walk still measures 1 km within 3%', () { /* straightWalk(meters: 1000, speedMps: 1.4, gapFromSecond: 300, gapSeconds: 90) → closeTo(1000, 30) */ });
test('a fix 500 m away is rejected and adds nothing', () { /* verdict implausible, distance unchanged */ });
test('fixes worse than 25 m accuracy are ignored', () { /* accuracy 50 → inaccurate, distance 0, lastAccepted null */ });
test('five consistent fixes away from a bad first anchor re-anchor the segment', () { /* first fix 2 km off, then a straight walk: distance counts the walk, not the jump */ });
test('no distance is counted across breakSegment', () { /* walk 100 m, break, next fix 300 m away accepted with startsSegment, distance closeTo(100, 5) */ });
test('restored snapshot keeps distance and starts a new segment', () { /* RouteTracker(tuning, restored: snap) → distanceMeters == snap.distanceMeters, next fix startsSegment true */ });
test('current speed is over the last 30 s and null when auto-paused or stale', () { /* run at 3.5 m/s → closeTo(3.5, 0.3); after standStill → null; now 11 s after last fix → null */ });
test('forKind rejects swim and sports', () { expect(() => RouteTuning.forKind(ActivityKind.swim), throwsArgumentError); });
test('takeAccepted returns each accepted point once with segment flags', () { /* ... */ });
```

- [ ] **Step 3: Run to verify they fail**

Run: `cd apps/mobile && flutter test test/workouts/route_tracking_test.dart`
Expected: FAIL (`route_tracking.dart` does not exist).

- [ ] **Step 4: Implement `route_tracking.dart`** per the interfaces and algorithm above.

- [ ] **Step 5: Run to verify they pass**

Run: `cd apps/mobile && flutter test test/workouts/route_tracking_test.dart`
Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
git add apps/mobile/lib/features/workouts/domain/route_tracking.dart apps/mobile/test/workouts/route_tracking_test.dart apps/mobile/test/workouts/route_track_fixtures.dart
git commit -m "feat: route tracker for outdoor activities"
```

---

### Task 2: Phone-only route storage and finishing an outdoor activity

**Files:**
- Create: `apps/mobile/lib/features/workouts/data/activity_route_entities.dart`, `apps/mobile/lib/features/workouts/data/activity_route_store.dart`
- Modify: `objectbox_live_workout_engine.dart` (`finishActivity` ~627, `discardWorkout` ~695), `objectbox_workout_outbox.dart:299`, `lib/features/sync/objectbox_workout_restore_importer.dart:555` and `:864`, `lib/features/workouts/domain/live_workout_engine.dart` (finishActivity doc), `lib/objectbox.g.dart`, `lib/objectbox-model.json`
- Test: `test/workouts/objectbox_activity_route_test.dart`, `test/workouts/objectbox_route_migration_test.dart`, extend `test/workouts/objectbox_workout_outbox_test.dart` and the restore importer tombstone tests

**Interfaces:**
- Consumes: `RouteFix`, `RoutePoint`, `RouteTrackerSnapshot` (Task 1).
- Produces:
  - `@Entity() class ActivityRouteEntity { int id; @Unique() @Index() String sessionUuid; double distanceMeters; int autoPausedMs; int chunkCount; double? lastLatitude; double? lastLongitude; int? lastFixAtMs; double? lastAccuracyMeters; int updatedAtMs; }`
  - `@Entity() class ActivityRouteChunkEntity { int id; @Index() String sessionUuid; int sequence; bool startsSegment; @Property(type: PropertyType.int32Vector) List<int> points; }`
  - `abstract final class RoutePointCodec { static List<int> pack(List<RouteFix> fixes, int sessionStartMs); static List<RouteFix> unpack(List<int> packed, int sessionStartMs); }`: 4 int32 per point: latitude × 1e7, longitude × 1e7, (timeMs − sessionStartMs) / 100 (deciseconds), accuracy in decimetres. Round-trip error under 1 cm, 100 ms, 0.1 m.
  - `class ObjectBoxActivityRouteStore { ObjectBoxActivityRouteStore(Store store); bool appendCheckpoint(String sessionUuid, {required List<RoutePoint> points, required RouteTrackerSnapshot snapshot}); RouteTrackerSnapshot? readSnapshot(String sessionUuid); List<List<RouteFix>> readSegments(String sessionUuid); }`. `appendCheckpoint` runs in one write transaction, returns false and writes nothing unless the session exists, is an outdoor activity (`activityIndoor == false`) and is `inProgress` or `paused`. A chunk always starts at a segment boundary or continues the previous chunk's segment; a `startsSegment` point anywhere but first splits the write into two chunks.
  - `void deleteActivityRouteInTransaction(Store store, String sessionUuid)` (call only inside a write transaction).
  - `final activityRouteStoreProvider = Provider<ObjectBoxActivityRouteStore>(...)` built from the same account store provider the engine uses.
  - `finishActivity` contract change: for an outdoor activity with `distanceMeters == null`, the saved distance is `ActivityRouteEntity.distanceMeters.round()` with `distance_source: gps` when it is ≥ 1 (capped at `maxActivityDistanceMeters`), else null; a non-null `distanceMeters` is a typed override (`typed`). For every outdoor activity, `movingSeconds = (elapsed − manual paused − header.autoPausedMs) / 1000`, floored at 0. Indoor activities are unchanged.

- [ ] **Step 1: Add the entities, run codegen**

Run: `cd apps/mobile && dart run build_runner build --delete-conflicting-outputs`
Expected: `objectbox-model.json` gains two entities; no existing UID changes (`git diff lib/objectbox-model.json` shows additions only, plus `lastEntityId`/`lastIndexId`/`lastPropertyId` bumps).

- [ ] **Step 2: Write the failing tests** in `test/workouts/objectbox_activity_route_test.dart`:

```dart
test('codec round-trips within 1 cm, 100 ms and 0.1 m', ...);
test('append then readSnapshot returns distance, auto-pause and last fix', ...);
test('readSegments splits at startsSegment points in order across chunks', ...);
test('append is refused once the session is not in progress', () {
  // start outdoor run, finish it → appendCheckpoint returns false, header unchanged;
  // same after discardWorkout and for an indoor walk and a strength session.
});
test('finishing an outdoor run saves the GPS distance and subtracts auto-pause', () {
  // header 2412.6 m, autoPausedMs 60000, manual pause 30 s over a 30 min session
  // → distanceMeters 2413, distanceSource gps, movingSeconds 1710; outbox payload activity.distance_source == 'gps', indoor false
});
test('a typed distance overrides the GPS distance', ...);
test('an outdoor run with no accepted fix saves no distance', () { /* distanceMeters null, distanceSource null */ });
test('a route under 1 m saves no distance', ...);
test('discarding an outdoor activity deletes its route', ...);
test('deleting a completed outdoor activity deletes its route', ...); // outbox delete path
test('a restored tombstone deletes the local route', ...);          // both importer paths
test('the route is never in the outbox payload', () { /* payload JSON has no lat/lon/points keys */ });
```

`test/workouts/objectbox_route_migration_test.dart`: copy the pattern of `test/workouts/objectbox_activity_migration_test.dart`: open a database written with the model before this task (frozen fixture model JSON committed under `test/workouts/fixtures/`), then open it with the current model; existing sessions and the stage 1 activity fields read back unchanged and both route boxes are empty.

- [ ] **Step 3: Run to verify they fail**

Run: `cd apps/mobile && flutter test test/workouts/objectbox_activity_route_test.dart test/workouts/objectbox_route_migration_test.dart`
Expected: FAIL (store and codec missing).

- [ ] **Step 4: Implement** `activity_route_store.dart`, the `finishActivity` read of the header inside its existing transaction, and `deleteActivityRouteInTransaction` calls in `discardWorkout`, the outbox delete path next to `clearActivityValues(session)` and both importer `clearActivityValues(local)` sites. Update the `finishActivity` doc comment in `live_workout_engine.dart`.

- [ ] **Step 5: Run to verify they pass, plus the existing activity, outbox and restore suites**

Run: `cd apps/mobile && flutter test test/workouts test/sync`
Expected: all PASS.

- [ ] **Step 6: Commit**

```bash
git add apps/mobile/lib apps/mobile/test
git commit -m "feat: phone-only activity route storage"
```

---

### Task 3: Location platform layer and permissions

**Files:**
- Modify: `apps/mobile/pubspec.yaml` (`geolocator: 14.1.2`, exact pin), `apps/mobile/pubspec.lock`, `apps/mobile/android/app/src/main/AndroidManifest.xml`, `apps/mobile/android/app/src/main/kotlin/.../MainActivity.kt`, `apps/mobile/ios/Runner/Info.plist`, `codemagic.yaml` (`mobile-ios-testflight` `environment.vars`)
- Create: `apps/mobile/lib/features/workouts/data/location_feed.dart`, `tool/test_location_permissions.py`
- Test: `apps/mobile/test/workouts/location_feed_test.dart`

**Interfaces:**
- Consumes: `RouteFix` (Task 1), `ActivityKind`.
- Produces:
  - `enum LocationAccessState { granted, approximateOnly, denied, deniedForever, serviceOff }`
  - `abstract interface class LocationAccess { Future<LocationAccessState> check(); Future<LocationAccessState> request(); Future<void> openSettings(); }` (`openSettings` opens app settings, or location settings for `serviceOff`).
  - `abstract interface class LocationFeed { Stream<RouteFix> fixes(ActivityKind kind); }` (one subscription at a time; cancelling stops the platform updates and, on Android, the foreground service).
  - `abstract interface class NotificationPermission { Future<void> requestIfNeeded(); }` (Android 13+ only; a no-op elsewhere).
  - `GeolocatorLocationAccess`, `GeolocatorLocationFeed`, `ChannelNotificationPermission` and `locationAccessProvider`, `locationFeedProvider`, `notificationPermissionProvider`.
  - Exact settings: `AndroidSettings(accuracy: LocationAccuracy.best, distanceFilter: 0, intervalDuration: Duration(seconds: 1), foregroundNotificationConfig: ForegroundNotificationConfig(notificationTitle: 'BeyondRep is recording your route', notificationText: 'Outdoor activity in progress. Your route stays on this phone.', setOngoing: true, enableWakeLock: true))`; `AppleSettings(accuracy: LocationAccuracy.best, activityType: ActivityType.fitness, distanceFilter: 0, pauseLocationUpdatesAutomatically: false, showBackgroundLocationIndicator: true, allowBackgroundLocationUpdates: true)`. Position → `RouteFix(latitude, longitude, timeMs: position.timestamp UTC ms, accuracyMeters: position.accuracy)`; a position marked `isMocked` is dropped.
  - Channel `beyondrep/notifications`, method `request` → `bool` (MainActivity calls `requestPermissions(POST_NOTIFICATIONS)` on API 33+ when not granted, answers true otherwise).
  - iOS `NSLocationWhenInUseUsageDescription`: "BeyondRep uses your location while you record an outdoor walk, run, ride or hike, to measure distance and pace. Your route stays on this phone." and `UIBackgroundModes` = `[location]`.
  - Codemagic `mobile-ios-testflight` vars: `BYPASS_PERMISSION_LOCATION_ALWAYS: "1"`.

- [ ] **Step 1: Write the failing guard** `tool/test_location_permissions.py`:

```python
def test_android_location_permissions_are_exactly_the_approved_set(self):
    # FINE, COARSE, FOREGROUND_SERVICE, FOREGROUND_SERVICE_LOCATION, POST_NOTIFICATIONS present;
    # ACCESS_BACKGROUND_LOCATION absent
def test_ios_when_in_use_string_says_the_route_stays_on_the_phone(self): ...
def test_ios_has_no_always_location_strings(self): ...
def test_ios_background_mode_location(self): ...
def test_testflight_build_bypasses_always_authorization(self):
    # codemagic.yaml mobile-ios-testflight environment.vars BYPASS_PERMISSION_LOCATION_ALWAYS == "1"
```

- [ ] **Step 2: Write the failing Dart tests** in `test/workouts/location_feed_test.dart`, using a fake `GeolocatorPlatform` set as `GeolocatorPlatform.instance`:

```dart
test('whileInUse with precise accuracy is granted', ...);
test('reduced accuracy is approximateOnly', ...);
test('denied, deniedForever and service off map one to one', ...);
test('request never asks again after deniedForever', ...);
test('positions become fixes with UTC ms and accuracy', ...);
test('mocked positions are dropped', ...);
test('the feed passes the fitness Apple settings and the Android notification', ...); // inspect captured LocationSettings per TargetPlatform
```

- [ ] **Step 3: Run to verify they fail**

Run: `python3 -m unittest tool.test_location_permissions` (from repo root) and `cd apps/mobile && flutter test test/workouts/location_feed_test.dart`
Expected: FAIL.

- [ ] **Step 4: Add the dependency and implement**

Run: `cd apps/mobile && flutter pub add geolocator:14.1.2 && flutter pub get --enforce-lockfile`
Then implement `location_feed.dart`, the manifest permissions, the `beyondrep/notifications` handler in `MainActivity.kt`, the Info.plist keys and the Codemagic var. Check `geolocator`'s Android manifest merge brings `GeolocatorLocationService` with `foregroundServiceType="location"` (already true in geolocator_android 5.2.1).

- [ ] **Step 5: Run to verify they pass, plus the tool suite**

Run: `python3 -m unittest discover -s tool -p 'test_*.py'` and `cd apps/mobile && flutter test test/workouts/location_feed_test.dart && flutter build apk --debug --no-pub`
Expected: tool tests OK (including `test_codemagic_config`); Dart tests PASS; debug APK builds (if the sandbox has no Android SDK, write "not run" and rely on CI).

- [ ] **Step 6: Commit**

```bash
git add tool/test_location_permissions.py codemagic.yaml apps/mobile/pubspec.yaml apps/mobile/pubspec.lock apps/mobile/android apps/mobile/ios/Runner/Info.plist apps/mobile/lib/features/workouts/data/location_feed.dart apps/mobile/test/workouts/location_feed_test.dart
git commit -m "feat: when-in-use location for outdoor activities"
```

---

### Task 4: Outdoor route recorder

**Files:**
- Create: `apps/mobile/lib/features/train/outdoor_route_recorder.dart`
- Test: `apps/mobile/test/train/outdoor_route_recorder_test.dart`

**Interfaces:**
- Consumes: `RouteTracker`, `RouteTuning` (Task 1); `ObjectBoxActivityRouteStore`, `activityRouteStoreProvider` (Task 2); `LocationFeed`, `locationFeedProvider` (Task 3); `activeWorkoutProvider`, `workoutClockProvider` (`active_workout_state.dart`).
- Produces:
  - `enum GpsSignal { waiting, good, weak, unavailable }` (`waiting`: no accepted fix yet; `good`: an accepted fix in the last 10 s; `weak`: fixes arrive but are rejected as inaccurate, or none for 10 s after one was accepted; `unavailable`: the feed errored).
  - `class OutdoorLiveState { final GpsSignal signal; final int? distanceMeters; final bool autoPaused; final int autoPausedMs; final double? currentSpeedMps; }` (`distanceMeters` null until the first accepted fix).
  - `final outdoorRecorderProvider = NotifierProvider<OutdoorRouteRecorder, OutdoorLiveState?>(OutdoorRouteRecorder.new);` state null when no outdoor activity is recording.
  - `class OutdoorRouteRecorder extends Notifier<OutdoorLiveState?> { Future<void> hold(DateTime finishTappedAtUtc); void release(); Future<void> flush(); }`

Behaviour:
- Listens to `activeWorkoutProvider`. An active session with `activity?.indoor == false` and status `inProgress` → start (restore the tracker from `readSnapshot`, which begins a new segment); `paused`, completed, discarded, none or another session → flush, cancel the feed, keep the tracker for a paused session (resume begins a new segment through `breakSegment()`).
- Checkpoint (`appendCheckpoint` with `takeAccepted()` and `snapshot()`) every 15 s and whenever 20 accepted points are pending; when `appendCheckpoint` returns false, stop.
- `hold(t)`: drop pending points with `timeMs > t`, flush, then ignore fixes until `release()`. `release()` calls `breakSegment()` so the held gap is not bridged.
- Feed error → `signal: unavailable`, cancel; retry `fixes()` when `AppLifecycleState.resumed` arrives while still recording.
- Never logs coordinates.

- [ ] **Step 1: Write the failing tests** with a fake `LocationFeed` (a `StreamController<RouteFix>`), a fake clock, `fakeAsync`, and a real in-memory ObjectBox store from the existing test support:

```dart
test('records only while an outdoor activity is in progress', ...);       // indoor walk and strength: feed never subscribed
test('checkpoints every 15 s and every 20 points', ...);
test('state shows waiting, then good with distance, then weak after 10 s of silence', ...);
test('manual pause stops the feed and resume starts a new segment', ...);
test('recorder restores after restart with a segment break', () {
  // write a checkpoint (1000 m), dispose the container, start a new container with the same store:
  // distance starts at 1000, the next fix 400 m away adds nothing, then the walk counts.
});
test('hold drops fixes after the finish tap', ...);
test('release after cancel resumes without bridging', ...);
test('feed error marks unavailable and retries on resume', ...);
test('stops when appendCheckpoint is refused', ...);
test('finishing through the actions saves the recorded GPS distance', ...); // hold → finishActivity → distance_source gps
```

- [ ] **Step 2: Run to verify they fail**

Run: `cd apps/mobile && flutter test test/train/outdoor_route_recorder_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement `outdoor_route_recorder.dart`.** Keep the provider alive while recording (`ref.keepAlive()` link held while state is non-null) and read it from `ActiveWorkoutPage` and the Train page so it starts after a cold start that restores an outdoor session.

- [ ] **Step 4: Run to verify they pass**

Run: `cd apps/mobile && flutter test test/train/outdoor_route_recorder_test.dart`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git add apps/mobile/lib/features/train/outdoor_route_recorder.dart apps/mobile/test/train/outdoor_route_recorder_test.dart
git commit -m "feat: record outdoor routes with checkpoints and recovery"
```

---

### Task 5: Outdoor choice and location permission flow

**Files:**
- Create: `apps/mobile/lib/features/train/outdoor_location_flow.dart`
- Modify: `apps/mobile/lib/features/train/start_activity.dart`
- Test: `apps/mobile/test/train/outdoor_location_flow_test.dart`, extend `apps/mobile/test/train/start_activity_test.dart`

**Interfaces:**
- Consumes: `LocationAccess`, `locationAccessProvider`, `NotificationPermission`, `notificationPermissionProvider` (Task 3); `WorkoutActions.startActivity(kind, indoor:, name:)`.
- Produces: `enum OutdoorDecision { outdoor, indoor, cancel }` and `Future<OutdoorDecision> chooseOutdoorOrIndoor(BuildContext context, WidgetRef ref, ActivityKind kind)`. `ActivityChoice` becomes `({ActivityKind kind, bool indoor, String? name})`.

Type sheet: Walk, Run, Cycle, Hike, Swim, Sport. Walk, run and cycle show an `NsChip` pair "Outdoor" / "Indoor" (Outdoor selected by default) above a "Start" button; Hike starts outdoors; Swim starts as a pool swim; sports start indoors with no GPS, as today.

Flow for outdoor (copy is exact):
- `check()` is `granted` → request notifications (Android) → `outdoor`.
- Not yet asked (`denied` from `check()`) → explanation sheet, title "Track your route with GPS", body "BeyondRep uses your location only while an outdoor activity is recording, to measure distance and pace. Your route stays on this phone. It is never uploaded or shared.", buttons "Continue" and "Record indoors instead". Continue → `request()`; granted → `outdoor`; otherwise fall through to the denied sheet.
- `denied` after asking or `deniedForever` → sheet "Location is off for BeyondRep", "Without location this activity is recorded indoors: time only, and you can type the distance at the end.", buttons "Record indoors" and "Open settings" (opens settings and returns `cancel`).
- `serviceOff` → "Location services are off", "Turn on Location Services to track distance, or record indoors.", same buttons.
- `approximateOnly` → "Precise location is off", "Distance needs precise location. Turn on Precise Location for BeyondRep in Settings, or record indoors.", same buttons.
- Dismissing any sheet → `cancel` (nothing starts).

- [ ] **Step 1: Write the failing widget tests** with a fake `LocationAccess`:

```dart
testWidgets('granted starts an outdoor run with no sheet', ...);
testWidgets('first outdoor start explains first, then asks', ...);           // explanation text, Continue → request called once
testWidgets('denied offers to record indoors and starts indoors', ...);      // startActivity(indoor: true)
testWidgets('approximate location offers settings or indoors', ...);
testWidgets('location services off offers settings or indoors', ...);
testWidgets('dismissing the sheet starts nothing', ...);
testWidgets('indoor chip starts an indoor walk without asking for location', ...);
testWidgets('hike is outdoor only and swim never asks for location', ...);
testWidgets('type sheet works at 200% text and in dark mode', ...);
```

- [ ] **Step 2: Run to verify they fail**

Run: `cd apps/mobile && flutter test test/train/outdoor_location_flow_test.dart test/train/start_activity_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement** `outdoor_location_flow.dart` with `showNsSheet` and the kit buttons, and the type sheet changes in `start_activity.dart` (pass `choice.indoor` to `startActivity`; update its doc comment).

- [ ] **Step 4: Run to verify they pass, plus the design-kit and wording guards**

Run: `cd apps/mobile && flutter test test/train test/design_kit_guard_test.dart test/plan_wording_guard_test.dart test/energy_wording_guard_test.dart`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git add apps/mobile/lib/features/train apps/mobile/test/train
git commit -m "feat: choose outdoor or indoor with a location explanation"
```

---

### Task 6: Live outdoor screen and finish with GPS distance

**Files:**
- Modify: `apps/mobile/lib/features/train/activity_session_body.dart`, `apps/mobile/lib/features/workouts/domain/activity_format.dart`
- Test: extend `apps/mobile/test/train/activity_session_widget_test.dart`, `apps/mobile/test/workouts/activity_format_test.dart`

**Interfaces:**
- Consumes: `outdoorRecorderProvider`, `OutdoorLiveState`, `GpsSignal`, `OutdoorRouteRecorder.hold/release` (Task 4).
- Produces: `String? formatLivePace(ActivityKind kind, double? metersPerSecond)` ("5:12 /km", "18.4 km/h", null for null, ≤ 0 or a kind without pace) and `String? formatAveragePace(ActivityKind kind, int? meters, Duration moving)` (null when either is missing or zero), both in `activity_format.dart`.

Outdoor session screen (indoor unchanged):
- Moving clock = `activityMovingTime(session, now) − autoPausedMs`, floored at zero.
- Rows: Distance (`formatDistanceKm`, dash before the first fix), current Pace/Speed (`paceLabel`), Average pace/speed.
- `NsStatusLine` for GPS: "Waiting for GPS" (you can start moving), "GPS good", "Weak GPS signal", "GPS unavailable. Time is still recording." and "Auto-paused" while auto-paused.
- The header line reads "RECORDING ROUTE ON THIS PHONE" while recording outdoors.
- Finish: the tap captures `finishedAtUtc`, calls `hold(finishedAtUtc)`, then opens the finish sheet. For outdoor the sheet shows "GPS distance 2.41 km" (or "No GPS distance") and an optional "Type the distance instead" field (same parser and limits as today); empty keeps GPS. Cancel → `release()`. Save → `finishActivity(distanceMeters: typedOrNull)`.

- [ ] **Step 1: Write the failing tests**

```dart
test('formatLivePace for run and cycle, null for null and zero', ...);
test('formatAveragePace uses moving time', ...);
testWidgets('outdoor screen shows distance, pace and GPS state from the recorder', ...);
testWidgets('moving clock subtracts auto-pause time', ...);
testWidgets('distance shows a dash before the first fix, never 0.00 km', ...);
testWidgets('finish holds the recorder and cancelling releases it', ...);
testWidgets('finish without typing saves the GPS distance', ...);
testWidgets('typed distance replaces the GPS distance', ...);
testWidgets('outdoor screen at 200% text, dark mode and 860 dp width', ...);
testWidgets('indoor screen is unchanged', ...);
```

- [ ] **Step 2: Run to verify they fail**

Run: `cd apps/mobile && flutter test test/train/activity_session_widget_test.dart test/workouts/activity_format_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement** the screen and sheet changes and the two format helpers.

- [ ] **Step 4: Run the full checks**

Run: `cd apps/mobile && dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test`
Expected: format clean, `No issues found!`, all tests pass.

- [ ] **Step 5: Commit**

```bash
git add apps/mobile/lib apps/mobile/test
git commit -m "feat: live outdoor screen with GPS distance and pace"
```

---

### Task 7: Docs and release checks

**Files:**
- Modify: `docs/adr/0018-phone-activities.md` (stage 2 section: route stays on the phone in two ObjectBox entities, deleted with the workout and the account; thresholds; when-in-use only; geolocator; the Always bypass), `AGENTS.md` (ObjectBox phone line adds "phone-only activity routes"), `CLAUDE.md` (phone activities bullet: stage 2 implemented in source, not released or device-verified), `docs/ROADMAP.md`, `docs/RELEASE.md`, `docs/HEALTH_DATA.md` (a "Location" section), `docs/PRIVACY_POLICY_INPUTS.md` (location used on device, not collected).
- Test: `python3 -m unittest discover -s tool -p 'test_*.py'`

RELEASE rows to add (all unchecked): iPhone screen-locked 30 min outdoor run keeps distance with the blue indicator; Android screen-locked 30 min run with the ongoing notification; force-quit mid-run and reopen (distance kept, no jump); a 400 m track run 5 laps reads 2 km ± 3%; standing at a crossing auto-pauses; permission denied, approximate only and services off each offer indoors; Health shows an outdoor run with distance; no location prompt for indoor, swim or sports. Owner tasks: Play Console foreground-service (location) declaration with a short video; App Store and Play privacy answers stay "location not collected"; the website privacy draft mentions on-device routes.

- [ ] **Step 1: Update the docs above.**
- [ ] **Step 2: Run the tool suite**

Run: `python3 -m unittest discover -s tool -p 'test_*.py'`
Expected: OK.

- [ ] **Step 3: Commit**

```bash
git add docs AGENTS.md CLAUDE.md
git commit -m "docs: outdoor GPS activities (ADR-0018 stage 2)"
```
