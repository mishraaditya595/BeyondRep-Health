# Phone activity tracking, stage 1 (activities without GPS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a person start, pause, finish and review an indoor walk, run or cycle, a pool swim or a sport from the phone, saved as a completed BeyondRep workout that is backed up, restored, exported, saved to Apple Health / Health Connect, and counted in training load, the energy score and the muscle map.

**Architecture:** An activity is a `WorkoutSessionRecord` with a non-null `activity` summary and no exercises or sets. The live workout engine gains `startActivity` / `finishActivity` and tracks paused time; every existing consumer of completed workouts (outbox, restore, export, Health export, training load, muscle recovery, history) learns the summary. `ActiveWorkoutPage` renders an activity body when the active session is an activity, so every existing `/train/workout` push keeps working.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router, ObjectBox (codegen), `health` 14.0.0, Supabase PostgreSQL migration + pgTAP, Python guard tests in `tool/`.

**Spec:** `docs/superpowers/specs/2026-11-29-phone-activity-tracking-design.md` (approved by Adi 2026-11-29). Stage 1 of 4.

## Global Constraints

- Strength workouts stay byte-identical: no `activity` key in their payload, no new required field, no change in history, load or muscle numbers.
- No GPS, no location permission, no new dependency in this stage. Outdoor walk/run/cycle and hike are not offered in the UI (stage 2). The server and models already accept `indoor: false` and `distance_source: gps` so stage 2 needs no migration.
- Activities never go over the watch link (`startWatchApp`, `session_state`) in this stage (design stage 4 adds that).
- Activities are not part of programs: no program day holds one, finishing one never marks a day done.
- Never fabricate: no calories, heart rate or pace without a distance; a missing distance shows "—", never "0 km".
- Distances in kilometres in the UI; stored as integer metres. Typed distance 1 m to 1,000 km (1,000,000 m).
- Effort is an optional integer 1-10.
- UI only from `lib/core/design/` (`showNsSheet`, `NsChip`, `NsTextField`, `NsListCard`, `NsTag`, page header, buttons); `test/design_kit_guard_test.dart`, `test/plan_wording_guard_test.dart` and `test/energy_wording_guard_test.dart` must stay green (no user-visible "plan" or "readiness").
- Android: add `android.permission.health.WRITE_DISTANCE` only. iOS: no new permission (the `health` plugin stores the distance on the `HKWorkout` itself, no samples).
- ADR-0018 records the backup-scope change. Public repo: synthetic data only.
- Commands from `apps/mobile/`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`. From the repo root: `python3 -m unittest discover -s tool -p 'test_*.py'`. pgTAP runs on CI (local PostgreSQL 16 if available).
- Commits end with the session's Co-Authored-By / Claude-Session lines.

## Review Focus

1. Process death while an activity is paused: after restart the recovered activity still knows when the pause started, and moving time at finish excludes the whole pause (Task 2 test `recovered paused activity keeps its pause start`).
2. An older payload or a strength workout restored by this build has `activity == null` and keeps exactly its previous fields (Task 3 test `strength payload has no activity key`).
3. Health Connect permission denied for distance: the activity is still saved, without distance, and the receipt is `confirmed` (Task 6 test `saves without distance when distance access is missing`).
4. Deleting an activity that was saved to Health Connect with a distance removes the `<uuid>:distance` record too (Task 6 test `delete removes the distance record`).
5. An activity active when the app opens must open the activity body, not the strength logger, from every resume entry point (Today "Resume", Train banner, watch mirror link) (Task 7 test `resume opens the activity body`).

---

### Task 1: Activity domain model

**Files:**
- Create: `apps/mobile/lib/features/workouts/domain/activity.dart`
- Modify: `apps/mobile/lib/features/workouts/domain/workout_models.dart` (add `activity` to `WorkoutSessionRecord`)
- Test: `apps/mobile/test/workouts/activity_test.dart`

**Interfaces:**
- Produces:
  - `enum ActivityKind { walk, run, cycle, hike, swim, football, cricket, basketball, tennis, badminton, otherSport }` with `final String wire` (`walk`, `run`, `cycle`, `hike`, `swim`, `football`, `cricket`, `basketball`, `tennis`, `badminton`, `other_sport`), `static ActivityKind? fromWire(Object?)`, `String get label` ("Walk", "Run", "Cycle", "Hike", "Swim", "Football", "Cricket", "Basketball", "Tennis", "Badminton", "Other sport"), `bool get isSport`, `bool get canBeIndoor` (false for hike), `bool get canBeOutdoor` (false for swim), `bool get takesDistance` (false for sports), `double get defaultIntensity` (walk 0.5, hike 0.6, cycle 0.7, swim 0.7, run 0.8, every sport 0.8), `double get defaultMuscleEffort` (walk 0.3, hike 0.6, cycle 0.6, swim 0.6, run 0.8, sports 0.8), `List<String> get primaryMuscles`, `List<String> get secondaryMuscles` (names from the `Muscle` vocabulary).
  - Muscles: walk / run: primary quads, hamstrings, glutes, calves; secondary abs. cycle: primary quads, glutes; secondary hamstrings, calves. hike: primary quads, glutes, calves; secondary hamstrings, lowerBack. swim: primary lats, shoulders; secondary triceps, chest, abs. football, basketball, cricket, otherSport: primary quads, hamstrings, glutes, calves; secondary abs. tennis, badminton: primary quads, calves, shoulders; secondary forearms, glutes, obliques.
  - `enum DistanceSource { gps, typed }` with `wire` `gps` / `typed` and `fromWire`.
  - `class ActivitySummary { const ActivitySummary({required this.kind, required this.indoor, this.distanceMeters, this.distanceSource, this.movingSeconds, this.effort}); }` with `int? distanceMeters`, `DistanceSource? distanceSource`, `int? movingSeconds`, `int? effort`, and `String defaultName` (indoor walk "Indoor walk", indoor run "Indoor run", indoor cycle "Indoor cycle", outdoor walk "Outdoor walk", outdoor run "Outdoor run", outdoor cycle "Outdoor cycle", hike "Hike", swim "Pool swim", a sport its label).
  - `const maxActivityDistanceMeters = 1000000;`
  - `WorkoutSessionRecord` gains `final ActivitySummary? activity;` (constructor default null). Null means strength.

- [ ] **Step 1: Write the failing tests** — `wire round-trips every kind`, `fromWire rejects unknown and non-strings`, `hike is outdoor only and swim indoor only`, `sports take no distance`, `default names`, `muscle names are all drawn muscles` (each name passes `muscleFromName` from `lib/features/progress/muscle_recovery.dart`), `strength session has null activity`.
- [ ] **Step 2: Run** `flutter test test/workouts/activity_test.dart` — FAIL (file missing).
- [ ] **Step 3: Implement** `activity.dart` and the `WorkoutSessionRecord.activity` field.
- [ ] **Step 4: Run** the test — PASS; `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(workouts): activity kinds and summary model`.

### Task 2: Storage and the live engine

**Files:**
- Modify: `apps/mobile/lib/features/workouts/data/workout_entities.dart` (`WorkoutSessionEntity`)
- Modify: `apps/mobile/lib/objectbox.g.dart`, `apps/mobile/lib/objectbox-model.json` (codegen)
- Modify: `apps/mobile/lib/features/workouts/domain/live_workout_engine.dart`, `apps/mobile/lib/features/workouts/data/objectbox_live_workout_engine.dart`
- Modify: the three entity-to-record mappers: `lib/features/workouts/data/objectbox_workout_repository.dart` (two sites), `lib/features/progress/data/objectbox_workout_history_repository.dart`
- Test: `apps/mobile/test/workouts/objectbox_live_workout_engine_test.dart` (new group), new `apps/mobile/test/workouts/objectbox_activity_migration_test.dart`

**Interfaces:**
- Consumes: Task 1 types.
- Produces:
  - Entity fields, all nullable or defaulted so old databases open: `String? activityKind`, `bool? activityIndoor`, `int? activityDistanceMeters`, `String? activityDistanceSource`, `int? activityMovingSeconds`, `int? activityEffort`, `int activityPausedMs = 0`, `int? activityPausedAtMs`. Local-only fields: `activityPausedMs`, `activityPausedAtMs`.
  - `ActivitySummary? activitySummaryOf(WorkoutSessionEntity e)` in `objectbox_live_workout_engine.dart` (or a small `activity_entity_mapper.dart` beside it), used by all mappers; an unknown stored kind maps to null activity only if `activityKind` is null, otherwise the session fails closed like unknown statuses (throw `StateError`).
  - `LiveWorkoutEngine.startActivity({required String sessionUuid, required ActivityKind kind, required bool indoor, String? name, required DateTime startedAtUtc, required int originalOffsetMinutes}) -> WorkoutSessionRecord`: same active-session and replay rules as `startWorkout` (exact replay returns the committed session; any other active session throws the same error `startWorkout` throws), name defaults to `ActivitySummary.defaultName`, trimmed, 1-160 runes (`otherSport` requires a name), rejects `indoor` the kind cannot do with `ArgumentError`. Creates the checkpoint like a quick workout. No exercises, no sets, no plan, no program day.
  - `pauseWorkout` / `resumeWorkout` gain a named `DateTime? atUtc` (defaults to `DateTime.now().toUtc()`); for an activity session pause sets `activityPausedAtMs`, resume adds the gap to `activityPausedMs` and clears it. Strength sessions ignore it.
  - `LiveWorkoutEngine.finishActivity(String sessionUuid, {required int expectedRevision, required DateTime finishedAtUtc, int? distanceMeters, int? effort}) -> WorkoutSessionRecord`: same replay/conflict/state checks as `finishWorkout`; throws `StateError` for a strength session; `distanceMeters` must be null or 1..`maxActivityDistanceMeters` and null when `!kind.takesDistance`; `effort` null or 1..10 (`ArgumentError` otherwise). Sets `activityMovingSeconds = max(0, (finish - start - pausedMs - openPause) in whole seconds)`, `activityDistanceSource = typed` when a distance is given, then completes and calls `outbox?.enqueueCompletedInTransaction(uuid)` in the same transaction, as `finishWorkout` does.
  - `finishWorkout` on an activity session throws `StateError` (activities finish only through `finishActivity`).

- [ ] **Step 1: Write the failing tests** in a `group('activities', ...)`: `startActivity creates an empty session with its summary`, `startActivity replay returns the committed session`, `startActivity refuses while another workout is active`, `startActivity rejects an outdoor swim and an indoor hike`, `otherSport needs a name`, `moving time excludes pauses` (start 10:00, pause 10:10, resume 10:20, finish 10:40 → `movingSeconds == 1800`), `finish while paused excludes the open pause`, `recovered paused activity keeps its pause start` (reopen the store between pause and finish), `finishActivity enqueues the outbox entry atomically` (outbox fake sees the uuid), `finishActivity rejects distance for a sport and out-of-range distance and effort`, `finishWorkout refuses an activity`. Migration test: open a store fixture written before these fields (follow `objectbox_duration_migration_test.dart`), existing sessions read with `activity == null`.
- [ ] **Step 2: Run** `flutter test test/workouts/objectbox_live_workout_engine_test.dart test/workouts/objectbox_activity_migration_test.dart` — FAIL.
- [ ] **Step 3: Add entity fields**, run `dart run build_runner build --delete-conflicting-outputs`, check only new property UIDs appear in `objectbox-model.json`.
- [ ] **Step 4: Implement** the engine methods and mappers.
- [ ] **Step 5: Run** the tests — PASS; run `flutter test test/workouts test/progress` — PASS.
- [ ] **Step 6: Commit** `feat(workouts): start, pause and finish activities durably` (include generated files).

### Task 3: Cloud backup, restore and the server

**Files:**
- Modify: `apps/mobile/lib/features/workouts/data/objectbox_workout_outbox.dart` (payload builder near `'exercises': items`)
- Modify: `apps/mobile/lib/features/sync/workout_restore_feed.dart` (`_workoutFields`, parser)
- Modify: `apps/mobile/lib/features/sync/completed_snapshot_writer.dart` (write the summary)
- Check: `apps/mobile/lib/features/sync/workout_conflict_resolution.dart` keeps the summary on a kept conflict copy
- Create: `supabase/migrations/20261129120000_workout_activity.sql`
- Create: `supabase/tests/workout_activity.test.sql`
- Test: `apps/mobile/test/sync/workout_restore_feed_test.dart`, `apps/mobile/test/sync/workout_upload_coordinator_test.dart` (or the outbox payload test that already pins the payload), `apps/mobile/test/sync/objectbox_workout_restore_importer_test.dart`, `apps/mobile/test/sync/workout_conflict_resolution_test.dart`

**Interfaces:**
- Consumes: Task 1 and Task 2.
- Produces: payload key `activity` (only when `activity != null`):
  `{"kind": <wire>, "indoor": <bool>, "distance_meters": <int|null>, "distance_source": "gps"|"typed"|null, "moving_seconds": <int|null>, "effort": <int|null>}` with `"exercises": []`. All six keys always present inside `activity`. `schema_version` stays 1.
- Server rules in `validate_workout_v1` (CREATE OR REPLACE from the latest definition in `20261127090000_workout_origin_beyondrep_watch.sql`, adding `activity` to the allowed workout keys): when present it is an object with exactly those six keys; `kind` in the wire list from Task 1; `indoor` boolean; `distance_meters` null or integer 1..1000000; `distance_source` null exactly when `distance_meters` is null, otherwise `gps` or `typed`, and `gps` only with `indoor = false`; `moving_seconds` null or integer 0..(completed_at - started_at in seconds); `effort` null or integer 1..10; `exercises` must be an empty array; `origin` must be `northstar_phone`. Any violation raises 22023 like the other checks. Header comment: deploy before any build that uploads an activity (manual `supabase-database` job).
- Restore feed rejects a malformed `activity` with `invalid_activity` (one code for all its value errors) and an activity with exercises with `activity_with_exercises`.

- [ ] **Step 1: Write the failing Dart tests**: `strength payload has no activity key` (an existing strength fixture encodes exactly as before), `activity payload carries the summary and empty exercises`, restore `parses an activity`, `rejects an unknown kind / gps indoors / effort 11 / distance 0 with invalid_activity`, `rejects an activity with exercises`, importer `restored activity keeps its summary`, conflict `kept copy keeps the activity`.
- [ ] **Step 2: Write the pgTAP cases** in `workout_activity.test.sql` (copy the harness of `workout_timed_sets.test.sql`): accepts a typed indoor run; accepts outdoor gps (stage 2 shape); rejects each rule above; a strength workout without `activity` still syncs; progress RPC counts the activity as a workout with zero volume.
- [ ] **Step 3: Run** the Dart tests — FAIL. pgTAP: run locally only if PostgreSQL 16 is installed (see how `program_sync.test.sql` was run), else mark "CI only".
- [ ] **Step 4: Implement** payload, parser, snapshot writer and the migration.
- [ ] **Step 5: Run** `flutter test test/sync` — PASS; `python3 -m unittest tool.test_supabase_migration_reconciliation tool.test_repository_layout` — PASS.
- [ ] **Step 6: Commit** `feat(sync): back up and restore activity summaries`.

### Task 4: Keep activities off the watch link

**Files:**
- Modify: `apps/mobile/lib/features/watch/application/phone_live_session.dart` (`_onActive`, `_broadcast`, `_onEnded`)
- Test: the existing phone live session test file under `apps/mobile/test/watch/`

**Interfaces:**
- Consumes: `WorkoutSessionRecord.activity`.
- Produces: no `startWatchApp`, no `session_state` broadcast and no ended state for a session whose `activity != null`; strength behaviour unchanged.

- [ ] **Step 1: Failing test** `an activity never launches or updates the watch` (fake link records no calls across start, pause, finish) and keep the strength launch test green.
- [ ] **Step 2: Run** — FAIL. **Step 3:** implement the gate. **Step 4:** `flutter test test/watch` — PASS.
- [ ] **Step 5: Commit** `feat(watch): keep phone activities off the live link until stage 4`.

### Task 5: Training load, energy and the muscle map

**Files:**
- Modify: `apps/mobile/lib/features/health/domain/training_load.dart` (`loadSessions`, `_intensityOf`)
- Modify: `apps/mobile/lib/features/progress/muscle_recovery.dart` (`MuscleRecovery.fromWorkouts`)
- Test: `apps/mobile/test/health/domain/` training load test file, `apps/mobile/test/progress/muscle_recovery_test.dart`

**Interfaces:**
- Consumes: `ActivitySummary`, `ActivityKind.defaultIntensity`, `defaultMuscleEffort`, muscle lists.
- Produces:
  - `loadSessions`: an activity contributes `minutes = movingSeconds / 60` when `movingSeconds != null`, else elapsed; `intensity = effort / 10` when rated, else `kind.defaultIntensity`. Strength unchanged.
  - Muscle stimulus of an activity: `s = min(minutes, 120) / 6 * w`, where `w` is the strength RPE banding applied to effort (8+ 1.0, 6-7 0.75, below 6 0.5) or `kind.defaultMuscleEffort` when unrated; each primary muscle gets `s`, each secondary `secondaryMuscleWeight * s`, through the same fine path (`/10`, clamp, windows, fade) as catalogue exercises.

- [ ] **Step 1: Failing tests**: load `activity uses moving time` (120 min elapsed, 90 moving → 90), `rated activity intensity is effort / 10`, `unrated walk uses 0.5`; muscles `45 minute unrated run loads legs 0.6` (45/6*0.8 = 6 → 0.6 on quads, 0.3 on abs), `60 minute walk loads legs 0.3`, `long walk is capped at 120 minutes`, `swim loads lats and shoulders`, `strength numbers unchanged` (existing tests untouched and green).
- [ ] **Step 2: Run** — FAIL. **Step 3:** implement. **Step 4:** `flutter test test/health test/progress` — PASS.
- [ ] **Step 5: Commit** `feat(health): activities count in training load and the muscle map`.

### Task 6: Save activities to Apple Health / Health Connect

**Files:**
- Modify: `apps/mobile/lib/features/health/domain/workout_health_export.dart` (`ExportCandidate`), `apps/mobile/lib/features/health/data/workout_health_exporter.dart` (`_candidates`, record build), `apps/mobile/lib/features/health/data/health_workout_writer.dart` (`HealthWorkoutRecord`, `write`, `delete`, `_types`, `_access`, new access check)
- Modify: `apps/mobile/android/app/src/main/AndroidManifest.xml` (`WRITE_DISTANCE`), `tool/test_android_health_permissions.py`
- Modify: where the "Save workouts" switch asks for access (find the `requestAccess` caller in `lib/features/health/application/`)
- Test: `apps/mobile/test/health/health_workout_writer_test.dart`, `apps/mobile/test/health/workout_health_exporter_test.dart`, `apps/mobile/test/health/workout_health_export_controller_test.dart`

**Interfaces:**
- Consumes: `ActivitySummary`.
- Produces:
  - `ExportCandidate` and `HealthWorkoutRecord` gain `ActivitySummary? activity`.
  - `HealthWorkoutActivityType healthTypeOf(ActivitySummary? a, {required bool isIos})`: null → current strength types; walk → WALKING; run → indoor RUNNING_TREADMILL else RUNNING; cycle → indoor BIKING_STATIONARY on Android, BIKING on iOS (indoor flag in metadata); hike → HIKING; swim → SWIMMING_POOL; football → SOCCER; cricket → CRICKET; basketball → BASKETBALL; tennis → TENNIS; badminton → BADMINTON; otherSport → OTHER. Verify each value is in the plugin's per-platform supported list (`health-14.0.0/lib/src/writing/workout_activity_types.dart`) and pin the table in a test.
  - iOS `WorkoutMetadata.indoorWorkout` = `activity?.indoor ?? true`; Android `title` stays the workout name.
  - `totalDistance` = `distanceMeters` when present and (iOS, or Android with distance access); otherwise omitted.
  - `HealthWorkoutWriter.hasDistanceWriteAccess() -> Future<bool>` (Android: `DISTANCE_DELTA` write granted; iOS: true) and `requestAccess` adds `DISTANCE_DELTA` READ_WRITE on Android.
  - Asked once more: a per-account flag `distanceAccessAsked` stored next to the "Save workouts" switch. When the switch is on, the flag is false, and an activity with a distance is about to be written, the controller (foreground) requests access once and sets the flag, whatever the answer. Turning the switch on for the first time asks for distance in the same request.
  - `delete` on Android also deletes `HealthDataType.DISTANCE_DELTA` by client record id `<uuid>:distance`, ignoring "not found".
  - Watch dedup, receipts, retry and the strength write stay as they are.

- [ ] **Step 1: Failing tests**: `health type table` (all kinds, both platforms), `indoor run writes treadmill on Android`, `writes distance and indoor metadata on iOS`, `saves without distance when distance access is missing` (receipt confirmed), `asks for distance once` (second activity does not ask again; denied still saves), `delete removes the distance record`, `strength write unchanged`. Python: guard expects `WRITE_DISTANCE`.
- [ ] **Step 2: Run** `flutter test test/health` and `python3 -m unittest tool.test_android_health_permissions` — FAIL.
- [ ] **Step 3: Implement**; add the manifest permission.
- [ ] **Step 4: Run** both — PASS.
- [ ] **Step 5: Commit** `feat(health): save activities with their type and distance`.

### Task 7: Train, the activity screen and history

**Files:**
- Create: `apps/mobile/lib/features/train/start_activity.dart` (type sheet + start action), `apps/mobile/lib/features/train/activity_session_body.dart` (live body + finish sheet)
- Modify: `apps/mobile/lib/features/train/train_page.dart` (a "Start activity" button below "Quick workout" in the start card, and a text button beside "Quick workout" in the program variant), `apps/mobile/lib/features/train/active_workout_page.dart` (render `ActivitySessionBody` when the active session has an activity), `apps/mobile/lib/features/train/active_workout_state.dart` (activity actions)
- Modify: `apps/mobile/lib/features/progress/progress_page.dart` (`_SessionSummaryCard`: activity facts), `apps/mobile/lib/features/progress/workout_history_detail_page.dart` (activity summary, no exercise list, delete kept), Today's Workouts tile if it reads exercises
- Test: `apps/mobile/test/train/start_activity_test.dart`, `apps/mobile/test/train/activity_session_widget_test.dart`, `apps/mobile/test/progress/activity_history_test.dart`

**Interfaces:**
- Consumes: Task 2 engine methods; `activeWorkoutProvider`.
- Produces / UI decisions:
  - Type sheet (`showNsSheet`): chips Walk, Run, Cycle, Swim, Sport (Hike hidden in stage 1); for Walk/Run/Cycle the stage-1 sheet starts the indoor variant directly (outdoor arrives in stage 2, so no Outdoor/Indoor choice yet); Sport shows the six sports, "Other sport" shows an `NsTextField` for the name. Start pushes `/train/workout`.
  - Live body: name, elapsed time (ticking each second from `startedAtUtc` minus paused time, from the stored fields, not a frame counter), moving time, Pause / Resume, Finish, Discard (existing confirm). Reduced motion: no animated ring. Text scaling to 200% without overflow.
  - Finish sheet: distance in km (`NsTextField`, decimal, optional, only when `kind.takesDistance`; "Pool length × lengths" is not in stage 1), effort 1-10 chips (optional), Save. Save calls `finishActivity`; the saved state shows only after it returns.
  - History row: activity label tag, duration, distance ("5.20 km" or "—"), pace for walk/run ("6:15 /km") or speed for cycle ("24.0 km/h") or per 100 m for swim ("2:05 /100 m"), only when a distance exists. Detail: the same facts plus moving time and effort; no edit, delete works through the existing path.
  - Pure formatters in `lib/features/workouts/domain/activity_format.dart`: `String formatDistanceKm(int? meters)`, `String? formatPace(ActivitySummary a)`.

- [ ] **Step 1: Failing tests**: `train shows Start activity`, `sheet starts an indoor run`, `other sport needs a name`, `resume opens the activity body` (from Today Resume and the Train banner), `pause and resume update the time`, `finish saves distance and effort`, `sport finish has no distance field`, `history shows distance and pace`, `missing distance shows a dash`, formatter unit tests (`5200 → "5.20 km"`, 1800 s over 5000 m run → `"6:00 /km"`, cycle 3600 s 24000 m → `"24.0 km/h"`, swim 1500 m in 1875 s → `"2:05 /100 m"`), large text and dark mode goldens or overflow checks following `train_header_text_scale_test.dart`, tablet layout through `train_wide_layout_test.dart` pattern.
- [ ] **Step 2: Run** — FAIL. **Step 3:** implement. **Step 4:** `flutter test test/train test/progress test/today test/design_kit_guard_test.dart test/plan_wording_guard_test.dart test/energy_wording_guard_test.dart` — PASS.
- [ ] **Step 5: Commit** `feat(train): start and log activities from the phone`.

### Task 8: ADR, docs and full verification

**Files:**
- Create: `docs/adr/0018-phone-activities.md` (activities are completed workouts and join the backup as a summary; routes phone-only; no calories or heart rate; distance write permission; watch follows in stage 4; programs untouched)
- Modify: `docs/ROADMAP.md`, `docs/RELEASE.md` (stage 1 device rows: start/pause/finish an indoor run and a swim, Apple Health shows type and distance, Health Connect distance permission prompt and denied path, delete follows, restore on a second phone, energy and muscle map move), `docs/HEALTH_DATA.md` (export section: activity types, distance), `docs/CLOUD_SYNC.md` and `docs/SYNC_PROTOCOL.md` (`activity` object), `AGENTS.md` data ownership line for Supabase (completed phone activities' summaries), `CLAUDE.md` project state (one bullet: implemented in source, not released or device-verified)

- [ ] **Step 1:** write the ADR and docs.
- [ ] **Step 2: Run** from `apps/mobile/`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test` — all PASS; from the root `python3 -m unittest discover -s tool -p 'test_*.py'` — PASS. Record counts.
- [ ] **Step 3:** `git status` shows no unexpected files; commit `docs: ADR-0018 phone activities and stage 1 docs`.
