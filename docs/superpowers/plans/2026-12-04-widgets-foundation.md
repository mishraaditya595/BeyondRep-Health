# Widgets foundation (issue #83, PR 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A tested, documented widget snapshot (contract, Dart builder, publisher, Android store, tap links) that PRs 2 to 4 render natively, with no visible widget yet.

**Architecture:** Pure Dart builder turns existing provider values into a `widget_snapshot/v1` JSON document; a publisher in the signed-in scope (modelled on `WatchSyncController`) sends it over `MethodChannel('beyondrep/widgets')`; Android writes it atomically to `noBackupFilesDir/widgets/snapshot.json`; iOS answers `notImplemented` for the store until PR 3. Taps arrive as `beyondrep://open/...` URIs over the same channel and are mapped to go_router paths by an allowlist.

**Tech Stack:** Flutter 3.47.7 (Riverpod 3, go_router 16), Kotlin (FlutterFragmentActivity), Swift (UIScene app), Python `jsonschema` contract tests.

**Spec:** `docs/superpowers/specs/2026-12-04-widgets-foundation-design.md`; policy `docs/adr/0024-widget-snapshot-on-device.md`.

## Global Constraints

- `schema_version` is 1; other versions rejected; unknown keys rejected at every level (Python schema `additionalProperties: false`, Dart and later Kotlin/Swift decoders).
- A missing value is an absent key, never 0 and never `null`.
- UTC times as ISO-8601 with exactly 3 fractional digits and `Z` (reuse the `_utc` style in `watch_snapshots.dart`); local dates `YYYY-MM-DD`.
- Serialized snapshot ≤ 8192 bytes (UTF-8).
- `account_key` = `watchAccountKey(userId)` (64 lowercase hex).
- Week starts Sunday (`progress_overview.dart` `weekDays`).
- No new Flutter dependency, no Glance/WidgetKit, no `codemagic.yaml`, ObjectBox, Supabase or `watch_link` change.
- Never log values; on error log `runtimeType` only.
- No user-visible strings in PR 1. If any appear, the wording guards (`plan_wording_guard_test.dart`, `routine_wording_guard_test.dart`, `energy_wording_guard_test.dart`) must pass.
- Synthetic data only in fixtures and tests.
- Commits end with the session attribution lines given to the orchestrator.

## Review Focus

1. Sign-out or account switch while a publish is in flight: the old account's JSON must never land after `clear()`. Test in Task 6 (`publish after dispose is dropped`).
2. Health overview from yesterday (phone left open overnight): no health value of yesterday in today's snapshot. Test in Task 3 (`overview read yesterday gives no health block`).
3. A crafted `beyondrep://` link from another app (extra keys, `..`, foreign plan id, uppercase host): must land on `/today` or `/train`, never anywhere else. Tests in Task 4.
4. `expires_at_utc` on a DST change day (local midnight is 23 or 25 hours away). Test in Task 3 using a fixed-offset-free computation (`DateTime(y, m, d + 1)` local → `.toUtc()`).
5. Recovery / muscle groups large enough to break the 8 KB cap. Test in Task 3 (`trims to the byte cap`).

---

## File map

| File | Responsibility |
| --- | --- |
| `contracts/widget_snapshot/v1/snapshot.schema.json` | Source of truth for the snapshot |
| `contracts/widget_snapshot/v1/README.md` | Rules the schema cannot express, native storage notes (Android path, iOS App Group plan, `.privacySensitive()`), destinations table |
| `contracts/widget_snapshot/v1/fixtures/{valid,invalid}/*.json` | Synthetic fixtures |
| `tool/test_widget_snapshot_contract.py` | Schema + cross-field + byte-cap checks |
| `apps/mobile/lib/features/widgets/domain/widget_snapshot.dart` | Model, `toJson`, `fromJson` (validating) |
| `apps/mobile/lib/features/widgets/application/widget_snapshot_builder.dart` | Pure builder |
| `apps/mobile/lib/features/widgets/application/widget_destination.dart` | URI → route allowlist |
| `apps/mobile/lib/features/widgets/data/widget_store.dart` | `WidgetStore` interface, channel implementation |
| `apps/mobile/lib/features/widgets/application/widget_publisher.dart` | Publisher, provider, `WidgetSnapshotHost`, `WidgetLinkHost` |
| `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/WidgetBridge.kt` | Android store + link delivery |
| `apps/mobile/ios/Runner/WidgetLinkBridge.swift` | iOS link delivery; store methods `notImplemented` |
| `apps/mobile/test/widgets/*_test.dart` | Dart tests |
| `tool/test_widget_platform_config.py` | Manifest scheme, Info.plist URL type, `noBackupFilesDir` path |

---

### Task 1: Contract `widget_snapshot/v1`

**Files:**
- Create: `contracts/widget_snapshot/v1/snapshot.schema.json`, `README.md`, `fixtures/valid/{full,training_only,no_program,watch_session,energy_learning}.json`, `fixtures/invalid/{schema_version_2,unknown_top_key,unknown_health_key,energy_score_101,steps_negative,recovery_nine_groups,day_counts_six,expires_before_generated,health_without_connection,account_key_short,null_value,over_byte_cap}.json`
- Create: `tool/test_widget_snapshot_contract.py`
- Modify: `docs/REPOSITORY_LAYOUT.md:12` (add `widget_snapshot/v1`), `tool/test_repository_layout.py` only if it enumerates contract folders (it lists files near line 51; add `contracts/widget_snapshot/v1/snapshot.schema.json`).

**Interfaces:**
- Produces the JSON shape every later task uses. Exact keys (all snake_case):
  - top: `schema_version` (const 1), `account_key` (`^[0-9a-f]{64}$`), `generated_at_utc`, `local_date`, `expires_at_utc`, `units` `{load: "kg"|"lb"}`, `locale_hints` `{uses_24h: bool}`, `training` (required), `health` (optional).
  - `training`: `active_session?` `{source: "phone"|"watch", kind: "strength"|"activity", title (1..60 code points), started_at_utc, paused?: bool}`; `next_workout?` `{program_uuid, plan_uuid (uuid strings), program_title (1..60), workout_title (1..60), position (1..30), round_length (1..30), exercise_count (0..60), set_count (0..600), muscle_groups? (1..4 strings, 1..24 code points)}`; `week` (required) `{week_start_local_date, workouts_done (0..99), target? (1..30), day_counts (exactly 7 ints 0..20), training_minutes (0..10080), volume? (int ≥1, in `units.load`), streak_weeks (0..520)}`; `recovery?` (1..8 items `{group (1..24), load_milli (0..1000), recovered: bool}`); `latest_workout?` `{title (1..60), finished_local_date, duration_minutes (0..1440), set_count (0..600)}`.
  - `health`: `connection` (const `"connected"`), `stale?` (const true), `energy?` either `{score 0..100, band "good"|"fair"|"low", headline (1..24), as_of_utc}` or `{learning_days_left 1..30}` (`oneOf`), `sleep?` `{asleep_minutes 0..1440, score? 0..100, deep_minutes?, rem_minutes?, core_minutes? (0..1440)}`, `heart?` `{resting_bpm? 25..250, hrv_ms? 1..500}` with `minProperties: 1`, `activity?` `{steps? 0..200000, active_kcal? 0..20000}` with `minProperties: 1`, `body?` `{weight_kg (number 20..400), measured_local_date}`.
  - Cross-field (Python `cross_field_errors`, Dart `fromJson`): `expires_at_utc` > `generated_at_utc`; `week.week_start_local_date` ≤ `local_date` < week start + 7 days and is a Sunday; `next_workout.position` ≤ `round_length`; UTF-8 size ≤ 8192.

- [ ] **Step 1: Write the fixtures and the failing test** `tool/test_widget_snapshot_contract.py` with `test_valid_fixtures_pass`, `test_invalid_fixtures_fail` (each invalid fixture must fail schema or cross-field, and the README lists which rule each breaks), `test_fixtures_are_synthetic` (no `@` characters, account keys are repeated-digit keys like `"a"*64`), `test_no_zero_placeholders` (walk valid fixtures: no value is `null`). Copy the loader/`Draft202012Validator` + `format_checker` pattern from `tool/test_watch_link_contract.py`.
- [ ] **Step 2: Run** `python3 -m unittest tool.test_widget_snapshot_contract` from the repository root. Expected: FAIL (schema file missing).
- [ ] **Step 3: Write `snapshot.schema.json`** (Draft 2020-12, `$id` `https://contracts.beyondrep.invalid/widget_snapshot/v1/snapshot.schema.json`) and `README.md` (source-of-truth line, rules above, the destinations table from the spec, Android path `noBackupFilesDir/widgets/snapshot.json`, iOS plan from the spec, "health values hidden when locked").
- [ ] **Step 4: Run** the same command. Expected: PASS. Also run `python3 -m unittest tool.test_repository_layout`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(widgets): widget_snapshot v1 contract and fixtures (#83)`.

### Task 2: Dart model `WidgetSnapshot`

**Files:**
- Create: `apps/mobile/lib/features/widgets/domain/widget_snapshot.dart`
- Test: `apps/mobile/test/widgets/widget_snapshot_test.dart`

**Interfaces:**
- Consumes: Task 1 fixtures at `../../contracts/widget_snapshot/v1/fixtures/` (path relative to `apps/mobile`, as `test/watch/live_watch_workout_test.dart` does).
- Produces:
  - `class WidgetSnapshot { final String accountKey; final DateTime generatedAtUtc; final String localDate; final DateTime expiresAtUtc; final String loadUnit; final bool uses24h; final WidgetTraining training; final WidgetHealth? health; Map<String, Object?> toJson(); String encode(); static WidgetSnapshot fromJson(Map<String, Object?> json); }` — `fromJson` throws `FormatException` on any schema or cross-field violation.
  - Value classes `WidgetTraining`, `WidgetActiveSession`, `WidgetNextWorkout`, `WidgetWeek`, `WidgetRecoveryGroup`, `WidgetLatestWorkout`, `WidgetHealth`, `WidgetEnergy` (score/band/headline/asOfUtc, or `learningDaysLeft`), `WidgetSleep`, `WidgetHeart`, `WidgetActivity`, `WidgetBody`; all `@immutable` with `==`/`hashCode` (needed by the publisher's unchanged check — or compare `encode()` strings; choose one and keep it).
  - `const widgetSnapshotMaxBytes = 8192;`

- [ ] **Step 1: Write failing tests:** `every valid fixture round-trips` (`fromJson(f).toJson()` deep-equals `f`), `every invalid fixture except over_byte_cap throws FormatException`, `encode() of over-cap snapshot throws StateError`, `toJson omits absent values` (a `WidgetHeart(restingBpm: 52)` has no `hrv_ms` key).
- [ ] **Step 2: Run** `cd apps/mobile && flutter test test/widgets/widget_snapshot_test.dart`. Expected: FAIL (import missing).
- [ ] **Step 3: Implement** the model. `encode()` = `jsonEncode(toJson())`, throws `StateError` above `widgetSnapshotMaxBytes` (the builder trims first). Strict decoding: reject unknown keys and wrong types.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(widgets): Dart widget snapshot model (#83)`.

### Task 3: Pure builder

**Files:**
- Create: `apps/mobile/lib/features/widgets/application/widget_snapshot_builder.dart`
- Test: `apps/mobile/test/widgets/widget_snapshot_builder_test.dart`

**Interfaces:**
- Consumes: `WidgetSnapshot` and value classes (Task 2); `buildHealthSnapshot` and `watchLoadUnit` from `features/watch/application/watch_snapshots.dart` (reuse for every health value except weight, so the "today only" rules exist once); `weekOverview`, `monthConsistency`, `weekDays`, `finishedSessions` from `features/progress/domain/progress_overview.dart`; `sessionsPerDay` from `features/today/today_overview.dart`; `MuscleRecovery` (`groups`, `recoveredBelow`) from `features/progress/muscle_recovery.dart`; `ProgramRoutineView` from `features/programs/application/program_providers.dart`; `currentEnergy`, `HealthOverview`, `BodyOverview` from `features/health/application/health_overview.dart`.
- Produces:

```dart
class WidgetActiveInput { // what the publisher reads from activeWorkoutProvider / phoneLiveSessionProvider
  const WidgetActiveInput({required this.source, required this.kind, required this.title, required this.startedAtUtc, this.paused});
  final String source; // 'phone' | 'watch'
  final String kind;   // 'strength' | 'activity'
  final String title; final DateTime startedAtUtc; final bool? paused;
}

WidgetSnapshot buildWidgetSnapshot({
  required String accountKey,
  required DateTime localNow,          // device local time
  required DateTime nowUtc,
  required bool uses24h,
  required WorkoutHistorySnapshot history,
  required ProgramRoutineView? routine,
  required List<ExerciseRecord> exercises, // library exercises, for muscle groups of the next workout
  required WidgetActiveInput? active,
  required MuscleRecovery recovery,
  required HealthOverview? overview,     // null = health not connected
  required bool healthStale,             // hasStaleEnergy || hasStaleReadiness
});
```

Rules (each one a test):
- `next_workout` from `routine.nextPlan`: titles from `routine.program` and the plan `name`, `position` = 1-based index of the plan in `routine.plans`, `round_length` = `routine.plans.length`, `exercise_count` = plan exercises, `set_count` = sum of `targetSets`, `muscle_groups` = first 4 distinct primary groups of those exercises (omit key when none). Absent when `routine` or `nextPlan` is null.
- `week.target` = `routine.plans.length` when a program is active and non-empty, else absent. `workouts_done` = `weekOverview(...).sessions` restricted to BeyondRep sessions (pass `outside: const []`). `day_counts` = `sessionsPerDay` for the 7 days of `weekDays(today)`. `training_minutes` = `weekOverview(...).workoutTime.inMinutes`. `volume` = `volumeGramReps` converted to the load unit, rounded (kg: /1000; lb: /453.59237), absent when null. `streak_weeks` = `monthConsistency(...).weekStreak`.
- `recovery`: groups with `load > 0`, highest load first, at most 8; `load_milli` = `(load*1000).round()`; `recovered` = `load < recoveredBelow`. Absent when none.
- `latest_workout`: newest finished BeyondRep session.
- `health`: absent when `overview == null`. Otherwise `connection: connected`, `stale: true` iff `healthStale`. Map `buildHealthSnapshot(...)`'s output: `readiness` → `energy` (score, band, headline capped to 24 code points, `as_of_utc` = snapshot `asOfUtc`); when energy is absent and `currentEnergy(overview, localNow)?.start.result` is `ReadinessNotReady` with a non-null `daysUntilBaseline` (clamped 1..30), `{learning_days_left: daysUntilBaseline}`; otherwise omit `energy`; sleep, `resting_bpm`, `hrv_ms`, `steps`, `active_kcal` copied. `body` from `overview.body` latest `weight` with its own day (may be older than today).
- `expires_at_utc` = `DateTime(localNow.year, localNow.month, localNow.day + 1).toUtc()`.
- Size cap: if `encode()` would exceed the cap, drop `recovery` items from the lowest load, then `next_workout.muscle_groups`, then `latest_workout`.

- [ ] **Step 1: Write failing tests** with synthetic records (reuse the record builders in `test/watch/watch_snapshots_test.dart` or `test/progress/` helpers if they exist): `next workout from the routine`, `no program gives no next_workout and no target`, `empty routine gives target absent`, `week counts BeyondRep sessions Sunday to Saturday`, `volume absent without loaded sets`, `volume in lb when the unit is lb`, `recovery sorted, capped at 8, recovered flag at 0.1`, `health null gives no health block`, `overview read yesterday gives no health block` (Review Focus 2), `missing steps is absent not zero`, `stale flag`, `weight keeps its own date`, `expires at next local midnight across DST` (Review Focus 4: set `TZ`-independent by asserting `expiresAtUtc == DateTime(y,m,d+1).toUtc()` for a spring-forward date), `trims to the byte cap` (Review Focus 5), `watch session becomes active_session source watch`.
- [ ] **Step 2: Run** `flutter test test/widgets/widget_snapshot_builder_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** `buildWidgetSnapshot` with the rules above. No provider, store or platform access.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(widgets): build the widget snapshot from existing domain code (#83)`.

### Task 4: Tap destinations

**Files:**
- Create: `apps/mobile/lib/features/widgets/application/widget_destination.dart`
- Test: `apps/mobile/test/widgets/widget_destination_test.dart`

**Interfaces:**
- Produces: `String widgetRouteFor(Uri uri, {required String? nextPlanUuid, required bool hasPhoneSession, required bool hasWatchSession})` returning a go_router location. Uses `liveWatchWorkoutRoute` for the watch case.

Mapping (exact): scheme `beyondrep`, host `open`, path segments as in the spec table. `today`→`/today`; `train`→`/train`; `workout/next` with exactly one query key `id` equal to `nextPlanUuid`→`/today`, otherwise `/train`; `workout/active`→`/train/workout` if `hasPhoneSession`, else `liveWatchWorkoutRoute` if `hasWatchSession`, else `/train`; `progress`→`/progress`; `recovery`→`/progress`; `health`→`/health`; `health/energy`→`/health/readiness`; `health/sleep|heart|activity|body`→`/health/<same>`. Anything else (other scheme or host, case differences, extra or missing query keys where not allowed, extra path segments, fragments, user info, port) → `/today`.

- [ ] **Step 1: Write failing tests**, one per row plus Review Focus 3: `foreign plan id goes to train`, `extra query key goes to today`, `dot segments go to today` (`beyondrep://open/../health`), `uppercase host goes to today`, `https scheme goes to today`, `query on today goes to today` (allowed: still `/today`), `health/energy with id goes to today`.
- [ ] **Step 2: Run** `flutter test test/widgets/widget_destination_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** with exact segment-list matching (no string prefix checks).
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(widgets): allowlisted widget tap destinations (#83)`.

### Task 5: Store and native bridges

**Files:**
- Create: `apps/mobile/lib/features/widgets/data/widget_store.dart`, test `apps/mobile/test/widgets/widget_store_test.dart`
- Create: `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/WidgetBridge.kt`; Modify: `MainActivity.kt` (create the bridge in `configureFlutterEngine` like `WeightWriter`; forward the launch intent and `onNewIntent`), `android/app/src/main/AndroidManifest.xml` (intent filter on `MainActivity`: `VIEW`, `DEFAULT` (no `BROWSABLE`), `<data android:scheme="beyondrep" android:host="open"/>`)
- Note: as built, the iOS bridge lives in `SceneDelegate.swift` itself; there is no `WidgetLinkBridge.swift`.
- Create: `apps/mobile/ios/Runner/WidgetLinkBridge.swift` (add to `Runner.xcodeproj` build phase); Modify: `SceneDelegate.swift` (`scene(_:willConnectTo:options:)` `urlContexts` and `scene(_:openURLContexts:)`), `AppDelegate.swift` (register the channel where the other channels are registered), `Info.plist` (`CFBundleURLTypes` with scheme `beyondrep`, name `in.beyondrep.app.open`)
- Create: `tool/test_widget_platform_config.py`

**Interfaces:**
- Produces (Dart):

```dart
abstract interface class WidgetStore {
  Future<void> publish(String json); // no-op once the platform said notImplemented
  Future<void> clear();
  Future<String?> takeLaunchLink();  // the URI that opened the app, once
  Stream<String> get links;          // URIs while running
}
class MethodChannelWidgetStore implements WidgetStore { /* channel 'beyondrep/widgets' */ }
final widgetStoreProvider = Provider<WidgetStore>((ref) => MethodChannelWidgetStore.shared);
```

- Channel methods (Dart → native): `publish` (arg: JSON string), `clear`, `takeLaunchLink` (returns string or null). Native → Dart: `link` (arg: URI string).
- Android: `publish` writes `noBackupFilesDir/widgets/snapshot.json.tmp` then `renameTo` the final file (same directory), on a background thread, replying on the main thread; `clear` deletes both; neither returns file content. Only URIs with scheme `beyondrep` and host `open` are forwarded (Dart re-validates). `takeLaunchLink` returns and forgets the stored launch URI.
- iOS: `publish` and `clear` reply `FlutterMethodNotImplemented`; `takeLaunchLink`/`link` as Android.

- [ ] **Step 1: Write failing tests:** Dart `widget_store_test.dart` with `TestDefaultBinaryMessengerBinding` mock handler: `publish sends the json`, `notImplemented makes later publishes no-ops without calling the channel`, `clear is sent even after notImplemented on publish` (iOS answers notImplemented for both; then clear is a no-op too — assert no exception), `PlatformException is swallowed`, `links stream emits native link calls`. Python `tool/test_widget_platform_config.py`: `manifest has the beyondrep open intent filter on MainActivity`, `Info.plist has the beyondrep URL scheme`, `WidgetBridge writes under noBackupFilesDir with temp then rename` (string checks on the Kotlin source, as other tool tests do).
- [ ] **Step 2: Run** `flutter test test/widgets/widget_store_test.dart` and `python3 -m unittest tool.test_widget_platform_config`. Expected: FAIL.
- [ ] **Step 3: Implement** Dart store, Kotlin bridge, Swift bridge, manifest and plist entries.
- [ ] **Step 4: Run** both. Expected: PASS. Also `python3 -m unittest tool.test_android_health_permissions tool.test_ios_privacy_strings tool.test_location_permissions` (must still pass). Kotlin and Swift compile only on GitHub CI (`mobile_ci` debug APK, `watchos_smoke` iOS); note that in the PR.
- [ ] **Step 5: Commit** `feat(widgets): widget store channel, Android snapshot file and beyondrep links (#83)`.

### Task 6: Publisher, hosts and clears

**Files:**
- Create: `apps/mobile/lib/features/widgets/application/widget_publisher.dart`
- Modify: `apps/mobile/lib/features/account/account_gate.dart` (wrap inside `WatchSyncHost`: `WidgetSnapshotHost(child: WidgetLinkHost(child: ...))`), `apps/mobile/lib/main.dart` (`onAccountDeleted` also calls `MethodChannelWidgetStore.shared.clear()`; after `controller.restore()`, if `controller.userId == null` call `clear()` and `takeLaunchLink()` and drop the link)
- Test: `apps/mobile/test/widgets/widget_publisher_test.dart`, `apps/mobile/test/widgets/widget_link_host_test.dart`

**Interfaces:**
- Consumes: Tasks 2 to 5; `accountAuthControllerProvider`, `watchAccountKey`, `completedWorkoutHistoryProvider`, `programRoutineProvider`, `trainLibraryProvider`, `activeWorkoutProvider`, `liveWatchWorkoutProvider` (watch-led live session), `muscleRecoveryProvider`, `healthOverviewProvider`, `hasStaleEnergy`, `hasStaleReadiness`, `localNowProvider`, `wallClockProvider`.
- Produces: `class WidgetPublisher { WidgetPublisher(Ref ref); void dispose(); }`, `final widgetPublisherProvider = Provider<WidgetPublisher>(...)` with `ref.onDispose`, `class WidgetSnapshotHost extends ConsumerWidget`, `class WidgetLinkHost extends ConsumerStatefulWidget` (on first build calls `takeLaunchLink`, listens to `links`, maps with `widgetRouteFor` and calls `GoRouter.of(context).go`; if no router is in context yet, retries after the first frame).

Behaviour (each a test, using a fake `WidgetStore` that records calls):
- Listens to every input above plus `AppLifecycleListener(onResume:)`; debounce 2 s with a `Timer` (fake async in tests); one publish for a burst.
- Skips when the history is loading or errored, or the health overview is loading (keep the earlier file).
- Skips when the encoded JSON equals the last published JSON.
- `dispose()` (signed-in scope ends: sign-out, account switch): cancels the timer, sets disposed, calls `clear()`. A publish whose build started before dispose must not call `publish` after `clear()` (Review Focus 1: `publish after dispose is dropped`).
- Start for a user whose key differs from the last key seen in this process: `clear()` before the first publish.
- `overview == null` or health disconnected → no `health` block (from the builder).
- Exceptions from the builder or store are caught; `debugPrint('widget publish failed: ${e.runtimeType}')`.

- [ ] **Step 1: Write failing tests** for each behaviour line above, plus `WidgetLinkHost`: `launch link opens health sleep`, `running link to unknown destination opens today`.
- [ ] **Step 2: Run** `flutter test test/widgets/`. Expected: FAIL.
- [ ] **Step 3: Implement** publisher, hosts, `account_gate.dart` and `main.dart` changes.
- [ ] **Step 4: Run** `flutter test test/widgets/ test/watch/watch_sync_controller_test.dart test/account/` (account gate tests may live elsewhere: run whatever `grep -rl AccountGate test` finds). Expected: PASS.
- [ ] **Step 5: Commit** `feat(widgets): publish the widget snapshot and open widget links (#83)`.

### Task 7: Docs and full verification

**Files:**
- Modify: `docs/adr/0008-daily-health-summary-reads.md`, `0009-health-insights-trends.md`, `0013-energy-score.md` (one line each under the status: "Amended by ADR-0024 for the widget snapshot."), `docs/HEALTH_DATA.md` (short "Widget snapshot (ADR-0024)" paragraph), `docs/PRIVACY_POLICY_INPUTS.md` (health summaries are shown in on-device widgets; stored on device, never uploaded), `docs/ROADMAP.md` (issue #83 PR 1 implemented in source), `docs/RELEASE.md` (new section "Widgets foundation (#83 PR 1)": device checks `adb shell am start -a android.intent.action.VIEW -d beyondrep://open/health/sleep in.beyondrep.app` opens Sleep; `xcrun simctl openurl booted beyondrep://open/train` opens Train; a crafted link `beyondrep://open/../x` opens Today; signed out a link opens sign-in then Today; after sign-out `run-as in.beyondrep.app ls no_backup/widgets` shows no snapshot; snapshot updates after finishing a workout). ADR-0024 status line: "implemented in source (PR 1 foundation)".

- [ ] **Step 1: Edit the docs.**
- [ ] **Step 2: Run, from `apps/mobile`:** `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`. Expected: format clean, no analyzer issues, all tests pass. From the root: `python3 -m unittest discover -s tool -p 'test_*.py'`. Expected: OK.
- [ ] **Step 3: Commit** `docs(widgets): ADR-0024 amendments, privacy inputs, roadmap and device checks (#83)`.
