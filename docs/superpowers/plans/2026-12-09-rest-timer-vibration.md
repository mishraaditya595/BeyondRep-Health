# Rest Timer Vibration Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A light buzz 10 s before rest ends and a stronger buzz at zero, on exactly one device: the phone (open, background or locked) or the Apple Watch / Wear OS watch that runs or follows the workout.

**Architecture:** A pure Dart rule turns the rest deadline into two alert times and decides whether the phone alerts at all. A Riverpod controller buzzes in-app while the phone is in the foreground and hands the same two times to a native method channel (`beyondrep/rest_alerts`) that schedules local notifications while it is not. Each watch extends its existing one-pulse rest haptic to two pulses and uses it in its phone-follower screen too.

**Tech Stack:** Flutter 3.47.7 / Riverpod 3 / SharedPreferences; Swift (UserNotifications, WatchKit, BeyondRepWatchCore); Kotlin (AlarmManager, NotificationManager, Wear Vibrator).

**Spec:** `docs/superpowers/specs/2026-12-09-rest-timer-vibration-design.md`

## Global Constraints

- Warning at **10 s left**; end buzz at **0 s**. A rest whose deadline is 10 s or less away when scheduled gets only the end buzz. A deadline already more than 5 s past when first seen gets nothing.
- Notification texts, exactly: warning title `Rest ends in 10 s`, end title `Rest over, next set`. No body with workout values, exercise names or health data.
- Phone setting: label `Rest timer vibration`, subtitle `Buzz 10 s before rest ends and when it ends.`, SharedPreferences key `rest_vibration_enabled`, default `true`. Controls the phone only.
- No new pub, CocoaPods, Swift package or Gradle dependency. No contract, `contracts/` or watch link revision change.
- Android adds only `android.permission.SCHEDULE_EXACT_ALARM` (`POST_NOTIFICATIONS` already exists). Without exact alarms: `setAndAllowWhileIdle` fallback plus the Android-only hint `Allow "Alarms & reminders" so the buzz isn't late.` with button `Allow`.
- Use the component kit only (`NsSwitchRow`, existing buttons); no raw `SnackBar`/dialogs in features. Light/dark/tablet unaffected beyond one switch row.
- Never call platform channels or `HapticFeedback` from a widget: the controller owns them.

## Review Focus

1. Rest changed while backgrounded on the watch side (+15 s from the watch, phone locked): phone notifications must be rescheduled from the new deadline, not left at the old one. Test in Task 3 (checkpoint update while backgrounded calls `schedule` again with new times).
2. Workout paused, ended or discarded while notifications are pending: everything is cancelled. Test in Task 3.
3. Switch turned off mid-rest: pending in-app timers and notifications cancelled at once. Test in Task 3.
4. Phone mirrors a watch-owned workout: phone never schedules. Test in Task 1 (`phoneShouldAlert`) and Task 3.
5. Account sign-out during a rest: cancelled (active workout becomes null). Test in Task 3.

---

### Task 1: Pure alert rule (Dart)

**Files:**
- Create: `apps/mobile/lib/features/train/rest_alerts/rest_alert_rule.dart`
- Test: `apps/mobile/test/features/train/rest_alerts/rest_alert_rule_test.dart`

**Interfaces:**
- Produces:
  - `enum RestAlertKind { warning, end }`
  - `class RestAlert { final RestAlertKind kind; final DateTime atUtc; }` (value equality)
  - `const restWarningLead = Duration(seconds: 10);`
  - `List<RestAlert> restAlertsFor({required int? deadlineUtcMs, required RestTimerStatus status, required bool workoutPaused, required DateTime nowUtc})`
  - `bool phoneShouldAlert({required bool enabled, required bool watchOwnsWorkout, required bool watchJoinedThisSession, required bool watchReachable})`

- [ ] **Step 1: Write the failing tests**
  - `restAlertsFor` with deadline now+60 s, running → `[warning at deadline-10 s, end at deadline]`.
  - deadline now+10 s → `[end]` only; now+11 s → both.
  - deadline now-3 s → `[end at deadline]` (fires immediately); now-6 s → `[]`.
  - status paused, status none, `workoutPaused: true`, deadline null → `[]`.
  - `phoneShouldAlert`: false when `enabled` false; false when `watchOwnsWorkout`; false when joined && reachable; true when joined && !reachable; true when !joined.
- [ ] **Step 2: Run** `cd apps/mobile && flutter test test/features/train/rest_alerts/rest_alert_rule_test.dart` → FAIL (missing file).
- [ ] **Step 3: Implement** the two functions and types.
- [ ] **Step 4: Run** the same command → PASS.
- [ ] **Step 5: Commit** `feat(train): rest alert timing rule`.

### Task 2: Phone setting and native channel wrapper (Dart)

**Files:**
- Create: `apps/mobile/lib/features/train/rest_alerts/rest_vibration_setting.dart`
- Create: `apps/mobile/lib/features/train/rest_alerts/rest_alert_channel.dart`
- Modify: `apps/mobile/lib/features/account/account_sync_page.dart` (switch row; put it with the workout/device settings, above the watch section)
- Test: `apps/mobile/test/features/train/rest_alerts/rest_vibration_setting_test.dart`, `.../rest_alert_channel_test.dart`, add a case to the existing account page widget test

**Interfaces:**
- Produces:
  - `final restVibrationEnabledProvider = NotifierProvider<RestVibrationSetting, bool>(...)`; `RestVibrationSetting.setEnabled(bool)` persists `rest_vibration_enabled`; build returns `true` until loaded, then the stored value (default true).
  - `class RestAlertChannel { const RestAlertChannel([MethodChannel channel = const MethodChannel('beyondrep/rest_alerts')]); Future<void> schedule(List<RestAlert> alerts); Future<void> cancelAll(); Future<bool> requestPermission(); Future<bool> exactAlarmsAllowed(); Future<void> openExactAlarmSettings(); }`
  - `final restAlertChannelProvider = Provider<RestAlertChannel>(...)`
  - Wire format of `schedule`: list of maps `{'kind': 'warning'|'end', 'at_ms': int}`. All methods swallow `MissingPluginException`/`PlatformException` (return false / no-op), like `WatchRouteTransport.call`. `exactAlarmsAllowed` returns true where the platform has no such permission (iOS).
- [ ] **Step 1: Write failing tests**: setting defaults true, persists false and reloads false (`SharedPreferences.setMockInitialValues`); channel encodes the two alerts exactly as above (`TestDefaultBinaryMessengerBinding` mock handler) and returns false on `PlatformException`; account page shows `Rest timer vibration` with the subtitle, toggling calls `setEnabled(false)`; on Android (`debugDefaultTargetPlatformOverride`) with `exactAlarmsAllowed` false the hint and `Allow` button show, and tapping `Allow` calls `openExactAlarmSettings`; on iOS no hint.
- [ ] **Step 2: Run** those test files → FAIL.
- [ ] **Step 3: Implement.** Exact-alarm state for the hint comes from a small `FutureProvider<bool> exactAlarmsAllowedProvider` refreshed when the page resumes.
- [ ] **Step 4: Run** → PASS. Also run `flutter test test/calm_ui_guard_test.dart test/design_kit_guard_test.dart`.
- [ ] **Step 5: Commit** `feat(train): rest timer vibration setting and alert channel`.

### Task 3: Rest alert controller (Dart)

**Files:**
- Create: `apps/mobile/lib/features/train/rest_alerts/rest_alert_controller.dart`
- Modify: `apps/mobile/lib/features/watch/application/phone_live_session.dart` (record joined session)
- Modify: the app shell where other always-on controllers are watched (find where `phoneLiveSessionProvider` is kept alive and add `restAlertControllerProvider` next to it)
- Test: `apps/mobile/test/features/train/rest_alerts/rest_alert_controller_test.dart`; add one case to the existing phone live session test

**Interfaces:**
- Consumes: Task 1 rule, Task 2 setting/channel, `activeWorkoutProvider` (`ActiveWorkoutView.checkpoint`, `.session.status`, `.session.uuid`), `liveWatchWorkoutProvider` (`.workout != null` = watch owns), `watchLinkStateProvider` (`.device.reachable`), `wallClockProvider`.
- Produces:
  - `PhoneLiveSessionState.joinedSessionId` (`String?`): set when a `JoinMessage` matches the running session (session id equal, or null id while a session runs); cleared in `_forgetAll` and when the session ends.
  - `final restAlertControllerProvider = NotifierProvider<RestAlertController, void>(...)`
  - `abstract interface class RestHaptics { void warning(); void end(); }` with the default `FlutterRestHaptics` (`HapticFeedback.lightImpact()` for warning; `HapticFeedback.vibrate()` then `HapticFeedback.heavyImpact()` for end) and `restHapticsProvider` so tests inject a fake.
  - `RestAlertController.didChangeAppLifecycleState` via a `WidgetsBindingObserver` registered in build and removed on dispose; tests drive it through `handleLifecycle(AppLifecycleState)`.
- Behaviour: inputs → `alerts = phoneShouldAlert(...) ? restAlertsFor(...) : []`. If alerts change or lifecycle changes: cancel in-app `Timer`s and call `channel.cancelAll()`; then if resumed, start one `Timer` per alert calling `haptics.warning()`/`end()`; otherwise `channel.schedule(alerts)` when non-empty. On the first non-empty `schedule`, call `requestPermission()` once per app run. Timers use the injected clock for the delay.
- [ ] **Step 1: Write failing tests** (fake channel recording calls, fake haptics, fake clock, `fakeAsync`):
  - resumed, rest started 60 s → after 50 s `warning` once, after 60 s `end` once; no `schedule` calls.
  - paused lifecycle with rest 60 s → `schedule([warning, end])` with exact times; resumed again → `cancelAll` and in-app timers.
  - checkpoint replaced with a new deadline (+15 s) while backgrounded → `cancelAll` then `schedule` with new times (Review Focus 1).
  - workout paused / rest cleared / active workout becomes null → `cancelAll`, no further haptics (Review Focus 2, 5).
  - switch turned off mid-rest → `cancelAll`, no haptics (Review Focus 3).
  - `liveWatchWorkoutProvider` has a workout → nothing scheduled (Review Focus 4).
  - `joinedSessionId` equals the session and device reachable → nothing; reachable flips false → alerts resume.
  - `requestPermission` called once across two rests.
  - phone live session test: a `JoinMessage` for the running session sets `joinedSessionId`; for another session it does not.
- [ ] **Step 2: Run** the test files → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** → PASS, then `flutter test test/features/watch` (the live session suite) → PASS.
- [ ] **Step 5: Commit** `feat(train): buzz before and at the end of rest on the phone`.

### Task 4: iOS native rest notifications

**Files:**
- Create: `apps/mobile/ios/Runner/RestAlertBridge.swift`
- Modify: `apps/mobile/ios/Runner/AppDelegate.swift` (register the bridge where `WatchLinkBridge` is registered), `Runner.xcodeproj/project.pbxproj` (add the file to the Runner target)
- Test: `tool/test_rest_alert_platform.py` (new; iOS half)

**Interfaces:**
- Consumes: channel `beyondrep/rest_alerts`, methods `schedule`, `cancelAll`, `requestPermission`, `exactAlarmsAllowed` (always `true`), `openExactAlarmSettings` (no-op).
- Behaviour: identifiers `beyondrep.rest.warning` and `beyondrep.rest.end`; `schedule` first removes pending and delivered requests with those ids, then adds `UNTimeIntervalNotificationTrigger(timeInterval: max(1, at - now), repeats: false)` with `.default` sound, titles from Global Constraints, `interruptionLevel = .timeSensitive` only if already granted, otherwise `.active` (no new entitlement). `cancelAll` removes pending and delivered. `requestPermission` asks `[.alert, .sound]` and returns granted. Do not present in foreground (the controller cancels on resume anyway).
- [ ] **Step 1: Write failing Python test**: `RestAlertBridge.swift` exists, is in the Runner target in `project.pbxproj`, registers channel `beyondrep/rest_alerts`, contains both identifiers and both exact titles, and contains no `.criticalAlert`.
- [ ] **Step 2: Run** `python3 -m unittest tool.test_rest_alert_platform` → FAIL.
- [ ] **Step 3: Implement.** (Swift for Runner builds only on GitHub/Codemagic macOS CI; say so in the PR.)
- [ ] **Step 4: Run** the Python test → PASS.
- [ ] **Step 5: Commit** `feat(ios): schedule rest notifications while the phone is locked`.

### Task 5: Android native rest notifications

**Files:**
- Create: `apps/mobile/android/app/src/main/kotlin/in/beyondrep/app/RestAlertBridge.kt`, `RestAlertReceiver.kt`
- Modify: `MainActivity.kt` (create the bridge with the engine like `WidgetBridge`), `AndroidManifest.xml` (`SCHEDULE_EXACT_ALARM` permission; `<receiver android:name=".RestAlertReceiver" android:exported="false"/>`)
- Modify: `tool/test_location_permissions.py` or whichever guard pins the full Android permission list, to allow `SCHEDULE_EXACT_ALARM`
- Test: `tool/test_rest_alert_platform.py` (Android half)

**Interfaces:**
- Consumes: the same channel contract as Task 4.
- Behaviour: notification channel id `rest_timer`, name `Rest timer`, `IMPORTANCE_HIGH`, vibration on with pattern `[0, 300]` for warning and `[0, 700]` for end (channel-level vibration on; the receiver sets per-notification pattern on Android < 8 only). Request codes 7421 (warning) and 7422 (end), `PendingIntent.FLAG_IMMUTABLE | FLAG_UPDATE_CURRENT`. `schedule` cancels both, then `setExactAndAllowWhileIdle(RTC_WAKEUP, at, pi)` when `canScheduleExactAlarms()` (or API < 31), else `setAndAllowWhileIdle`. Receiver posts notification ids 7421/7422 with the exact titles, `setAutoCancel(true)`, tap opens `MainActivity`, then the other id is not touched. `cancelAll` cancels both alarms and both notifications. `requestPermission` reuses the existing `POST_NOTIFICATIONS` request flow in `MainActivity` (request code 7412) on API 33+. `openExactAlarmSettings` opens `Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM` for this package.
- [ ] **Step 1: Write failing Python test**: manifest has `SCHEDULE_EXACT_ALARM`, does not have `USE_EXACT_ALARM`, declares the non-exported receiver; bridge registers `beyondrep/rest_alerts`, channel id `rest_timer`, both titles, `setExactAndAllowWhileIdle` and `setAndAllowWhileIdle`.
- [ ] **Step 2: Run** `python3 -m unittest tool.test_rest_alert_platform` → FAIL on Android cases.
- [ ] **Step 3: Implement**, update the permission guard.
- [ ] **Step 4: Run** `python3 -m unittest discover -s tool -p 'test_*.py'` → PASS. (`flutter build apk --debug --no-pub` runs on CI only; no Android SDK here.)
- [ ] **Step 5: Commit** `feat(android): schedule rest notifications while the phone is locked`.

### Task 6: Apple Watch two pulses, own and followed workouts

**Files:**
- Create: `apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Session/RestPulsePlan.swift`
- Modify: `apps/watch_os/Sources/App/AppModel.swift` (`scheduleRestHaptic` and the follower state handling)
- Test: `apps/watch_os/Packages/BeyondRepWatchCore/Tests/BeyondRepWatchCoreTests/RestPulsePlanTests.swift`

**Interfaces:**
- Produces: `public enum RestPulse: Equatable { case warning(Date), end(Date) }`; `public enum RestPulsePlan { public static func pulses(deadline: Date?, now: Date) -> [RestPulse] }` with the same rule as Dart `restAlertsFor` (10 s lead, ≤10 s only end, >5 s past nothing).
- Behaviour: `scheduleRestHaptic` schedules each pulse (`.click` for warning, `.stop` for end), keeps the "same deadline only once" rule per pulse, and is also called when the follower's `state.restDeadline` changes (cancelled when the follower ends or the rest clears). Only one task set at a time: own workout and follower never both run.
- [ ] **Step 1: Write failing Swift tests** mirroring Task 1's timing cases.
- [ ] **Step 2–4:** `swift test` in `BeyondRepWatchCore` runs on macOS CI only (`.github/workflows/watchos_smoke.yml`); write code, push, and confirm the watch CI job passes.
- [ ] **Step 5: Commit** `feat(watch): warning buzz 10 s before rest ends, also when following the phone`.

### Task 7: Wear OS two pulses, own and followed workouts

**Files:**
- Modify: `apps/wear_os/app/src/main/java/in/beyondrep/wear/workout/RestHaptics.kt`, `RunnerFactory.kt`, `apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/PhoneFollowerScreen.kt` (or `WatchViewModel.kt`, wherever the follower's `rest_deadline_utc` is parsed in non-UI code)
- Test: `apps/wear_os/app/src/test/java/in/beyondrep/wear/workout/RestHapticsTest.kt`

**Interfaces:**
- Produces: `RestHaptics(scope, clock, wakeLock, pulse: (RestPulseKind) -> Unit)` with `enum class RestPulseKind { WARNING, END }`; `RunnerFactory` maps WARNING → `createOneShot(150, DEFAULT_AMPLITUDE)`, END → `createOneShot(500, DEFAULT_AMPLITUDE)` (unchanged). One shared `RestHaptics` instance serves the follower: the follower feeds `onDeadline(parsedDeadline)` and `onDeadline(null)` when it ends.
- [ ] **Step 1: Update tests first**: existing cases now expect `[END]`; new: 60 s rest → `[WARNING, END]` at 50 s and 60 s; 8 s rest → `[END]`; clearing after the warning cancels the end; wake lock held until the end pulse.
- [ ] **Step 2: Run** `cd apps/wear_os && ./gradlew :app:testDebugUnitTest --tests '*RestHapticsTest*'` → runs on CI only (no Android SDK here); `:core` is untouched.
- [ ] **Step 3: Implement.**
- [ ] **Step 4:** confirm the Wear OS CI job passes on push.
- [ ] **Step 5: Commit** `feat(wear): warning buzz 10 s before rest ends, also when following the phone`.

### Task 8: Docs and device checks

**Files:**
- Modify: `docs/RELEASE.md` (new section "Rest timer vibration"), `docs/ROADMAP.md` (one line: implemented in source), `docs/PRIVACY_POLICY_INPUTS.md` only if it lists permissions (add `SCHEDULE_EXACT_ALARM` and iOS notifications)

- [ ] **Step 1:** RELEASE.md rows, each "not run": iPhone app open (buzz at 10 s and 0); iPhone locked in pocket (two notifications vibrate, none after Skip); first rest asks notification permission, denying still buzzes in-app; Android phone locked with "Alarms & reminders" allowed (on time) and not allowed (hint shows, may be late); -15 s / +15 s / Skip / pause / end workout cancel and reschedule; switch off → no phone buzz; Apple Watch own workout (two buzzes, screen down); Apple Watch following phone workout (watch buzzes, phone silent, no forwarded notification); walk out of range → phone takes over from the next rest change; Wear OS own and following, screen off; phone mirrors watch workout → phone silent.
- [ ] **Step 2:** `cd apps/mobile && dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test`; `python3 -m unittest discover -s tool -p 'test_*.py'` → all PASS.
- [ ] **Step 3: Commit** `docs: rest timer vibration device checks`.
