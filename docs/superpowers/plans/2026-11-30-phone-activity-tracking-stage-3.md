# Phone activity tracking, stage 3: route view — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The detail page of a finished outdoor activity draws its route on OpenStreetMap tiles with start and finish markers, and lists per-km splits.

**Architecture:** A pure domain function turns the stored route segments (`ObjectBoxActivityRouteStore.readSegments`, stage 2) into splits. An auto-dispose Riverpod family reads the segments and splits for one session. A feature widget draws the segments with `flutter_map` over OSM tiles, which come from one provider that tests override, so no test touches the network. Without tiles (offline, a tile error) the route still shows on a plain background. The tile cache lives in the OS cache directory, is capped, and is deleted with the account.

**Tech Stack:** Flutter 3.47.7, Riverpod 3, ObjectBox 5.3.2, `flutter_map` 8.3.2 (BSD-3), `latlong2` 0.10.1 (Apache-2.0).

**Spec:** `docs/superpowers/specs/2026-11-29-phone-activity-tracking-design.md` (stage 3: "The finished route drawn on the detail page with per-km splits, start and finish markers"), ADR-0018. Owner decision 2026-11-30 for the spec's "Open for stage 3": **OpenStreetMap tiles** ("You can use osm").

## Global Constraints

- Dependencies pinned exactly in `apps/mobile/pubspec.yaml` under `geolocator`: `flutter_map: 8.3.2`, `latlong2: 0.10.1`. Commit `pubspec.lock`. No other new direct dependency (`url_launcher` and `path_provider` are already there).
- Default tile URL `https://tile.openstreetmap.org/{z}/{x}/{y}.png`; overridable at build time with `--dart-define=MAP_TILE_URL_TEMPLATE=...`, `MAP_TILE_ATTRIBUTION=...` and `MAP_TILE_ATTRIBUTION_URL=...`. Defaults for the last two: `© OpenStreetMap contributors`, `https://www.openstreetmap.org/copyright`.
- OSM tile usage policy: `TileLayer(userAgentPackageName: 'in.beyondrep.app')` (header becomes `flutter_map (in.beyondrep.app)`: no version, device, account or email), attribution visible on the map whenever tiles show, tiles cached on disk, no prefetching or offline download, `maxZoom` 18.
- What leaves the phone: tile requests only (IP address, User-Agent, tile x/y/z of the visible area). Route points never leave the phone, never appear in a URL, log, the outbox, the export or Health.
- Tile cache: `BuiltInMapCachingProvider.getOrCreateInstance(maxCacheSize: 50000000)` in its default OS cache directory; deleted when the account is deleted.
- Splits only when the activity's `distanceSource == DistanceSource.gps` and there are at least 2 splits. A typed distance keeps the route but shows no splits.
- Pace text comes from `activity_format.dart` (`/km` for walk, run, hike; `km/h` for cycle). Never show 0 or a blank pace: a split without moving time shows "—".
- UI from the kit (`SectionHeading`, `Card`, `TextButton`, theme colours, `mutedColor`). The map widget is a feature-level widget like `MuscleMap`, added to the DESIGN_SYSTEM feature-level paragraph. `test/design_kit_guard_test.dart` must stay green.
- Light/dark (dark mode uses `darkModeTileBuilder`), 200% text, 320 dp to tablet width (the page already caps at 820 dp), reduced motion (the map has no animation and is not interactive).
- No model names in commits. Synthetic coordinates only (the existing `test/workouts/route_track_fixtures.dart` origin).

## Review Focus

1. **A restored activity on a second phone** (GPS distance, no route there): the page shows "No route on this phone. A route stays on the phone that recorded it." and no empty map. Test in Task 4.
2. **No network or a failing tile server:** the route, markers and splits still render on a plain background with no error text and no exception. Test in Task 3 with a tile provider whose image fails to load.
3. **An auto-pause in the middle of a run** (a 120 s stop): the stopped time does not land in that km's split. Test in Task 1.
4. **A manual pause or a tunnel gap** (a new segment): no line is drawn across the gap and no distance or time is counted across it. Tests in Tasks 1 and 3.
5. **A route with one point, or an indoor activity:** no map and no "no route" line for indoor; one point counts as no route. Test in Task 4.

---

### Task 1: Per-km splits from route segments

**Files:**
- Create: `apps/mobile/lib/features/workouts/domain/route_splits.dart`
- Test: `apps/mobile/test/workouts/route_splits_test.dart`

**Interfaces:**
- Consumes: `RouteFix`, `RouteTuning.forKind(ActivityKind)`, `haversineMeters(lat1, lon1, lat2, lon2)` from `route_tracking.dart`; fixtures `straightWalk`, `trackLoop`, `standStill`, `fixAt` from `test/workouts/route_track_fixtures.dart`.
- Produces:
  ```dart
  class RouteSplit {
    const RouteSplit({required this.number, required this.distanceMeters, required this.movingMs});
    final int number;            // 1-based
    final double distanceMeters; // 1000 for a full split, less for the last
    final int movingMs;
  }
  List<RouteSplit> routeSplits(List<List<RouteFix>> segments, RouteTuning tuning, {double splitMeters = 1000});
  ```

Algorithm (not determined by the signature): walk consecutive fixes inside each segment only. Step distance `d = haversineMeters(...)`, step time `dt = b.timeMs - a.timeMs`, counted moving time `min(dt, d / tuning.autoPauseBelowMps * 1000)` so a resume step after an auto-pause does not carry the stop. When a step crosses a split boundary, split it linearly by distance (time in proportion). A final partial split is kept only when it is at least 10 m. Nothing is counted between the last fix of one segment and the first fix of the next.

- [ ] **Step 1: Write the failing tests**

```dart
test('a steady 2.5 km run gives two full splits and a 500 m one', () {
  final fixes = straightWalk(meters: 2500, speedMps: 2.5, startMs: 0);
  final splits = routeSplits([fixes], RouteTuning.forKind(ActivityKind.run));
  expect(splits.map((s) => s.number), [1, 2, 3]);
  expect(splits[0].distanceMeters, closeTo(1000, 0.5));
  expect(splits[0].movingMs, closeTo(400000, 1500));
  expect(splits[2].distanceMeters, closeTo(500, 2));
  expect(splits[2].movingMs, closeTo(200000, 1500));
});

test('a 120 s stop inside km 1 is not moving time', () {
  // 600 m, stand still 120 s (no stored fixes, as auto-pause stores none), 900 m more.
  final a = straightWalk(meters: 600, speedMps: 2.5, startMs: 0);
  final b = straightWalk(meters: 900, speedMps: 2.5, startMs: a.last.timeMs + 120000, fromNorthM: 600);
  final splits = routeSplits([[...a, ...b.skip(1)]], RouteTuning.forKind(ActivityKind.run));
  expect(splits.first.movingMs, lessThan(400000 + 10000));
});

test('nothing is counted across a segment break', () {
  final a = straightWalk(meters: 800, speedMps: 2.5, startMs: 0);
  final b = straightWalk(meters: 800, speedMps: 2.5, startMs: a.last.timeMs + 60000, fromNorthM: 1800);
  final splits = routeSplits([a, b], RouteTuning.forKind(ActivityKind.run));
  final total = splits.fold<double>(0, (t, s) => t + s.distanceMeters);
  expect(total, closeTo(1600, 3));
});

test('a tail under 10 m is not its own split', () {
  final fixes = straightWalk(meters: 1005, speedMps: 2.5, startMs: 0);
  expect(routeSplits([fixes], RouteTuning.forKind(ActivityKind.run)), hasLength(1));
});

test('splits add up to the tracker distance on a noisy 5-lap loop', () {
  // Feed trackLoop (5 laps of 400 m, run) through RouteTracker, collect takeAccepted()
  // into segments by RoutePoint.startsSegment, settle(); the split total is within
  // 1 m of tracker.snapshot().distanceMeters.
});

test('empty, single-fix and stationary routes give no splits', () {
  final run = RouteTuning.forKind(ActivityKind.run);
  expect(routeSplits(const [], run), isEmpty);
  expect(routeSplits([[fixAt(northM: 0, timeMs: 0)]], run), isEmpty);
  expect(routeSplits([standStill(seconds: 60, noiseMeters: 2, accuracy: 5, seed: 1, startMs: 0)], run), isEmpty);
});
```

(`trackLoop` takes `laps`, `speedMps`, `accuracy`, `noiseMeters`, `seed`, `startMs`; use `laps: 5, speedMps: 3, accuracy: 5, noiseMeters: 3, seed: 7`.)

- [ ] **Step 2:** Run `cd apps/mobile && flutter test test/workouts/route_splits_test.dart`. Expected: FAIL, `route_splits.dart` missing.
- [ ] **Step 3:** Implement `RouteSplit` and `routeSplits` in `route_splits.dart`.
- [ ] **Step 4:** Run the same command. Expected: all pass.
- [ ] **Step 5:** Commit `feat(activities): per-km splits from a stored route`.

### Task 2: Route state for one finished session

**Files:**
- Create: `apps/mobile/lib/features/progress/activity_route_state.dart`
- Test: `apps/mobile/test/progress/activity_route_state_test.dart`

**Interfaces:**
- Consumes: `activityRouteStoreProvider`, `ObjectBoxActivityRouteStore.readSegments(String)`, `routeSplits` (Task 1), `RouteTuning.forKind`.
- Produces:
  ```dart
  class ActivityRouteView {
    const ActivityRouteView({required this.segments, required this.splits});
    final List<List<RouteFix>> segments; // only segments with at least 1 fix
    final List<RouteSplit> splits;
    int get pointCount;
  }
  /// Null when the session has fewer than 2 stored points.
  final activityRouteProvider = Provider.autoDispose
      .family<ActivityRouteView?, ({String sessionUuid, ActivityKind kind})>(...);
  ```

- [ ] **Step 1: Write the failing tests** using the in-memory ObjectBox setup that `test/workouts/objectbox_activity_route_test.dart` uses (open a test store, create an outdoor run session in progress, `appendCheckpoint` with points from `straightWalk(meters: 2500, ...)`, finish it):
  - `'reads the stored route and its splits'`: `pointCount` equals the points appended, `splits` has 3 entries.
  - `'a session without a route is null'` (no checkpoint written, e.g. a restored activity).
  - `'one stored point is null'`.
  - `'a route deleted with its workout reads null after invalidation'`: call `deleteActivityRouteInTransaction`, `container.invalidate(activityRouteProvider(...))`, expect null.
- [ ] **Step 2:** Run `flutter test test/progress/activity_route_state_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement the provider (synchronous `readSegments`; drop empty segments).
- [ ] **Step 4:** Run it. Expected: pass.
- [ ] **Step 5:** Commit `feat(activities): route state for the detail page`.

### Task 3: Dependencies, tile source and the route map widget

**Files:**
- Modify: `apps/mobile/pubspec.yaml`, `apps/mobile/pubspec.lock` (`flutter pub get`)
- Create: `apps/mobile/lib/features/progress/route_map_tiles.dart`
- Create: `apps/mobile/lib/features/progress/activity_route_map.dart`
- Test: `apps/mobile/test/progress/activity_route_map_test.dart`

**Interfaces:**
- Consumes: `RouteFix` segments (Task 2).
- Produces:
  ```dart
  // route_map_tiles.dart
  class RouteMapTiles {
    const RouteMapTiles({required this.urlTemplate, required this.attribution,
        required this.attributionUrl, required this.tileProvider});
    final String urlTemplate; final String attribution; final Uri attributionUrl;
    final TileProvider tileProvider;
  }
  const routeMapUserAgentPackage = 'in.beyondrep.app';
  /// OSM by default; tests override with a fake TileProvider, or null for no tiles.
  final routeMapTilesProvider = Provider<RouteMapTiles?>(...);
  /// Deletes the on-disk tile cache; never throws.
  Future<void> clearRouteMapTileCache();

  // activity_route_map.dart
  typedef RouteLinkOpener = Future<bool> Function(Uri uri);
  class ActivityRouteMap extends ConsumerWidget {
    const ActivityRouteMap({required this.segments, this.height = 220,
        this.openLink = _openInBrowser, super.key});
    final List<List<RouteFix>> segments; final double height; final RouteLinkOpener openLink;
  }
  ```
- Values: `String.fromEnvironment('MAP_TILE_URL_TEMPLATE', defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png')` and the two attribution defines from Global Constraints. Default `tileProvider`: `NetworkTileProvider(cachingProvider: BuiltInMapCachingProvider.getOrCreateInstance(maxCacheSize: 50000000))`. `clearRouteMapTileCache` calls `getOrCreateInstance(...)` with the same config, then `destroy(deleteCache: true)`, in a try/catch.
- Map: `FlutterMap` with `MapOptions(initialCameraFit: CameraFit.coordinates(coordinates: all points, padding: EdgeInsets.all(28), maxZoom: 17), interactionOptions: InteractionOptions(flags: InteractiveFlag.none), backgroundColor: theme surface-container colour)`; a `TileLayer` only when the provider gives tiles (`maxZoom: 18`, `userAgentPackageName: routeMapUserAgentPackage`, `tileBuilder: dark ? darkModeTileBuilder : null`); one `Polyline` per segment (accent colour, width 4, so a gap is never bridged); a `MarkerLayer` with a start marker (filled accent circle) at the first point and a finish marker (flag glyph on a contrasting circle) at the last point; the attribution as a themed `TextButton` (48 dp target, link semantics) at the bottom right that calls `openLink(attributionUrl)` and shows `showNsMessage` when it returns false or throws. The whole map is one `Semantics(label: 'Route map with start and finish marked')`, tiles and markers excluded from semantics. Wrapped in a clipped, rounded box of `height`.

- [ ] **Step 1:** Add the two pinned dependencies, run `flutter pub get`, confirm the lock only adds `flutter_map`, `latlong2` and their transitive packages (`archive`, `dart_earcut`, `dart_polylabel2`, `mgrs_dart`, `posix`, `proj4dart`, `simple_sparse_list`, `unicode`, `wkt_parser`).
- [ ] **Step 2: Write the failing widget tests** (all with `routeMapTilesProvider` overridden; a fake `TileProvider` returning a 1x1 transparent `MemoryImage`, and one returning an image that errors):
  - `'draws one polyline per segment and both markers'`: two segments, find `PolylineLayer` with 2 polylines, `MarkerLayer` with 2 markers whose points are the first and last fixes.
  - `'the tile layer identifies the app and caps zoom'`: the `TileLayer` has `userAgentPackageName == 'in.beyondrep.app'`, `maxZoom == 18`, and the URL template from the provider.
  - `'shows the attribution and opens the copyright page'`: `find.text('© OpenStreetMap contributors')`, tap it, the opener got `https://www.openstreetmap.org/copyright`; an opener returning false shows a message.
  - `'without tiles the route still renders, with no attribution'` (provider overridden to null): polylines and markers present, no `TileLayer`, no attribution text.
  - `'a failing tile image throws nothing'`: pump with the erroring provider, `tester.takeException()` is null, polylines present.
  - `'dark mode uses the dark tile builder'` and `'the map takes no gestures'` (`InteractiveFlag.none`).
  - `'the default source is OpenStreetMap'`: read the real provider in a `ProviderContainer` without overriding and check `urlTemplate`, `attribution`, `attributionUrl` (do not pump it).
- [ ] **Step 3:** Run `flutter test test/progress/activity_route_map_test.dart`. Expected: FAIL.
- [ ] **Step 4:** Implement `route_map_tiles.dart` and `activity_route_map.dart`.
- [ ] **Step 5:** Run the test file and `flutter test test/design_kit_guard_test.dart`. Expected: pass.
- [ ] **Step 6:** Commit `feat(activities): route map on OpenStreetMap tiles`.

### Task 4: Route and splits on the activity detail page

**Files:**
- Modify: `apps/mobile/lib/features/progress/workout_history_detail_page.dart` (after `_activityFacts`, before the health section)
- Create: `apps/mobile/lib/features/progress/activity_splits_card.dart`
- Test: `apps/mobile/test/progress/activity_route_detail_test.dart`

**Interfaces:**
- Consumes: `activityRouteProvider` (Task 2), `ActivityRouteMap` (Task 3), `RouteSplit` (Task 1), `formatAveragePace(ActivityKind, int?, Duration)` and `paceLabel` from `activity_format.dart`.
- Produces: `class ActivitySplitsCard extends StatelessWidget { const ActivitySplitsCard({required this.kind, required this.splits, super.key}); }`

Page rules, only when `session.activity` is outdoor (`!activity.indoor`):
- Route present: `SectionHeading('Route')`, `ActivityRouteMap` (height 220, or 320 when `isWideWindow(context)`), then a muted line "Your route is kept only on this phone."
- Route present and `distanceSource == DistanceSource.gps` and `splits.length >= 2`: `SectionHeading('Splits', ...)` with the pace label on the right (`paceLabel(kind)`), then `ActivitySplitsCard`: one row per split, left "Km N" for a full split or the distance ("0.42 km", `formatDistanceKm`) for the last partial one, right `formatAveragePace(kind, distance.round(), Duration(milliseconds: movingMs)) ?? '—'`. Rows are `Text` in a `Card`; each row is one semantics node ("Km 2, 5:41 per km").
- Route null: muted line "No route on this phone. A route stays on the phone that recorded it."
- Indoor activities and strength workouts: nothing new.

- [ ] **Step 1: Write the failing widget tests** (pump `WorkoutHistoryDetailPage` the way `test/progress/activity_history_test.dart` does, override `activityRouteProvider` and `routeMapTilesProvider` to null tiles):
  - `'an outdoor run with a route shows the map, the note and splits'`: 3 splits, finds `ActivityRouteMap`, `'Your route is kept only on this phone.'`, `'Km 1'`, `'Km 2'`, `'0.50 km'`, a pace with `/km`.
  - `'a ride shows splits as speed'`: `km/h` text and the `Speed` label.
  - `'a typed distance keeps the route and hides splits'`.
  - `'under 2 splits shows no splits section'`.
  - `'a restored outdoor activity without a route says so'` (provider null): the "No route on this phone…" line, no `ActivityRouteMap`.
  - `'an indoor activity shows no route section'`.
  - `'large text and dark mode render without overflow'` (textScaler 2.0, 320 dp wide, dark theme).
  - `'the wide layout uses the taller map'` (1024 dp wide: the map's height is 320).
- [ ] **Step 2:** Run `flutter test test/progress/activity_route_detail_test.dart`. Expected: FAIL.
- [ ] **Step 3:** Implement `ActivitySplitsCard` and the page section.
- [ ] **Step 4:** Run that file plus `test/progress/` and `test/plan_wording_guard_test.dart`. Expected: pass.
- [ ] **Step 5:** Commit `feat(activities): route and splits on the activity detail page`.

### Task 5: Delete the tile cache with the account

**Files:**
- Modify: `apps/mobile/lib/features/account/account_local_cleanup.dart`
- Test: `apps/mobile/test/account/account_local_cleanup_test.dart` (exists; add cases)

**Interfaces:**
- Consumes: `clearRouteMapTileCache` (Task 3), `deleteBoundAccountStore`.
- Produces: `NativeAccountDataCleaner({required String projectHost, Future<void> Function(String owner, {required String projectHost}) deleteStore = deleteBoundAccountStore, Future<void> Function() clearMapTiles = clearRouteMapTileCache})`. `main.dart` keeps calling it with `projectHost` only.

- [ ] **Step 1: Write the failing tests:** `'erase deletes the store, then the map tiles'` (fakes record the order), `'a tile cache failure does not fail the erase'` (fake throws; `erase` completes), `'a store failure still throws and leaves the tiles'` (the store fake throws; the error propagates as today and `clearMapTiles` was not called).
- [ ] **Step 2:** Run the test file. Expected: FAIL.
- [ ] **Step 3:** Implement: `await deleteStore(...)`, then `try { await clearMapTiles(); } catch (_) {}`.
- [ ] **Step 4:** Run it and `flutter test test/account/`. Expected: pass.
- [ ] **Step 5:** Commit `feat(account): delete the map tile cache with the account`.

### Task 6: Docs and full checks

**Files:**
- Modify: `docs/adr/0018-phone-activities.md` (status line, new "Stage 3: route view" section, decision 5 note), `docs/HEALTH_DATA.md` (Location section), `docs/PRIVACY_POLICY_INPUTS.md`, `docs/RELEASE.md` (stage 3 device rows and owner tasks), `docs/ROADMAP.md`, `CLAUDE.md` (phone activities bullet), `docs/DESIGN_SYSTEM.md` (feature-level widgets: `ActivityRouteMap`, `ActivitySplitsCard`), the spec's "Open for stage 3" (record the owner decision).

ADR-0018 stage 3 section states: OSM standard tiles by owner decision 2026-11-30; what OSM receives (IP, `flutter_map (in.beyondrep.app)` User-Agent, tile coordinates of the area shown, never route points); attribution; 50 MB cache in the OS cache directory, deleted with the account; no prefetch; the map is shown only on the detail page of a finished outdoor activity; offline shows the route on a plain background; the build-time defines to switch to another tile provider; OSM's policy forbids heavy use, so the owner reviews tile volume (or moves to a paid provider through the defines) before a public release; splits are computed in memory from the stored route and never stored or uploaded; no new permission.

RELEASE stage 3 rows (all not run): a 5 km outdoor run shows its route on the map with markers in the right places and 5 splits; airplane mode shows the route on a plain background; a manual pause or tunnel shows a gap, not a straight line; dark mode tiles; tapping the attribution opens the OSM copyright page; a restored activity on a second phone shows the "No route on this phone" line; deleting the account removes the tile cache. Owner tasks: the App Store / Play privacy answers and the website privacy draft mention that map tiles are loaded from OpenStreetMap (the OSM Foundation receives the IP and map area); the tile volume check before a public release.

- [ ] **Step 1:** Write the doc changes.
- [ ] **Step 2:** From `apps/mobile/`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`. Expected: no format changes, no issues, all pass (3122+ tests).
- [ ] **Step 3:** From the repo root: `python3 -m unittest discover -s tool -p 'test_*.py'`. Expected: OK.
- [ ] **Step 4:** `git status` shows no unexpected files; commit `docs: route view on OpenStreetMap tiles (ADR-0018 stage 3)`.
