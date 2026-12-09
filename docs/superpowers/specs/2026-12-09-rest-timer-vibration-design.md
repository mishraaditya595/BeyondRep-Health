# Rest timer vibration (phone, Apple Watch, Wear OS)

Date: 2026-12-09. Owner: Adi. Status: approved by Adi 2026-12-09 (10 s warning).

## Why

Adi asked for a vibration "when the rest timer is about to end", on the phone and the watch, so he is ready for the next set without watching the screen.

## What exists today

- Apple Watch (`AppModel.scheduleRestHaptic`) and Wear OS (`RestHaptics`, with a partial wake lock) give one buzz at zero, only for workouts the watch runs itself.
- A watch that follows a phone workout (Apple Watch `Follower`, Wear `PhoneFollowerScreen`) shows the rest countdown from `rest_deadline_utc` but never buzzes.
- The phone (`RestBar`) never vibrates. Nothing is scheduled while the app is in the background or the phone is locked.

## Behaviour

1. **Two buzzes per rest:** a light warning at **10 s left** and a stronger buzz at **zero**. A rest of 10 s or less gets only the zero buzz. A deadline more than 5 s in the past when first seen (relaunch) gets nothing, as today.
2. **Restarting, changing or skipping the rest** (+15 s, -15 s, Skip, a new set, pause, ending the workout) cancels the pending buzzes and schedules them again from the new deadline. Pause cancels; resume reschedules.
3. **Phone, locked or in the background (Adi chose this 2026-12-09):** the phone schedules two local notifications at the same two moments, with vibration (iOS default sound setting; Android notification channel "Rest timer" with vibration). Text: "Rest ends in 10 s" and "Rest over, next set". No workout values or health data in the text.
   - iOS: `UNUserNotificationCenter` through a small native method channel in `Runner` (no new Dart package). Permission is asked the first time a rest starts with the switch on; if denied, only the in-app buzz works.
   - Android: `AlarmManager.setExactAndAllowWhileIdle` posting a notification, through a native method channel (no new package). Needs `SCHEDULE_EXACT_ALARM` (user-granted on Android 14+). Without it, fall back to `setAndAllowWhileIdle` (may be late) and show a one-line hint under the switch with a button to the system page. `POST_NOTIFICATIONS` is already declared.
   - Pending notifications are cancelled when the rest changes or ends; delivered ones are removed when the user returns to the workout.
4. **Phone in the foreground:** the app buzzes directly (light `HapticFeedback` at the warning, `HapticFeedback.vibrate`/heavy at zero) and the scheduled notifications are not shown in the foreground (cancelled while the workout page is resumed and visible, rescheduled when the app leaves the foreground).
5. **Only one device buzzes:**
   - Watch runs the workout (phone mirrors it): the watch buzzes, the phone never schedules anything.
   - Phone runs the workout and a watch has joined it (a `join` for this session arrived and the link is reachable): the watch follower buzzes, the phone stays quiet. This also avoids iOS forwarding the phone's notification to the Apple Watch as a second buzz.
   - Phone runs the workout with no watch joined: the phone buzzes.
   - If the watch leaves (link unreachable), the phone takes over from the next rest change.
6. **Switch:** "Rest timer vibration" in the phone's settings (account page, near the watch section), on by default, stored per device in SharedPreferences. It controls the phone only; watches keep buzzing as they do today (they have no settings screen).

## Watches

- Apple Watch: extend `scheduleRestHaptic` to two pulses (`.click` at 10 s, `.stop` at zero). The follower schedules the same pair from `rest_deadline_utc` in the phone state.
- Wear OS: extend `RestHaptics` to the two pulses (short at 10 s, long at zero) and use it in the follower too, keeping the wake-lock rule.
- No contract change, no new message, so the watch build level stays the same. Phone and watches can still ship from the same commit as usual.

## Non-goals

- No custom sounds, no choice of warning time in the UI, no iOS Live Activity, no watch settings screen.
- No change to the persisted rest deadline or the sync contracts. Nothing new is backed up.

## Data, privacy, permissions

- Data owner unchanged: the rest deadline stays in the ObjectBox checkpoint. The switch is a device preference.
- New permissions: iOS notification permission (asked in context), Android `SCHEDULE_EXACT_ALARM`. `tool/` permission guard tests must be updated to allow it. Notifications carry no personal or health data.

## Approaches considered

- **A. Native scheduled notifications through our own method channels (chosen).** No new dependency, matches the existing native bridges (`WatchLinkBridge`, `WidgetBridge`).
- B. `flutter_local_notifications` package: less native code, but a large new dependency for two notifications.
- C. In-app buzz only: no permissions, but rarely felt with the phone in a pocket. Adi rejected it.

## Tests

- Dart: a pure scheduler that turns (checkpoint, watch joined, switch, foreground) into the list of buzz/notification times; widget test for the switch; fake channel tests for schedule/cancel calls.
- Swift: `BeyondRepWatchCore` tests for the two-pulse timing rule; Kotlin `RestHapticsTest` for two pulses, short rests, cancel and follower use.
- Device checks in `docs/RELEASE.md`: phone open, phone locked (iOS, Android with and without exact alarm), watch-led, phone-led with watch joined, switch off, -15/+15/Skip.
