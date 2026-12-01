# watchOS agent instructions

Inherits ../../AGENTS.md and docs/WEARABLES.md. This folder contains the SwiftUI watch application sources and XcodeGen target definition.

- Native HealthKit (`HKWorkoutSession` / `HKLiveWorkoutBuilder`) owns live sensor and workout sessions, never an ephemeral SwiftUI view.
- The `BeyondRepWatchCore` SQLite journal is the durable record: a set or event is journaled before it is shown as saved, and a WatchConnectivity send is not an acknowledgment; only the phone's `ack` clears the outbox. Test the package with `swift test` in `Packages/BeyondRepWatchCore` (macOS; otherwise CI in `watchos_smoke.yml`).
- Share language-neutral `contracts/workout_sync/v2` and `contracts/watch_link/v1` fixtures with mobile/Wear OS. Do not copy ObjectBox runtime or a Dart package into watchOS.
- Never include unreviewed HealthKit permissions, background modes, workout export, health value telemetry or signing credentials.
- The watch app is embedded in the iPhone Runner project by `tool/embed_watch_target.rb` (an unsigned simulator build runs in CI; the signed TestFlight archive, pairing and every device check are unverified). Run the script after adding or removing a watch Swift file or the asset catalog, and keep the sources only here. Do not describe the watch as shipped; run Xcode and physical watch tests on macOS before release.
