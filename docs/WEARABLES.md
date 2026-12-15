# BeyondRep watch architecture: watchOS and Wear OS

**Status:** Apple Watch companion in progress per [ADR-0012](adr/0012-apple-watch-companion.md) (contracts, watch core, a read-only glance and the embedded companion target in source, none device-verified); Wear OS deferred. Native SwiftUI/Wear OS non-recording UI scaffolds exist under `apps/watch_os/` and `apps/wear_os/`. The Apple Watch app records workouts in source (stage 4b: native `HKWorkoutSession`/`HKLiveWorkoutBuilder`, durable journal, delivery to the phone until acked; one `HKWorkout` per session), not device-verified. Wear OS Health Services sessions remain unimplemented. Based on the attached “BeyondRep — Flutter Smartwatch Development Research” (23 October 2026). Revalidate current third-party compatibility immediately before any spike.

## Separate the three capabilities

1. Flutter mobile **reads** available Apple HealthKit/Android Health Connect metrics; this alone **does not require** a BeyondRep watch app, nor guarantee a watch's provider has synchronized everything.
2. A BeyondRep watch **UI** selects plans and logs sets. Flutter on Wear OS may be feasible; third-party FlutterWatch on watchOS remains experimental; native Compose/SwiftUI always available.
3. The watch **runs live background workouts** when wrist is down, screen off or Flutter UI is gone. That requires native OS services, not a widget timer or connectivity plugin.

## Required watch-first features

Pick pre-synced plan, start session, show exercise/set, edit reps and load, complete/correct set, pause/resume/end, count rest with haptics, show authorized live HR/elapsed time, and keep an offline journal while phone disconnected. Editing full plans and analytics stay on the phone. Watches must not depend on phone network to acknowledge a local save.

## Wear OS

Trial **Flutter UI** only with **Kotlin Health Services `ExerciseClient`** owning an active session, foreground service where required, background data collection, permissions and local persistence. Bridge stable typed commands/events to Dart. Compare start speed, memory, battery, screen-off continuity, ambient/rotary/touch behavior on actual watches against **Jetpack Compose for Wear OS**. If Flutter UI loses on reliability/compatibility/energy, production UI is Compose without changing mobile domain or sync protocol.

## Apple Watch

Stock Flutter does not officially target watchOS. `flutter_watchos` package is *not* an engine; `flutter-watchos` at flutterwatch.dev is a separate experimental engine/toolchain (research cites SDK pinned to Flutter 3.47.5, different from mobile's 3.47.7). Test its supported devices, account artifacts, plugin FFI, signing/TestFlight and distribution before relying on it. **Native SwiftUI fallback is production-default until spike passes.** A Swift HealthKit `HKWorkoutSession` + `HKLiveWorkoutBuilder` service owns workout lifecycle and sensors under appropriate permissions/background capabilities. FlutterWatch UI, if used, must not be responsible for workout continuity. Native Apple Watch companion can integrate with Flutter iOS through WatchConnectivity.

**Live workout on the phone (stage 5a, source only):** the watch owns a workout it starts and mirrors it to the phone (HealthKit workout mirroring, with `WCSession.sendMessage` as fallback); the phone shows the sets live and sends idempotent commands (log, skip, add a set, rest, pause, finish, discard). The phone stores nothing for it. Not released or device-verified; see `docs/RELEASE.md`.

**The watch joins a workout the phone owns (stage 5b, source only):** the phone launches the watch app (`startWatchApp`, no new phone permission) and its ObjectBox engine stays the only authority; the watch starts a HealthKit session, shows Set, Rest and Overview pages ("On your iPhone") and sends idempotent commands that show as saved only when the phone lists them as applied. The watch saves the one `HKWorkout` at finish and sends a `workout_link` (resent until the phone acks it); the phone stores a receipt, so history shows "From Apple Health" for it. It does not join when the watch has a session of its own or is bound to another account. Not released or device-verified; see `docs/RELEASE.md`.

**Do not assume ObjectBox Flutter library can run on watchOS**, particularly the custom engine; use platform-supported native on-watch persistence. iOS app holds its *own* ObjectBox cache.

## Data ownership and backend handoff

The watch owns its **recording session and local pending journal**, not the mobile database or cloud record. The phone is the first Supabase backup coordinator after a durable watch->phone ACK. Apple Watch sessions saved by the watch in HealthKit carry origin and external record references so phone **does not export a duplicate HKWorkout**. Wear OS uses exactly one designated health-platform writer, generally the Android phone. Raw heart-rate streams are not backed up to Supabase; only detailed BeyondRep workout sets become authenticated completed-workout backups. Watch local data survives phone disconnect but may be lost on watch reset before acknowledged; show pending sync state. See [ADR-0003](adr/0003-data-cloud-health.md), [SYNC_PROTOCOL](SYNC_PROTOCOL.md), and [CLOUD_SYNC](CLOUD_SYNC.md).

## Package decisions

- `health`: candidate for **phone** permissions / HealthKit and Health Connect; not a watch workout service.
- `watch_connectivity`: candidate cross-platform transport; not durable/exactly-once sync.
- `flutter_watch_link`: only for specific FlutterWatch/iPhone scenario; experimental.
- `flutter_workoutkit`: optional scheduling into Apple's Workout app, not logging BeyondRep strength sets.
- `flutter_watchos`: UI helpers usable only with approved custom watchOS runtime.
- No watch-specific runtime package added to `pubspec.yaml` until PoC validated.

## Physical device gates

- Real Apple Watch and Wear OS watch: install/release signing and 60–90 minute workout test.
- Screen off, exit foreground, return to watch face, interruptions, background permission revocation, app/activity recreation, phone disconnection.
- Heart-rate updates and pause/resume/end accurate; set edits saved to watch durable storage; no lost/duplicated operations after reconnect and restart.
- Measure CPU, battery, RAM, dropped frames/start latency against native baseline.
- Small round screen, rotaries/Digital Crown, large text, haptic feedback and accessibility tested.
- TestFlight and Play internal testing/package compatibility gate before choosing watch UI framework.

## Source and uncertainty

The attached research is a feasibility study, not a built watch prototype. Its custom watchOS engine compatibility, memory figures and supported device list were reported from maintainers, not independently measured. See research reference: https://github.com/flutterwatch/flutter-watchos and official https://developer.android.com/health-and-fitness/health-services/active-data and https://developer.apple.com/documentation/healthkit/running-workout-sessions.

## Watch look

Both watches are dark only and use the dark column of [Metric colours](DESIGN_SYSTEM.md#metric-colours). The values live in each core (`apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/look/WatchLook.kt` and `BeyondRepWatchCore/Look/WatchLook.swift`, tested); the `Palette`s only turn them into colours.
A number and its smaller unit take the metric colour, labels are ink, and a missing value is a muted "—".
Energy is mint, with a Good, Fair or Low band word (Low as a warning tag). Sleep stages are shades of the sleep colour.
There is one ink semibold title style, the Next tag, cards at radius 12 and inner boxes at 10, and a copper fill on the primary workout action of each screen (Log set, Start (on Wear OS the Next card's Start), Save workout, summary Done). A missing live heart rate is a muted "—", never the heart colour.
Copper palette (2026-12-07): the dark values are canvas `#171513`, surface `#23211F`, soft `#2D2A27`, border `#383431`, ink `#F5F3F0`, muted `#B5AA9F`, copper `#E49160` (text on it `#171513`) and accent soft `#382C25`. `WatchLook` training is `#E49160`, activity `#9BD27E` and sleep awake `#B5AA9F`; other metric colours and the semantic colours are unchanged. The watch `Palette` defines only the dark values (canvas, surface, ink, muted, copper, accent soft); the soft and border values above are phone tokens. The iOS and Android home screen widgets use dark and light pairs, while Wear OS tiles and complications are dark only.
Implemented in source; not device-verified.

## Repository entry points
- `apps/watch_os/Sources/`: SwiftUI UI preview, XcodeGen watch compile specification in `apps/watch_os/project.yml`. The target is embedded in `apps/mobile/ios/Runner.xcodeproj` by `tool/embed_watch_target.rb` (stage 3, built unsigned in CI, signing and device pairing not verified). Required for release.
- `apps/wear_os/app/`: Kotlin/Compose watch scaffold with watch manifest and independent Gradle build.
- `contracts/workout_sync/v1/`: versioned language-neutral schema and fictional event fixtures; real serializers not implemented.
- `experiments/`: evaluated only; no Flutter watch runtime committed into stable builds.

## Wear OS companion

The Wear OS app follows [ADR-0015](adr/0015-wear-os-companion.md): native Kotlin/Compose, the phone's app ID and signing key, the Wear Data Layer as transport, and the same ownership and backup rules as the Apple Watch. Stage 1 (the JVM watch core in `apps/wear_os/core`) and stage 2 (the Data Layer link with the Android phone, the Home and Train glance and the Play job that drafts both bundles) are implemented in source and not device-verified; the Health Services recording described above remains unimplemented.

### Wear OS live workouts and activities (PR #158)

Source implementation adds native standalone walk/run/cycle/hike, a durable owner checkpoint, transient MessageClient strength/activity follower in both directions, and local outdoor GPS route history when location is authorized. The activity heartbeat is 15 s active, 30 s paused; strength remains 30 s. No phone measurement is merged. The existing Android Health Connect workout writer receives the activity type and distance. Wear route transfer and Health Connect route attachment/readback remain deferred: Google Data Layer does not guarantee a Bluetooth-only ChannelClient path. No raw route, hash or manifest is sent; local routes are not in backups or exports. Summary ACK is not a route ACK. Physical checks and release remain pending (see RELEASE.md).

### Watch build level and route cleanup

Every `watch_link` message now carries the sender's build level (`link_revision`, currently 4; see `contracts/watch_link/v1/README.md`). The phone and both watches read it from every message, before strict decoding, and show "update needed" (phone: a Today card and the watch row in Account & sync; watches: a line on Home and the sync screen) when the other side is older or newer. Detection only: nothing is converted or retried differently. Builds from before the field reject every message that carries it, a one-time break; a new phone can only name an old watch once that watch sends something (see the contract README). On Wear OS, routes are now cleaned up in two more cases: when the phone deletes a watch-recorded activity (`deleted_workouts`, ids only, the last 30 days), the watch deletes its route and the acknowledged summary row; and when a different account signs in on the phone, routes of earlier accounts' activities the phone already received are deleted (a route whose summary is unsent, or whose activity is still recording, is kept). The route capacity check counts the table once and then tracks it in memory. On the iPhone, a route that arrived in the background waits at most 7 days after the workout ended for its summary, then it is dropped (the watch keeps its copy and offers it again). Implemented in source; not device-verified.

**Watch faces and quick glances (#83 PR 4, implemented in source, not device-verified).** The Apple Watch offers complications and Smart Stack widgets (extension `BeyondRepWatchWidgets`, watchOS 10) and Wear OS offers ten complications and four Tiles (Today, Training, Recovery, Consistency). Both build their content from what the watch already holds, with the same rules and golden cases (`contracts/watch_link/v1/cases/`), and a tap only opens the app, never starts a workout. Storage and privacy: ADR-0012 decision 4 amendment (Apple Watch file) and ADR-0015 amendment (Wear OS `passive_today`).

## Complication icons

The Wear OS complication icons in `apps/wear_os/app/src/main/res/drawable/ic_complication_*.xml` (energy, sleep, steps, resting heart rate, HRV, active calories, weekly, recovery) are Material Symbols paths, Apache License 2.0, named in each file. The Apple Watch uses SF Symbols of the same meaning from `WatchWidgetKind.symbol` (HRV is a rising line on Wear and an ECG waveform on the Apple Watch).

## Drop sets on the watches

A watch set screen can add 1 to 5 drops to a working reps set ("+ Drop", the crown edits the drop in focus, one "Log set" sends one set event carrying `drops`). The drops travel on `workout_sync/v2` `set_logged` and `set_corrected` and in the `completed_workout` set (link level 4); the phone backs them up with the workout. A watch that follows a phone workout cannot log drops (session commands and state carry none), and the phone's mirror of a watch workout hides the drop controls. Ship the phone and both watches from one commit. Design: [drop sets](superpowers/specs/2026-12-10-drop-sets-design.md).

## Carries, sleds and loaded holds stay on the phone

The watches log reps and time only (`watch_link/v1` exercise kinds are `reps` and `duration`, and the decoders reject anything else). The phone therefore leaves exercises of input mode `duration_load` (loaded holds) and `distance_load` (carries, sleds, sprints) off the watch link, with no contract or watch code change: their rows are left out of `plans_snapshot` workouts (a workout left with no rows is not sent, and is then not today's either), they are left out of `recent_exercises` (by their definition, or without one by their sets: any distance, or a time with a load), and a phone-owned `session_state` sends neither them nor their sets, so `current_set_id` is never one of their sets. A `session_command` on such a set or exercise (`log_set`, `correct_set`, `skip_set`, `add_set`) gets `not_allowed`. They are logged on the phone. Design: [carry, sled and sprint logging](superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md), section 4. Implemented in source; not device-verified.

## Wear OS health without opening the phone app

The Wear OS watch gets its health values only from the phone's `health_snapshot`. So that its Sleep and Steps detail screens fill without opening the phone app, the Android phone refreshes that Data Layer item in the background (`WatchHealthWorker`, every 15 minutes at the system's discretion): today's steps and active energy, and, while today has no sleep, last night's sleep with stages and the 7-day sleep and steps. The sleep score, energy, resting heart rate, HRV and the usual values still come only when the phone app runs. Rules and privacy: ADR-0024 amendment 2026-12-14. The Apple Watch reads its own HealthKit store instead (ADR-0012 amendment 2026-12-14). Implemented in source; not device-verified.
