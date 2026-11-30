# Phone activity tracking (walks, runs, rides, swims, sports) design

Status: APPROVED by Adi, 2026-11-29. Owner: Adi. ADR to write: 0018.

## Intent and why

Most people start a walk, ride or swim from their watch, but BeyondRep should
also let them start one from the phone. Today the phone can only log strength
sessions (exercises and sets). Adi wants people to track outdoor and indoor
walks, runs and cycling, swimming and sports from the phone, with GPS
distance, pace and a route for outdoor ones.

A finished activity must (Adi, 2026-11-29):

1. show in BeyondRep (history and its detail page);
2. sync to Apple Health / Health Connect;
3. feed the muscle map (which muscles are fatigued, recovery state);
4. feed the energy score.

Walking or running in circles (a track, a park loop, laps around a block) must
give the true distance and pace, not the straight line from start to finish.

## Goals

- Start, pause, resume and finish an activity from the Train tab on the phone.
- Outdoor walk, run, cycle and hike use the phone's GPS for distance, live and
  average pace or speed and a route, and keep working with the screen locked.
- Indoor walk, run and cycle, pool swim and sports are timed sessions; the
  person can type a distance at the end (indoor ones and the swim).
- An optional effort rating (1-10) at finish.
- A finished activity is a completed BeyondRep workout: history, cloud backup
  and restore, the cloud JSON export, the opt-in Health saving (Phase 5),
  training load and the energy score, and the muscle map.
- The route stays on the phone only.

## Non-goals (this design)

- Starting activities on the Apple Watch or Wear OS app. The watches keep
  starting strength workouts only (following a phone activity is stage 4,
  below). An activity the person also records with Apple's or
  Samsung's own workout app shows up as an outside workout and is merged by
  the existing overlap rule (ADR-0011).
- Activities in programs. A program day cannot hold an activity, and doing
  an activity on a program day does not mark it done or keep it from being
  missed (Adi, 2026-11-29). Possible later stage.
- Calories, heart rate or elevation from the phone. The phone has no heart
  rate, and the app never makes up calories (AGENTS.md data rules).
- Saving the route to Apple Health / Health Connect (HKWorkoutRoute /
  ExerciseRoute). The `health` 14.0.0 plugin cannot write it; it would need
  native code. Possible later stage.
- Route export (GPX), route sharing, segments, live audio cues, intervals,
  training plans for cardio, miles. Distances are in kilometres in this
  design (Claude's call; a units setting can come later).
- Step-counter based distance for indoor walks (it would be an estimate shown
  as a measurement).

## Anti-goals

- A route, or any location, leaving the phone: not Supabase, not the JSON
  export, not telemetry, not logs. Only the summary (type, times, distance,
  moving time, effort) is backed up.
- Asking for "Always" location or `ACCESS_BACKGROUND_LOCATION`.
- A distance that counts GPS jitter while standing still, or one that is the
  straight line between start and finish.
- Showing "0 km" for an activity without distance. Missing stays missing.
- Losing an outdoor activity or its route when the app is killed mid-session.

## Approaches

- **A. An activity is a kind of BeyondRep workout (chosen by Adi,
  2026-11-29).** The session record gains an activity type and summary
  fields; exercises and sets stay empty. Everything that already handles a
  completed workout (outbox, `sync_workout`, restore, export, history, Health
  saving, training load) handles activities with small changes. Needs a
  server validator change and ADR-0018.
- B. Activities as a separate model with their own storage, outbox, RPC,
  restore and export. Cleaner on paper, but rebuilds every part of the
  durable write and sync contract a second time.
- C. Record into Apple Health / Health Connect only and read back as an
  outside workout. Cheapest, but it needs Health connected, outside workouts
  do not feed the muscle map, Health Connect keeps 30 days, and nothing is
  backed up.

## Activity types

| Type | Where | Distance | Health type (iOS / Android) | Muscles |
|---|---|---|---|---|
| Walk | outdoor (GPS) / indoor | GPS / typed | WALKING / WALKING (treadmill when indoor) | quads, hamstrings, glutes, calves |
| Run | outdoor (GPS) / indoor | GPS / typed | RUNNING / RUNNING_TREADMILL | quads, hamstrings, glutes, calves |
| Cycle | outdoor (GPS) / indoor | GPS / typed | BIKING / BIKING_STATIONARY | quads, glutes, hamstrings, calves |
| Hike | outdoor (GPS) | GPS | HIKING | quads, glutes, calves, hamstrings |
| Swim | pool | typed | SWIMMING_POOL | lats, shoulders, triceps, chest, core |
| Sport: football, cricket, basketball, tennis, badminton, other | either | none | matching Health type, OTHER for other | per sport, legs-weighted; racket sports add shoulders and forearms |

The list and muscle mapping are Claude's calls; the builder pins exact Health
enum values per platform (some differ between HealthKit and Health Connect).
"Other" sport takes a typed name, as the workout name.

## Data model and data ownership

- `WorkoutSessionEntity` (ObjectBox, account-bound) gains optional fields:
  `activityKind` (string, null for strength), `indoor` (bool),
  `distanceMeters` (nullable), `distanceSource` (`gps` / `typed` / null),
  `movingSeconds` (nullable), `effort` (1-10, nullable). Stable UIDs, generated
  code and `objectbox-model.json` committed, migration tested with an old
  database. A null `activityKind` means strength, so every existing workout
  is unchanged.
- A new phone-only route entity (one per session, points stored as a compact
  packed list of lat, lon, time, accuracy, plus segment breaks) in the same
  account-bound store. It has no outbox and no sync. It is deleted with the
  workout, with the account wipe, and never read by the uploader or the
  exporter.
- Writes follow the durable contract: finishing an activity commits the
  completed session and its `SyncOutbox` entry in one transaction, as today.
- In-progress outdoor sessions checkpoint route points to ObjectBox in small
  batches (Claude's call: every 15 s or 20 points), so process death loses at
  most a few seconds. After a restart the existing unfinished-workout recovery
  offers to resume or finish it. Time the app was not running is a segment
  break: no distance is counted across it.

## Sync, export and the server

- The v1 workout payload gains one optional `activity` object:
  `{kind, indoor, distance_meters, distance_source, moving_seconds, effort}`.
  `validate_workout_v1` accepts it (closed key set, bounded values: distance
  1 m to 1,000 km in the payload, 0.01 to 1,000 km typed in the app, moving time not longer than the session) and an empty
  `exercises` array when `activity` is present. `schema_version` stays 1, the
  origin stays `northstar_phone`. pgTAP cases for accept and reject (the
  cloud payload is defined by the validator and pgTAP;
  `contracts/workout_sync/v1` is the watch event envelope and does not
  change).
- Restore and the JSON export carry `activity` as-is. The route is not in
  either.
- Deploy order: the migration goes out (manual `supabase-database` job) before
  any build that uploads an activity. Older TestFlight builds reject unknown
  keys when restoring; nothing is released, so the owner updates both test
  devices (risk noted, not engineered around).
- The server progress RPC counts an activity as a workout with zero volume.

## Distance, pace and GPS handling (outdoor)

- Distance is the sum of distances between consecutive accepted fixes
  (haversine), so loops and laps count fully. Never start-to-end.
- A fix is accepted only when its horizontal accuracy is good enough
  (starting point: 25 m, tuned on device), it moved more than the accuracy
  noise from the last accepted fix, and the implied speed is plausible for the
  type (rejects GPS teleports). The builder tunes the numbers with recorded
  synthetic tracks: a 400 m track loop run 5 times, a standing-still minute,
  a walk with a tunnel gap.
- Pace (walk, run, hike: min/km) and speed (cycle: km/h) use moving time.
  Moving time excludes manual pauses and auto-pause (on by default for
  outdoor types: speed below a type threshold for about 10 s; Claude's call).
- Live screen shows elapsed time, distance, current pace (rolling over the
  last ~30 s) and average pace, with GPS signal quality ("Waiting for GPS"
  before the first good fix; the person can start anyway).
- Known limit: circles smaller than GPS accuracy (a 20 m rooftop loop) cannot
  be measured; the person can switch that session to indoor and type the
  distance.

## Location permissions and platform work

- New dependency: `geolocator` (Claude's call; widely used, supports iOS
  background updates with the blue indicator and an Android foreground
  service). Needs the usual new-dependency review.
- iOS: `NSLocationWhenInUseUsageDescription`, `UIBackgroundModes` `location`,
  `allowsBackgroundLocationUpdates` and the background location indicator
  while an outdoor activity runs, activity type fitness, no automatic pausing
  of updates. When-in-use only.
- Android: `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`,
  `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_LOCATION`, `POST_NOTIFICATIONS`;
  a location foreground service with an ongoing notification ("Outdoor run,
  2.4 km, 14:05") started while the app is in the foreground. No
  `ACCESS_BACKGROUND_LOCATION`. `tool/test_android_health_permissions.py`-style
  guard pins the permission list.
- Permission asked when the person first starts an outdoor activity, with a
  short in-app explanation first ("Your route stays on this phone"). Denied:
  offer to record it as indoor (time only) instead; never a dead end.
- Store work, owner's: Play Console foreground-service (location) declaration
  with a short video; App Store and Play privacy answers stay "location not
  collected" because it never leaves the device; the website privacy draft
  and `docs/HEALTH_DATA.md` / a new location section mention on-device
  routes.

## Health saving, training load, muscles and energy

- Health saving (ADR-0014, opt-in switch): an activity is written with its
  own Health type, start, end, name and distance (when known), indoor flag in
  metadata on iOS; no calories or heart rate. Same receipts, retry,
  delete-follows and watch dedup as today.
- Distance needs a new write permission (Adi approved, 2026-11-29): share
  access to walking/running, cycling and swimming distance on iOS, and
  `android.permission.health.WRITE_DISTANCE` on Android, added to the guard
  in `tool/test_android_health_permissions.py`. People who already turned on
  "Save workouts" are asked once more the first time an activity with a
  distance is saved. Denied: the activity is still saved, without distance.
- Training load: activities are completed sessions, so they already count,
  but for an activity `loadSessions` uses moving time when it is known, so a
  café stop in a long walk does not count as training (Claude's call;
  strength sessions keep elapsed time). The Health entry keeps the real start
  and finish time.
  Intensity is the effort rating / 10 when given, otherwise a per-type default
  (Claude's call: walk 0.5, hike 0.6, cycle and swim 0.7, run and sports 0.8).
- Energy score: follows from training load and the usual-training-hours
  tuning, which already read completed sessions. The overlap merge with
  outside workouts already prevents double counting when the same session is
  also in Health (our own saved copy is already hidden as BeyondRep's source).
  When the person also records the same session with Apple's or Samsung's
  workout app, the BeyondRep activity is the one shown, with its distance and
  route, and the outside workout's heart rate and calories are added to it by
  the existing merge rule (Claude's call).
- Muscle map: an activity adds load to its type's muscles, scaled by moving
  time (or elapsed time when there is none) and intensity, capped so a 2-hour
  walk is not a max-effort leg day. The builder sets the scale so a 45-minute
  hard run is comparable to a moderate leg session; unit tests pin it.

## Where it lives in the UI

Train tab: a "Start activity" entry next to Quick workout opens a type sheet
(Walk, Run, Cycle, Hike, Swim, Sport), with an Outdoor / Indoor choice where
both apply. Sketch:

```
Train
 [ Quick workout ]  [ Start activity ]
   Start activity
     Walk   Run   Cycle   Hike   Swim   Sport
     ( Outdoor | Indoor )
```

The live screen is a new page for activities (the strength logger is not
reused), built from the component kit (`docs/DESIGN_SYSTEM.md`), supporting
light/dark, text scaling, tablet and reduced motion. History lists activities
with type icon, distance and duration; the detail page shows the summary,
pace and, from stage 3, the route and per-km splits. Today's Workouts tile
and Progress history count them.

## Stages

1. **Activities without GPS.** Indoor walk/run/cycle, pool swim, sports:
   start, pause, finish, typed distance, effort; data model and migration;
   server validator, fixture and pgTAP; history and detail; Health saving
   with types and distance; training load, energy and muscle map. Outdoor
   types are hidden until stage 2. ADR-0018.
2. **Outdoor GPS tracking.** Permissions and platform setup, the distance
   filter and auto-pause, live screen with pace, screen-locked tracking,
   route checkpointing and crash recovery, foreground notification on
   Android.
3. **Route view.** The finished route drawn on the detail page with per-km
   splits, start and finish markers.

4. **The Apple Watch follows a phone activity (Adi, 2026-11-29: "starting
   the activity in the phone should show the activity going on in the watch
   as well").** Today the phone launches the watch follower for every phone
   session (stage 5b, `PhoneLiveSessionController._onActive`) and the
   follower saves a strength `HKWorkout`. Stages 1-3 hold activities back
   from the live link so no wrong strength entry appears. Stage 4 adds the
   activity type, outdoor flag, distance and moving time to `session_state`
   (`contracts/watch_link/v1`, new cases), the watch shows a live activity
   page (elapsed time, distance, pace or speed, pause and finish), and the
   follower saves its one `HKWorkout` with the right activity type, with the
   watch's heart rate and calories and, outdoors, the distance watchOS
   measures itself. That watch entry is the Health copy (ADR-0012, one
   HKWorkout per session); the phone skips its own Health save through the
   existing `workout_link` receipt. Claude's call: a typed swim distance does
   not reach Health when the watch saved the workout. Wear OS follows once
   its live-link stage exists.

Each stage is one PR (Adi prefers one PR per stage).

## Left to the builder

Exact Health enum values per platform, GPS filter thresholds and auto-pause
thresholds (tuned with synthetic tracks), route point packing, checkpoint
cadence, muscle load scale, page layout within the kit, test structure.

## Open for stage 3

How the route is drawn: on a plain background with no map (nothing leaves
the phone, no API key) or on map tiles (Apple Maps on iOS, Google Maps on
Android; tile requests tell the map provider the area). Claude's pick: no
map tiles first.

**Decided 2026-11-30 (owner):** standard OpenStreetMap tiles, with the
tile provider switchable at build time. See ADR-0018 "Stage 3".
