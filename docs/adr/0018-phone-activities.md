# ADR-0018 — Phone activities (walks, runs, rides, swims, sports)

**Status:** **Accepted** by the owner 2026-11-29. Stages 1, 2 and 3 implemented in source, **not deployed, released or device-verified**.
**Builds on:** [ADR-0005](0005-mandatory-auth-and-workout-sync.md) (completed-workout backup), [ADR-0014](0014-save-workouts-to-health-platforms.md) (opt-in workout export to Apple Health / Health Connect). Design: [`docs/superpowers/specs/2026-11-29-phone-activity-tracking-design.md`](../superpowers/specs/2026-11-29-phone-activity-tracking-design.md).

## Context

The app records strength workouts only. The owner wants walks, runs, rides, swims and sports recorded from the phone, kept in history, backed up and visible in Apple Health / Health Connect, without inventing numbers the phone cannot measure.

## Decision

1. **An activity is a completed BeyondRep workout.** The session record gains an activity summary (kind, indoor flag, distance in metres, distance source, moving seconds, optional effort 1-10). It uses the same durable local write, outbox, history and restore path as a strength workout. A workout without an activity summary is a strength workout and is unchanged.
2. **Kinds:** walk, run, cycle, hike, swim, football, cricket, basketball, tennis, badminton, other sport. Stage 1 offers indoor walk, run and cycle, pool swim and the sports. Outdoor GPS walk, run, cycle and hike come in stage 2 (below), the route view in stage 3 (below), and the Apple Watch following a phone activity in stage 4 (Wear OS after its live-link stage). Activities are not part of programs: no program day holds one and finishing one never marks a day done.
3. **Backup scope (change to ADR-0005).** The summary of a completed phone activity is backed up like a completed workout. The cloud payload gains one optional `activity` object (`kind`, `indoor`, `distance_meters`, `distance_source`, `moving_seconds`, `effort`) with an empty `exercises` array; `schema_version` stays 1 and `origin` stays `northstar_phone`. Authority: `northstar_private.validate_workout_v1`, extended by migration `20261129120000_workout_activity.sql` (pgTAP in `supabase/tests/workout_activity.test.sql`). Restore and the JSON export carry `activity` as stored. Paused time bookkeeping stays on the phone. Deleting an activity clears its values locally and writes the usual tombstone.
4. **No fabricated measurements.** No calories, heart rate or pace without a distance; a missing distance shows "—", never "0 km". A typed distance is 0.01 to 1000 km in the UI, stored as integer metres.
5. **Routes are phone-only.** The route stays on the phone and is never backed up, exported, restored or sent to Health. Stage 1 has no location permission and no GPS; stage 2 adds both (see "Stage 2"). Stage 3 draws the route on map tiles loaded from OpenStreetMap; the route points still never leave the phone (see "Stage 3").
6. **Health export.** With "Save workouts" on, an activity is written with its own Health type per kind, its start and end, and its distance when known; never calories or heart rate. iOS needs no new permission (distance is stored on the `HKWorkout`). Android adds `WRITE_DISTANCE`, asked once, in the foreground, the first time an activity with a distance is saved (existing users) or when "Save workouts" is turned on. If denied, the activity is saved without distance and a later grant does not add distance to activities already saved.
7. **Load.** Energy and training load use moving time and effort/10 (or the kind's default effort); the muscle map adds min(minutes, 120)/6 × weight per the kind's muscles. Missing values are never shown as zero.
8. **Watch.** Phone activities stay off the watch link in stage 1. Stage 4 adds following; it needs the contracts and its own review.

## Stage 2: outdoor GPS (walk, run, cycle, hike)

Implemented in source, **not released or device-verified**; the native Android and iOS builds ran on CI only.

- **Storage.** The route lives in the account's ObjectBox store in two entities: `ActivityRouteEntity` (header: session, distance, segment bookkeeping) and `ActivityRouteChunkEntity` (packed int32 points, written in chunks with the 15 s checkpoint). It is deleted with its workout (discard, delete, a restored tombstone) and with the account. It is never in the outbox, the cloud export, restore or Apple Health / Health Connect. Only the distance, moving time and effort of the finished activity are backed up, as in stage 1.
- **Permission.** Location when in use only. iOS declares `UIBackgroundModes` `location`; the Codemagic TestFlight job sets `BYPASS_PERMISSION_LOCATION_ALWAYS=1` so the plugin does not link the Always strings. Android declares `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION` and `POST_NOTIFICATIONS`, and no background location. `tool/test_location_permissions.py` pins these. Indoor activities, swims and sports never ask. Denied, approximate-only or services off each offer an indoor activity instead. Plugin: `geolocator` 14.1.2.
- **Recorder.** `lib/features/train/outdoor_route_recorder.dart` is kept alive from `BeyondRepApp` under the account scope, so a running route survives navigation. The Finish sheet shows the GPS distance and lets the person type another one.
- **Tracker values** (`lib/features/workouts/domain/route_tracking.dart`, `RouteTuning`, tuned against synthetic walks, loops, tunnels and stops):
  - Fixes with accuracy worse than 25 m are dropped. Maximum speed: walk and hike 4 m/s, run 12 m/s, cycle 30 m/s. After 5 consistent implausible fixes the tracker re-anchors and starts a new segment without adding distance.
  - Positions are smoothed with a 1/accuracy squared weighted average of the last 5 fixes, ignoring fixes more than 10 s older than the newest.
  - Minimum chord, below which a move is jitter: walk and hike max(5 m, newest accuracy); run and cycle max(2 m, 0.5 x the worse of anchor and newest accuracy).
  - Auto-pause when the speed over a 10 s window is under 0.5 m/s (walk, hike), 0.8 m/s (run) or 1.5 m/s (cycle). Auto-paused time is not moving time. Still radius: max(3 m, 0.3 x accuracy) around the pause centre. Resume when a fix is farther than max(10 m, 2 x accuracy) from that centre. Current pace uses a 30 s window.
  - A fix stamped before the session start, or more than 10 s older than the clock when it arrives (a cached location at stream start), is dropped and never counts as distance.
  - `settle()` counts the smoothed tail at Finish and before a segment break, so the last few metres are not lost.
- **Hike without location** is recorded as an indoor walk named "Hike". The Android ongoing notification text is fixed ("BeyondRep is recording your route") because `geolocator` cannot update it. This is an accepted deviation from the spec's live-values example ("Outdoor run, 2.4 km, 14:05"); the live distance and time are on the activity screen only.
- **Known limits.** Circles smaller than the GPS accuracy read short. The 5-fix average trims sharp cycling corners slightly. Process death loses the unsettled tail (a few metres) and up to one 15 s checkpoint of route points.
- **Not in stage 2:** a route map or view (stage 3, below), the Apple Watch following an activity (stage 4), calories, heart rate, background location, an outdoor swim.

## Stage 3: route view on OpenStreetMap tiles

Implemented in source, **not released or device-verified**. Owner decision 2026-11-30: standard OpenStreetMap tiles, not a plain background and not a paid provider for now.

**Amended 2026-12-01 by [ADR-0020](0020-vector-route-map-openfreemap.md):** the map source, the tile host, the credit, the cache and the dark look below are replaced by OpenFreeMap vector tiles with bundled styles. The route markers, splits, offline behaviour, permissions note and the "not in stage 3" list still stand. The text below records the original raster decision.

- **Where.** The map is shown only on the detail page of a finished outdoor activity (`ActivityRouteMap`, `lib/features/progress/activity_route_map.dart`), as a still, non-interactive map with one line per segment (a manual pause or a tunnel is a gap, not a straight line), start and finish markers, and in dark mode tiles turned grey in the app's dark colours by one colour filter (superseded by ADR-0020: the dark colour matrix is removed and a bundled dark vector style is used). It is not shown while recording, in the history list or anywhere else. `activityRouteProvider` reads the stored route and returns nothing under 2 points.
- **What OpenStreetMap receives.** *(Superseded by ADR-0020.)* The tile requests only: the IP address, the User-Agent `flutter_map (in.beyondrep.app)` (no version, device, account or email) and the tile coordinates (x, y, zoom) of the area shown. Route points never leave the phone and never appear in a URL, log, the outbox, the export or Health.
- **Attribution.** *(Superseded by ADR-0020.)* "© OpenStreetMap contributors" is on the map whenever tiles show and opens the OpenStreetMap copyright page.
- **Cache.** *(Superseded by ADR-0020.)* `flutter_map`'s built-in disk cache, 50 MB, in the OS cache directory, created on first use. The cap is applied when the cache starts, so it can briefly exceed 50 MB within a session. There is no prefetch and no offline download, and the tile layer keeps no pan buffer (`panBuffer: 0`) so the still map requests only the tiles it shows. The account deletion cleanup (`account_local_cleanup.dart`) deletes the cache after the account store.
- **Offline.** Without tiles the route is drawn on a plain background. A route restored on a second phone has no points there (decision 5), so the page says "No route on this phone. A route stays on the phone that recorded it."
- **Other tile providers.** *(Superseded by ADR-0020.)* `routeMapTilesProvider` (`route_map_tiles.dart`) defaults to `https://tile.openstreetmap.org/{z}/{x}/{y}.png` and takes the build-time defines `MAP_TILE_URL_TEMPLATE`, `MAP_TILE_ATTRIBUTION` and `MAP_TILE_ATTRIBUTION_URL`. OpenStreetMap's tile usage policy forbids heavy use, so the owner reviews the tile volume, or moves to a paid provider through the defines, before a public release.
- **Splits.** Per-kilometre splits (`routeSplits`, `lib/features/workouts/domain/route_splits.dart`, shown by `ActivitySplitsCard`) are computed in memory from the stored segments when the page opens and are never stored or uploaded. Step time is capped at the distance divided by the auto-pause speed so stops do not count, nothing is counted across a segment break, and a tail under 10 m is dropped. Splits show only for a GPS distance with at least 2 splits; a typed distance keeps the route and shows none. A split without moving time shows "—".
- **Permissions.** None added: the map needs only `INTERNET` and the existing location permission is used only while recording. `flutter_map` 8.3.2 and `latlong2` 0.10.1 are the only new dependencies.
- **Not in stage 3:** an interactive map, zoom or pan, route sharing, an elevation profile, the Apple Watch following an activity (stage 4).

## Consequences

- Deploy order: the migration must be deployed (manual Codemagic `supabase-database` job, preview then apply) before any build that uploads an activity. An older build restoring an activity rejects the unknown key; nothing is released, so the owner updates both test devices.
- The server progress RPC counts an activity as a workout with zero volume.
- AGENTS.md data ownership, CLOUD_SYNC.md, SYNC_PROTOCOL.md and HEALTH_DATA.md are updated with this ADR.
- Any route point leaving the phone (a tile request carries only the area), any new health values, calories or heart rate for phone activities, or an activity inside a program need a new ADR.
