# BeyondRep release-readiness gates

**Status (27 October 2026):** Phase 1 and P2-01–P2-07 source features are merged, **not released or verified for production**. P2-08 hosted security, native-device and large-history/data-rights acceptance is outstanding. Watch recording and health writes remain unimplemented; Phase 3 health reads exist in source only (see Phase 3 gates below); neither mobile nor watch app is ready for store distribution.

## Source and builds

- Mobile Flutter project rooted at `apps/mobile`, version-controlled Android and iOS runners plus `pubspec.lock`; no project generation in normal CI.
- Separate `apps/wear_os` APK build with committed official Gradle wrapper and Kotlin/Compose app.
- SwiftUI `apps/watch_os/Sources` is the single watch source; XcodeGen proof-target compiles only on macOS with Xcode/watchOS SDK. **An actual Apple Watch companion target embedded in the iOS Runner/Xcode workspace is still a blocker.**
- Mobile iOS Release archive with correct app ID, provisioning/signing, HealthKit entitlements only when health is implemented; validate launch and rotation on phones/iPads.
- Watch iOS embedding, companion bundle identifiers, signing, TestFlight archive/physical pairing and watch-only source experiment must not be confused.
- Wear OS uses final app identity/signing, Play Console declarations and physical round-watch layout tests; package IDs in scaffolding are placeholders.
- Keep FlutterWatch custom toolchain out of stable builds; experimental comparison only.
- **Versioning:** the manual TestFlight and Play jobs take a `release_type` input (`Fix or optimisation`, `Feature`, `Major`, `Same version, new build`, `Exact version`). The version name is worked out from the highest version in App Store Connect and Google Play, and the build number is the latest store build plus one on `AUTO` ([iOS details](IOS_TESTFLIGHT_CODEMAGIC.md#version-name-and-build-number), [Android details](ANDROID_PLAY_CODEMAGIC.md#version-name-and-versioncode)). The pubspec `version:` is not read by these jobs.

**Controlled backend deployment pipeline:** Codemagic now has [two manual Supabase jobs for database migrations and Edge Functions](SUPABASE_CODEMAGIC_DEPLOY.md), with preview/deploy inputs, project-bound protected credentials, explicit target confirmation and operator acceptance. The existence of these workflows is **not evidence of any hosted deployment**. Nine app/watch Codemagic builds remain templates; the manual [`mobile-ios-testflight` job](IOS_TESTFLIGHT_CODEMAGIC.md) uploads for internal TestFlight testing only and the manual [`mobile-android-release` job](ANDROID_PLAY_CODEMAGIC.md) uploads only drafts to Play testing tracks. Neither is a release.

## P2-08 immediate release blockers

**P2-08 work started, not passed:** The [hosted preflight and release execution plan](implementation/phase-2/p2-08-hosted-release-plan.md) adds a read-only, two-signed-user security audit and synthetic CI tests. The connected development project was observed with 6/11 migrations and no Edge Functions on 27 October 2026; no deployment or real-account audit has been performed. The read-only audit is only a subset of hosted release acceptance.

- **Hosted database rollout:** reconcile migration history with the **11 committed migrations** (including the P2-07c fresh Auth-session gate) and verify UTC backfill semantics and transaction/index impact before deploying to a data-bearing project. The repository does not prove hosted application.
- **Real-account security:** independently test signed user JWTs and RLS against a nonproduction hosted project: cross-user SELECT/RPC restrictions, two-device upload/restore/revisions/tombstones, stale/deleted-user JWT paths, fresh-session deletion gate, Auth hard-delete cascades and network-uncertain recovery. Synthetic pgTAP and mocked HTTP are necessary but not substitutes.
- **JSON export rights:** export streams page-by-page through a protected temporary file (no size cap; bounded-memory in code, unmeasured on hardware). Measure Android/iOS low-memory behavior and native SAF/UIDocumentPicker lifecycle with histories well above the former 4 MiB cap before release. Verify complete and correct synthetic exports.
- **Safe account exit:** device-test confirmation, verified deletion cleanup/retry, fail-closed uncertainty, and ADR-0007's two separately confirmed recovery exits (keep original owner's files locked, or explicitly erase only that owner's local partition), including cancellation and crash/relaunch.
- **Operations/privacy:** owner-scoped receipt-expiry pruning schedule, backup/restore epoch rotation runbook, legal retention/disclosure, secure logging and independent security review. No diagnostics data collection until the separately reviewed Firebase gate is met.

Track evidence in [P2-08 export validation](implementation/phase-2/p2-08-workout-export-release-validation.md) and the [account deletion runbook](../supabase/ACCOUNT_DELETION_RUNBOOK.md).

## Phase 3 health-read release gates (owner actions, none done)

Implemented in source, **not released or device-verified**. Evidence and unrun checks: [p3-01](implementation/phase-3/p3-01-daily-health-summary.md).

- **Apple signing, before the next TestFlight build:** enable the HealthKit capability on the App ID in the Apple developer portal and regenerate the App Store provisioning profile used by the Codemagic TestFlight job. The app now ships a HealthKit entitlement, so signing is expected to fail without this. Not done.
- **Privacy policy live (issue #52):** the Health Connect rationale screen now opens `https://beyondrep.in/privacy` (not device-tested). The page is still marked Draft and must be final before the Health apps declaration. Not done.
- **Store declarations:** App Store privacy labels; Google Play Data Safety form and Health Connect permissions declaration. Not done.
- **Builds:** the first Android debug APK build happens in GitHub Actions on the PR (not run locally); no Xcode build has been run, and the hand-edited Runner project and entitlements are unverified in Xcode.
- **Manual device matrix (all not run):**
  - iPhone with and without Apple Watch: grant, deny, revoke.
  - Android 14+ and Android 9-13, with and without the Health Connect app.
  - Android partial grant (some types allowed, others denied).
  - Android: deny twice, then tap Not allowed · Manage (Health Connect may stop showing the sheet).
  - Android: Not allowed · Manage opens Health Connect settings (not run).
  - Android: session-only sleep source shows the session duration (not run).
  - Android workout JSON export still saves after the `FlutterFragmentActivity` change (highest risk).
  - Account A, sign out, account B: B sees the Connect card.

## Health insights stage 1 device QA (ADR-0009, owner actions, none done)

Implemented in source on a feature branch, **not released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Two wearables write sleep the same night (e.g. watch and ring): one source per night, caption names it | not run | not run |
| Phase 3 account upgrades: "Allow more data" shows once, hides after one request even with types still declined | not run | not run |
| Health Connect history permission granted vs not: 30-day and earlier reads | n/a | not run |
| iOS denial of the new types reads as empty, never 0 | not run | n/a |
| Text scale 2.0 on overview and the four detail screens | not run | not run |
| Tablet / split screen layout | not run | not run |
| Light and dark themes | not run | not run |
| A Health Connect source that writes sleep sessions without stages: the night shows its duration, no stages, no score | n/a | not run |
| Skin temperature on a Pixel / Galaxy Watch: sleep detail shows a deviation vs baseline, never an absolute °C | n/a | not run |

## Health insights stage 2 device QA (ADR-0009, owner actions, none done)

Readiness is implemented in source, **not released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Good day with a watch: readiness card, detail screen and Today row show a score and its parts | not run | not run |
| Low day: note on the Train card, and the start note appears once per day before a workout (Train and Today) | not run | not run |
| HRV without resting heart rate (and the reverse): score still shows from the input present | not run | not run |
| Baseline building (under 14 days): "not ready" with days remaining, no score | not run | not run |
| Phone only, no watch or wearable: no score, no zero | not run | not run |

## Health insights stage 3 device QA (ADR-0009, owner actions, none done)

Training tie-ins are implemented in source, **not released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Muscle recovery map after a heavy leg day and after an arm day: legs fade over 72 h, arms over 48 h | not run | not run |
| Train "Better fit today" with real workout history: suggests the most recovered plan, never one hitting recovering muscles | not run | not run |
| Low readiness day: suggestion is the lightest recovered plan | not run | not run |
| Insights after 30 days of sleep, resting heart rate and workouts: "From your training" on Health, Sleep detail and Heart detail | not run | not run |
| Fewer than the minimum nights or sessions: no insight line shown | not run | not run |
| No wearable: Better fit and recovery lines still work, no insight lines | not run | not run |

## Health insights stage 4 device QA: weekly and monthly trends (ADR-0009, owner actions, none done)

The Trends card on Progress is implemented in source, **not released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Progress with 8+ weeks of workouts and health connected: Trends shows training volume, morning energy, body weight and strength change; Weekly and Monthly switch | not run | not run |
| The current week or month reads as in progress, and a week with no workout shows an empty bar, not zero | not run | not run |
| After 4+ finished weeks with scored mornings: the volume and morning energy line appears only when the gap is 5 points or more | not run | not run |
| Weight logged in two weeks plus loads in two weeks: the weight and strength line says neither explains the other | not run | not run |
| Health not connected: volume and strength only, with the pointer to the Health tab | not run | not run |
| Opening Progress before Health on Android: one extra history read at most per day, no Health Connect quota error | n/a | not run |
| 320-wide phone and tablet, 200% text, light and dark: no clipping | not run | not run |

## Health polish stage 1 device QA (ADR-0009, owner actions, none done)

The Today readiness hero and tiles, explain sheets, Health terms page and the Train start-card readiness strip are implemented in source, **not released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Today health row (hero or slim card, 2x2 tiles) in light, dark, 2x text and tablet split screen | not run | not run |
| Train start card with and without a program workout today; readiness strip opens the readiness detail; Low shows "Your workouts are not changed" | not run | not run |
| Every explain (i) sheet and Health terms entry opens, reads correctly and closes with the screen reader on | not run | not run |
| Core vs Light sleep stage naming on Android | not run | not run |

## Health polish stage 2 device QA (ADR-0011, owner actions, none done)

Workouts from other apps and the training-load readiness input are implemented in source, **not released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Apple Watch (or another source) logs the same lift as a BeyondRep session: Activity and Progress show one merged session ("From Apple Watch · kcal · avg bpm"), not two, and the Today Workouts count is not raised | not run | n/a |
| A third-party app workout (for example a run): it shows in Activity, in Progress history tagged "From <app> · read only" with a read-only detail, and in the Today Workouts tile | not run | not run |
| Android 14+ with the history permission, and without it (only 30 days before the grant): the Workouts panel and history show what Health Connect returns, no error | n/a | not run |
| Android workouts show no kcal and no distance (only `READ_EXERCISE` is requested) | n/a | not run |
| Permission added after an existing connect: the Health page shows "Allow more data", and tapping it requests only the new workouts type | not run | not run |
| Workouts not allowed (denied or not requested): Activity shows the gap row, Progress and Today look as before, readiness scores from BeyondRep-only load | not run | not run |
| Readiness with 14+ days of workouts: the detail lists Training load and its (i); with fewer days it is not listed and the score matches stage 1 | not run | not run |
| Account switch: sign in as another account, no workout or load from the first account appears | not run | not run |
| No outside workout, kcal, heart rate or load appears in Account > export, Supabase, logs or an iCloud/Android backup | not run | not run |

## Energy score stages 1 and 2 device QA (ADR-0013, owner actions, none done)

Energy on the Health page hero, the detail Today view, Today, the Train strip, the pre-workout note, "Better fit today" and the watch is implemented in source, **not released or device-verified**. Every row is not run.

**Release gate:** energy stages 1 and 2 ship together; stage 3 tuning is implemented in source and its rows below are not run.

| Check | iOS | Android |
| --- | --- | --- |
| A morning gym session: energy drops after it and the detail shows its "Workout at" row | not run | not run |
| A late session finishing after midnight: energy still shows for the waking day that began at the morning wake, the session drains it, and calendar readiness for the new date stays not ready | not run | not run |
| A nap tracked by Apple Watch (iOS) or a Health Connect source (Android): a "Nap at" row adds recharge and never lifts energy above the morning start | not run | not run |
| The next morning before last night's sleep syncs: no stale energy from yesterday shows, the hero shows the not-enough-data state | not run | not run |
| Android without the active-energy permission: no "Active day so far" row and no zero, energy is still computed from the other parts | n/a | not run |
| Stage 2: the Today hero shows energy now with the change since morning and the learning line while it applies | not run | not run |
| Stage 2: the Train strip and the low note after a draining workout (good morning start, Low energy) | not run | not run |
| Stage 2: "Better fit today" on a low-energy afternoon picks the lightest recovered plan | not run | not run |
| Stage 2: watch Home and detail show energy and `· still learning`, cleared at local midnight | n/a | not run |
| Stage 2: VoiceOver and TalkBack read "Energy" on Today, Train and the watch, never "Readiness" | not run | not run |
| Stage 2: 41 mm Apple Watch Home shows the whole reason line including `· still learning` | not run | n/a |
| Stage 3: a late-night trainer (usual sessions 22:00-23:00) sees no awake dip at the usual hour and the dip at 15:00 | not run | not run |
| Stage 3: the first Health open of the day on Android does not hit the Health Connect read quota on repeated resumes (the three extra reads happen once per local day) | n/a | not run |
| Stage 3: an account switch drops the cached history and tuning | not run | not run |

## Phase 4 stage 3: watch link, glance and TestFlight embedding (owner actions, none done)

The iPhone app sends the signed-in account's plans and today's numbers to the BeyondRep Apple Watch app, which shows them read-only; the watch app is embedded in the iPhone build. All implemented in source, **not released or device-verified**. Compared values are the phone's own, never recomputed on the watch. Every row is not run.

| Check | Result |
| --- | --- |
| TestFlight build installs the BeyondRep watch app from the iPhone Watch app | not run |
| Signed in, the watch shows the same readiness, sleep, resting HR, HRV and steps as the phone's Today and Health pages, with the same "as of" time | not run |
| The watch workout list matches the active program's workouts, with today's named when there is one | not run |
| Phone in airplane mode: the last glance stays, with its "as of" time | not run |
| After local midnight the watch shows "Open BeyondRep on your iPhone to refresh", no readiness and dashes, not yesterday's values | not run |
| Sign out on the phone: the watch shows "Open BeyondRep on your iPhone to sign in." | not run |
| Sign in as a second account: no data from the first account appears on the watch, also if the first account's messages arrive late | not run |
| A metric the phone lacks (no HRV, no steps) shows a dash on the watch, never 0 | not run |
| Resting HR, HRV and sleep reach the watch only when the phone has a value dated today, so a dash in the morning before today's reading exists is expected, not a fault | not run |
| Sign out, then force-quit and reopen the watch app: the account does not come back; sign in as the same account again: it binds | not run |
| The BeyondRep icon shows in the iPhone Watch app and on the watch | not run |
| Large text and VoiceOver on a small and a large watch: tiles read "Resting heart rate, 54 beats per minute" and "Steps, no data", nothing clipped | not run |
| Watch signing through the Codemagic job works without the fallback profile (see IOS_TESTFLIGHT_CODEMAGIC.md) | not run |

## Phase 4 stage 4a: watch workout import and `beyondrep_watch` origin (owner actions, none done)

The phone imports a completed workout from the watch, backs it up with origin `beyondrep_watch`, and resends an account-deletion wipe until the watch confirms it. Implemented in source, **not released or device-verified**. The watch cannot send a completed workout until stage 4b, so the import cannot be tested end to end yet. Every row is not run.

| Check | Result |
| --- | --- |
| Deploy order: the `supabase-database` job has applied `20261127090000_workout_origin_beyondrep_watch.sql` to the project under test before any build that uploads watch workouts | not run |
| Every install on every phone of the test account is updated before the first watch workout is uploaded (older builds refuse the origin when restoring and also fail the whole account JSON export and conflict review once any watch workout exists in the cloud) | not run |
| `Supabase SQL and RLS` (`workout_watch_origin` and the existing pgTAP files) passes on the PR | not run |
| A watch workout restored on a second phone shows the Apple Watch tag in history and its detail | not run |
| A watch workout appears once in Account > export with origin `beyondrep_watch` | not run |
| Delete the account with the watch out of range, then bring it in range: the watch drops that account's unsent workouts | not run |
| Delete the account with the watch out of range, force-quit and relaunch with the watch in range: the wipe is resent and the watch drops the workouts | not run |

## Phase 4 watch glance redesign and sync status (owner actions, none done)

The two-page watch app, its detail screens and the watch status on the iPhone are implemented in source, **not released or device-verified**. The Swift unit tests run in `watchos_smoke.yml`; none of these device checks is CI. Every row is not run.

| Check | Result |
| --- | --- |
| TestFlight build installs on the watch; Home shows the readiness hero and an even 2x2 grid with a status line on each tile | not run |
| The Train button in the bottom corner of Home opens the Train page; the crown also scrolls between Home and Train; the "Turn the crown for your workouts" hint shows once and "Got it" dismisses it for good | not run |
| Train shows today's program workout first, then the program's other workouts, with no Start button | not run |
| Every tile, the hero and the top status line open a detail screen; sleep shows stages, resting HR and HRV a dashed usual line, steps bars with today highlighted, readiness one line per input; a day without data has no mark, never 0 | not run |
| The detail values match the phone's Health page and the readiness words match the phone | not run |
| Large text and VoiceOver on a 41 mm and a larger watch: tiles read "Resting heart rate 61 beats per minute, 2 below your usual", the grid falls back to one column, nothing clipped | not run |
| Turn Bluetooth off on the iPhone: the watch top line says "Phone not nearby", the Sync screen shows the dated data; turn it on: "Synced" with the time | not run |
| Open the watch app before signing in on the phone: the Sync screen says "Open BeyondRep on your iPhone" | not run |
| The iPhone shows "Apple Watch · synced" at the bottom of Today only after the watch has confirmed; Account & sync shows Connected, Installed, Last synced and what was sent | not run |
| Delete the watch app: the iPhone shows "BeyondRep isn't on your watch yet" at the top of Today; "Show me how" opens the three steps; "Not now" hides the banner for good while Account & sync still says Not installed | not run |
| Leave the watch out of use for two days while the iPhone app keeps sending: the iPhone banner says the watch has not synced since the last confirmation | not run |
| An iPhone with no paired Apple Watch, an iPad and an Android phone show no banner, no footer and no Apple Watch section | not run |
| After local midnight the watch shows no detail screen from the day before | not run |
| An old watch build next to the new phone build shows dashes, no crash (the new snapshot is rejected until the watch updates) | not run |
| After updating from the previous build, the watch sync line appears once the phone sends (it reads "Not paired" style until then) | not run |
| Relaunch the watch app several times: the "Synced" day and time on Home does not move until the iPhone sends something new | not run |
| Open the iPhone app after three days away: Today shows the old synced time, not the "hasn't synced" banner; the banner appears only when a send has gone unconfirmed for 48 hours | not run |

## Phase 4 stage 1: tablet layouts (owner actions, none done)

Wide-window layouts (window width 840 dp or more) are implemented in source, **not released or device-verified**. The automated sweep (`test/accessibility/wide_layout_sweep_test.dart`) checks for overflow at five sizes, both themes and 200 % text in the test font; it does not replace these checks. Every row is not run.

| Check | iPad | Phone |
| --- | --- | --- |
| iPad simulator landscape (Today, Train, Exercises, Workouts, Programs, Progress, Health and each Health detail) in light and dark: two columns or grids as designed, nothing clipped | not run | n/a |
| Split view dragged across 840 dp with a Progress workout, an exercise, a workout or a program open: the open item stays open as a pushed page when the window narrows, and the list stays when it widens | not run | n/a |
| 200 % text on iPad landscape: grids drop to fewer columns, nothing overflows | not run | n/a |
| iPad portrait (820 wide) and phone: every screen looks as before, one column | not run | not run |
| Add program from the programs detail pane: the program opens on top and back returns to the Programs list | not run | n/a |

## Training library stage 2 device QA (ADR-0010, owner actions, none done)

The catalogue cache and exercise pickers are implemented in source, **not released or device-verified**, and need the stage 1 catalogue migrations applied to the project under test. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| First download: fresh install, sign in online, the Exercises page and both pickers show the catalogue exercises within a few seconds | not run | not run |
| Offline fresh install: signed in earlier, then wipe the cache, go offline, relaunch: the "hasn't downloaded yet" copy with Retry, local exercises still work, Retry succeeds once online | not run | not run |
| Airplane mode after a download: pickers and the Exercises page still list the saved catalogue | not run | not run |
| Kill the app during the first download: next launch has no partial catalogue, then downloads normally | not run | not run |
| Account switch: sign out and sign in as another account on the same backend: the second account sees the saved catalogue without a new download within 24 hours | not run | not run |
| Rollback: roll back to a previous release on the test project, pull to refresh: the app switches to the rolled-back release and shows no error | not run | not run |
| Pick a catalogue exercise in a plan and in an active workout: it is saved offline and logs sets | not run | not run |

## Training library stage 3 device QA (ADR-0010, owner actions, none done)

Specific muscles are implemented in source, **not deployed, released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: the `supabase-database` job has applied `20261126010000_workout_exercise_muscles.sql` to the project under test **before** this build is uploaded | not run | not run |
| Update every TestFlight and Android install to this build: an older build rejects the new exercise fields when restoring | not run | not run |
| Recovery after an RDL day: finish a Romanian deadlift workout, then Progress shades hamstrings and glutes fully, lower back about half, quads not at all, and Train names Hamstrings and Glutes instead of Legs for plans of those exercises | not run | not run |
| Restore on a second device: sign in as the same account on a second device, the RDL workout restores and the body map shows the same muscles | not run | not run |
| Existing plans of the 18 built-ins show specific muscles after the catalogue downloads, without picking the exercises again | not run | not run |
| Exercise detail: open an exercise from the Exercises page, front and back body maps match the Primary and Secondary lists; a custom exercise shows the "Muscles aren't mapped yet" text | not run | not run |
| A workout logged before this build still uploads, restores and counts toward recovery by its coarse group | not run | not run |

## Training library stage 4 device QA (ADR-0010, owner actions, none done)

Timed sets are implemented in source, **not deployed, released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: the `supabase-database` job has applied `20261126020000_workout_set_duration.sql` to the project under test **before** this build is uploaded | not run | not run |
| Update every TestFlight and Android install to this build: an older build rejects the new set field when restoring | not run | not run |
| Log a plank with the timer: Start, wait, Stop, record; the set shows seconds, there is no reps field, and the workout uploads | not run | not run |
| Background the app with a timer running, return after a minute: the stopwatch shows the real elapsed time. Force-quit the app with a timer running: the running timer is lost by design (it is a draft, never saved) and the seconds can be typed and recorded | not run | not run |
| Restore a timed workout on a second device: sign in as the same account, the plank set shows its seconds in history | not run | not run |
| Plan a plank at 45 s: the row reads "3 sets · 45 s" and a workout started from the plan logs seconds | not run | not run |
| A rep workout logged before this build still uploads, restores and counts as before | not run | not run |

## Training library stage 5 device QA (ADR-0010, owner actions, none done)

The expanded library (release 2, 240 exercises) and the picker filters are implemented in source, **not deployed, released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: the owner has read the review sheet, merged, and the `supabase-database` job has applied `20261126030000_catalog_release_2.sql` | not run | not run |
| First download of release 2: an install with release 1 cached updates to 240 exercises on the next refresh and the Exercises page lists them | not run | not run |
| Picker scroll and filter at large text: at text size 200 percent, open the picker, scroll the full list, pick a muscle group chip and an equipment, then search; nothing overflows and rows stay tappable | not run | not run |
| Search by muscle: typing "hamstrings" lists Romanian deadlifts | not run | not run |
| Offline with a cached release 1, then online: the picker shows release 1 while offline and release 2 after reconnecting | not run | not run |
| Custom exercises and the 18 earlier built-ins still appear under All and under their own group chip | not run | not run |

## Training library stage 6 device QA (ADR-0010, owner actions, none done)

Workout templates (release 3, 16 templates) are implemented in source, **not deployed, released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: the owner has read the template review sheet, merged, and the `supabase-database` job has applied `20261126040000_catalog_release_3.sql` | not run | not run |
| Browse: Train, then Workouts lists the templates; search and the level chips narrow the list; a template opens with every exercise, its sets, reps or seconds, rest and note | not run | not run |
| Start now on a template with a plank: the logger opens, the plank row logs seconds, rep exercises log reps and weight, and no plan is saved | not run | not run |
| Add a ready-made workout to a day of Your program twice (double tap, then again later): the double tap makes one workout; adding it later replaces that day's workout, and the replaced one disappears from the day sheet when no other day uses it; editing the added workout never changes the template | not run | not run |
| Copy offline with the cached catalogue: the copy and a started workout work with no network | not run | not run |
| Start now while a workout is already running: the message shows and nothing changes | not run | not run |
| Text size 200 percent on a 7-exercise template in light and dark: nothing overflows and both buttons can be reached | not run | not run |
| Kill the app during a copy or a start, then reopen: either the whole plan or workout is there, or none of it | not run | not run |

## Training library stage 7 device QA (ADR-0010, owner actions, none done)

Programs (release 4, 17 programs) are implemented in source, **not deployed, released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: the owner has read the program review sheet, merged, and the `supabase-database` job has applied `20261126050000_catalog_release_4.sql` | not run | not run |
| Add a program: Train, Programs, open one, pick the weekday and add it; Your program opens with its workouts, and Train has no list of plans | not run | not run |
| Switch the active program: add a second one as active; the first shows Not active and Train shows the second | not run | not run |
| Edit the schedule: change a day to Rest, point a day at another workout, change the start day; the week updates and survives a restart | not run | not run |
| Start today's workout from Your program: the logger opens, the finished workout syncs as a normal workout and nothing about the program reaches the cloud | not run | not run |
| Edit a program workout in the plan editor: the changes stay, and there is no archive button | not run | not run |
| Archive a program: its workouts disappear and logged workouts stay in history | not run | not run |
| Upgrade an install that has plans and workouts from the previous build: everything is still there and Programs opens | not run | not run |
| Text size 200 percent on a 6-day program and on Your program in light and dark: nothing overflows and the buttons can be reached | not run | not run |

## Training library stage 8 device QA (ADR-0010, owner actions, none done)

Today and scheduling (Today program card, missed days, filters, retiring) is implemented in source, **not released or device-verified**. It needs no database deploy and publishes no catalogue release. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Today on a training day with an active program: the program card shows the workout, exercise count and about minutes; Start opens the logger and Open program opens Your program | not run | not run |
| Today on a rest day: "Rest day" with "Next: <weekday> · <workout>" and no Start | not run | not run |
| Today after finishing the day's workout: "Done for today" with the next workout; the day is Done in Your program | not run | not run |
| Missed line: skip a training day, then on Today tap "Missed <weekday>: <workout>", confirm; the logger opens, and after finishing the missed day is Done and the line moves to an older miss or disappears | not run | not run |
| Older misses in the same week start from "Start for <weekday>" in Your program; a new program week clears them | not run | not run |
| Session across midnight: start at 23:50, finish after midnight; the start date is marked done, not the next day | not run | not run |
| Time-zone change after starting: change the device time zone mid-workout; the recorded day does not move | not run | not run |
| Schedule edit after sessions: change a day or the start day; finished days stay done, and the missed list follows the new schedule | not run | not run |
| Program switch: make a second program active; Today shows it, the first shows no Start and "Make this your active program to start its workouts" | not run | not run |
| Unfinished workout: Today keeps the Resume card above everything, with no program card or missed line | not run | not run |
| Filters: goal, equipment I have and days per week narrow Workouts and Programs, "Filters (n)" and Clear work, and nothing is remembered after leaving the page | not run | not run |
| Text size 200 percent on Today with the missed line, Your program with tags, and both filter sheets in light and dark: nothing overflows and the buttons can be reached | not run | not run |

## Custom exercise dropdowns (owner actions, none done)

The New/Edit exercise sheet's Primary muscles (1 to 3), Secondary muscles (0 to 3) and Equipment dropdowns are implemented in source, **not released or device-verified**. Phone only: no migration, no ObjectBox model change, nothing new synced. Deploy order: custom exercises now fill the existing `primary_muscles` and `secondary_muscles` arrays of workout and program backups, so `20261126010000_workout_exercise_muscles.sql` and `20261129090000_program_backup.sql` must be on any Supabase project before an app build with this change uploads to it (the development project has both). Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Create a custom exercise with muscles and equipment; it shows Arms, Legs and so on from the first primary muscle | not run | not run |
| Start a workout with it and finish it: the muscle recovery map shows its specific muscles | not run | not run |
| Edit an old custom exercise (free-text group): the sheet opens, muscles empty, Save asks for a primary muscle | not run | not run |
| Light and dark themes | not run | not run |
| Text scale 2.0 with the keyboard open: Save stays reachable | not run | not run |

## New muscles: adductors, neck and hip flexors (owner actions, none done)

Adductors, neck and hip flexors are implemented in source, **not released, not deployed or device-verified**: the phone vocabulary, recovery windows and body map, the server workout validator, both watch builders and the `watch_link/v1` schema, and the catalogue tooling. No ObjectBox model change and no catalogue content: [release 7](#catalogue-release-7-new-muscles-and-mobility-owner-actions-none-done) brings it. **Deploy order:** run the `supabase-database` job (preview, then deploy) with migration `20261208130000_muscle_vocabulary_v2.sql` **before** building the app: until it is applied the server rejects a workout tagged with a new muscle (`22023`), so a custom exercise using one would not back up. Older app builds keep uploading against the new server, but **update every install of the account**: an older phone build refuses a restore page (`invalid_exercise_muscles`) or a watch import that carries a new muscle, as with timed sets in stage 4. Phone and watches should ship from the same commit; an older watch only drops the new names. Coarse Legs sets (custom exercises without muscles, older workouts) now also shade the adductors, because the quads shape no longer covers the inner thigh. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: the `supabase-database` job has applied `20261208130000_muscle_vocabulary_v2.sql` to the project under test **before** this build is uploaded | not run | not run |
| Custom exercise with Adductors as the primary muscle: after a finished workout the inner thigh shows on the front body map and "Adductors" is listed on the card; the workout backs up | not run | not run |
| Neck (front and back figures) and Hip flexors (front of the hip) likewise | not run | not run |
| Body map in light and dark, tablet two columns and text scale 2.0: new shapes do not overlap the quads or abs | not run | not run |
| Apple Watch and Wear OS workout of a custom adductor exercise backs up with `primary_muscles` kept | not run | not run |

## Non-training exercises (owner actions, none done)

Non-training (`mobility`) exercises ([ADR-0026](adr/0026-non-training-exercises.md)) are implemented in source, **not released, deployed or device-verified**. No migration, no ObjectBox model change and no contract change; the rows need a catalogue with mobility exercises ([release 7](#catalogue-release-7-new-muscles-and-mobility-owner-actions-none-done), PR 2) on the project under test. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Exercises page and picker: "Warm-up & mobility" chip after Core shows only stretches; Legs hides them; rows read "Mobility"; Foam roller in the equipment menu; text scale 2.0 | not run | not run |
| Log a Warm-up and a stretch in a workout with a lift: timer and seconds only, sets numbered 1, 2, no effort question, options without Set type, Load unit, Effort or drop | not run | not run |
| After finishing: recovery map, training load, energy and volume change only for the lift; history shows the stretch as "1", "2" with seconds; the exercise page has no records or chart | not run | not run |
| A stretch-only workout: no training load or energy drain; it still counts in the week and the calendar | not run | not run |
| Restore on a second phone and a watch import: the stretch still shows numbered sets and adds no load | not run | not run |
| Apple Watch and Wear OS: a program workout with a stretch row shows warm-up sets; adding a set to it adds a warm-up | not run | not run |
| Swap on a stretch offers only stretches; swap on a plank offers no stretch | not run | not run |
| Light and dark themes, tablet layout | not run | not run |

## Carry, sled and sprint logging, phone (device checks, none run)

The phone side of [ADR-0027](adr/0027-carry-sled-sprint-logging.md) (data, logger, targets, custom tracking, catalogue schema 3) is implemented in source, **not released, deployed or device-verified**. Every row is not run. ObjectBox gains `distanceMeters` on a set; the server change is in "Carry and sled sets (server)".

**Order (owner actions, none done):**

1. Run the manual `supabase-database` job with the server migration of this stage **before** any app build from the phone PRs, because this build uploads `distance_meters` and programs with `duration_load` and `distance_load` exercises. A distance workout uploaded before the migration would be refused and stay on that phone with no retry; the phone prevents this by offering the new modes only once the cached catalogue is release 8 or later, which the job can publish only after this migration ([ADR-0027](adr/0027-carry-sled-sprint-logging.md) decision 7).
2. Build the phone PRs into one app build and **update every TestFlight and Android install** before release 9 and before a second device is used: an older build refuses a backup page with a distance set and a program with the new modes. This build lifts that pause once, on its first restore after the update.
3. Publish catalogue release 8 (schema 2) only after that build is with testers.
4. Publish release 9 (schema 3, `minAppCatalogSchema` 3) only when every install runs that build; an older build then shows "Update BeyondRep to get the latest exercises." and keeps its cache.

| Check | iOS | Android |
| --- | --- | --- |
| Custom exercise with release 7 cached: Tracking offers only "Reps and weight" and "Time"; after release 8 arrives it offers "Reps and weight", "Time", "Weight and time" and "Distance"; a catalogue exercise page reads "Weight and time" or "Distance" for these modes | not run | not run |
| Log a "Weight and time" set: kg and Sec columns, "Start timer" under the row fills the seconds, load optional, no drop option; effort and warm-up keep the seconds and load | not run | not run |
| Log a "Distance" set: kg and m columns, whole metres only, "Enter the metres." when empty, 0 and 100001 refused, load optional, no drop option; effort and warm-up keep the metres and load | not run | not run |
| Previous reads "60kg · 20 m" and "Use previous" fills load and metres | not run | not run |
| History reads "60 kg × 20 m" (1.5 km from 1000 m); the exercise page shows Longest distance, Best session distance and Heaviest weight; a farther set earns "PR distance"; volume does not change | not run | not run |
| Program builder: a loaded-time row starts at 3 × 30 s; a distance row reads "3 sets" and its sheet asks only for sets and rest | not run | not run |
| Finish, restore on a second phone (after both update) and the cloud export: distances and loads arrive unchanged | not run | not run |
| A workout with carry or sled sets saved to Apple Health or Health Connect: one strength entry, no distance | not run | not run |
| Apple Watch and Wear OS: a program workout with a carry row leaves that row out | not run | not run |
| Text scale 2.0 on a 320 dp wide phone, light and dark themes, tablet layout | not run | not run |
| An older build with release 9 live shows the update notice and keeps its exercises | not run | not run |

## Weight unit setting (device checks, none run)

The Weight unit setting ([ADR-0028](adr/0028-weight-unit-setting.md)) is implemented in source, **not released or device-verified**. No migration, contract, permission or Supabase change; it ships with an ordinary app build in any order. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Account page: Weight unit shows Kilograms by default; choosing Pounds survives an app restart | not run | not run |
| New workout with Pounds: empty sets and the load column read lb; a set logged earlier in kg stays kg | not run | not run |
| Apple Watch and Wear OS glance and workout show lb after the switch; home widget volume reads lb | not run | not run |
| Progress totals and trends read lb; a workout's history page still shows each set's own unit | not run | not run |
| Today weight tile, Body card and Body page read lb; Log weight takes 180 lb and the Health app shows about 81.6 kg | not run | not run |
| Light and dark themes, text scale 2.0, tablet layout | not run | not run |

## Training library release verification (ADR-0010, owner actions, none done)

One ordered script for the open rows of the stage 2 to 8 sections above, grouped so one sitting works on one device. It does not repeat those rows: each step names the row it closes ("S5 picker scroll" is the "Picker scroll and filter at large text" row of the stage 5 section). The automated part of stage 9 (accessibility guidelines, tablet and split-view layout, process-death store tests, catalogue performance in a container) is in [stage-9-verification.md](implementation/training-library/stage-9-verification.md); everything below is what that cannot show. Every cell is **not run**; nothing here is a device result.

Neither Account > Sync nor a debug log reports catalogue download time or size today. Use a stopwatch and the platform's network profiler (Xcode Instruments network, Android Studio Network Inspector or a proxy you trust) for steps 1.1 and 1.2.

| Step | What to do and what it closes | iOS | Android |
| --- | --- | --- | --- |
| **1. Fresh install** | | | |
| 1.1 | Sign in once, then wipe the catalogue cache (reinstall and sign in again), turn airplane mode on and relaunch: "hasn't downloaded yet" with Retry (S2 offline fresh install) | not run | not run |
| 1.2 | Go online and Retry: record seconds to a usable list and bytes downloaded (expect about 154 KB raw, up to 22.5 KB gzip, see [CATALOG.md](CATALOG.md)) (S2 first download, S5 first download of release 2) | not run | not run |
| 1.3 | Force-quit and relaunch with the cache present, no network: record seconds from tap to a populated Exercises page (cold cache load) | not run | not run |
| **2. Browse and search** | | | |
| 2.1 | Exercises page: type prefixes and an alias such as "hip bridge"; note any lag typing (S5 search by muscle) | not run | not run |
| 2.2 | Muscle group and equipment filters, then the picker at large text (S5 picker scroll and filter) | not run | not run |
| 2.3 | Open an exercise detail and a template detail; body maps match the lists (S3 exercise detail, S6 template screen) | not run | not run |
| **3. Workouts** | | | |
| 3.1 | Start now from a template; the workout logs and no plan is created (S6 start now) | not run | not run |
| 3.2 | Add a ready-made workout to a program day, double-tap: one workout, editable, independent of the catalogue (replaces the former Copy to My Plans checks) | not run | not run |
| **4. Programs** | | | |
| 4.1 | Add a program on a Wednesday, set active, open Your program (S7 add program, set active) | not run | not run |
| 4.2 | Today card on a training day, rest day and after finishing; Start, Open program (S8 Today rows) | not run | not run |
| 4.3 | Skip a training day: the missed line, confirm, finish, the day is Done (S8 missed line, older misses) | not run | not run |
| 4.4 | Start at 23:50 and finish after midnight (S8 session across midnight) | not run | not run |
| 4.5 | Change the device time zone mid-workout (S8 time-zone change) | not run | not run |
| 4.6 | Edit a day, change the start day, switch the active program (S8 schedule edit, program switch) | not run | not run |
| **5. Process death** | | | |
| 5.1 | On a program day start the workout, log a set, force-quit, reopen: the Resume card is above the program card and finishing marks the day Done (S8 unfinished workout) | not run | not run |
| 5.2 | Tap Add program and force-quit within a second, reopen: either no program or exactly one, never a partial one; adding again gives one program or "(2)" only by choice (S7 kill during add) | not run | not run |
| **6. Accessibility** | | | |
| 6.1 | VoiceOver (iOS) and TalkBack (Android) through Today, Programs, Your program and the filter sheet: each day is read with its status and the filter button with its count | not run | not run |
| 6.2 | Text size 200 percent on Today with the missed line, Your program and both filter sheets, light and dark (S8 text size) | not run | not run |
| 6.3 | Reduced motion on, and dark mode: sheets and cards behave and nothing is unreadable | not run | not run |
| **7. Tablet** | | | |
| 7.1 | iPad portrait, landscape and split view; Android tablet or large-screen emulator where available: Today, Train, Programs, Your program, template detail; nothing stretches or overflows and the sheet buttons clear the bottom bar | not run | not run |
| **8. Low-end Android** | | | |
| 8.1 | A low-end phone with the 240 exercises: scroll the Exercises page and type in search; note dropped frames or lag | not run | not run |

## Feature and privacy readiness

- ObjectBox real sessions/sets with generated model UID fixture migration, durable offline writes and recovery through process death.
- No Supabase synchronization release until mandatory authentication, authenticated RLS, strict completed-workout DTO allowlist, conflicts, tombstones, owner-scoped restoration and privacy disclosures are verified under ADR-0005. The development RPC/migrations are not a release.
- HealthKit/Health Connect daily-summary reads are implemented in source (Phase 3, ADR-0008) but gated by the Phase 3 list below. No health writes or summary exports until permissions/consent, provenance, stale/denied, duplicate-platform-workout prevention and release policy review.
- No Firebase SDK collection until separate diagnostics/analytics default-off initialization, consent controls, redaction and synthetic leak tests.
- Watch set logging must persist locally and survive screen off, disconnect, battery constraints and reconnect before UI claims success; native sensors and workout lifecycle operate independently of UI. Two-stage ACK (watch->phone and phone->Supabase).

## Device validation

- Android low-memory device and current Android tablet in portrait/landscape, resizing; iPhone and iPad split view; dynamic text, talkback/voiceover and both themes.
- Apple Watch and Wear OS physical watch: real 60–90 minute workout, pause/resume/end, health permissions, workout summary ownership, power/battery/CPU profiling, offline log replay/duplicate handling, recovery after killed UI.
- Reproducible CI passes for contract fixtures, Flutter format/analyze/test/APK, Wear OS debug, macOS iOS/watchOS target builds.
- Distribution is gated by independent review and manual Apple/Google store smoke testing; passing unit tests alone never authorizes a release.

## Ordered engineering follow-ups

1. Finish the **P2-08 release gates above** before describing Phase 2 as shipped; retain real-device and hosted test evidence with commit SHA, environment and outcome.
2. Integrate `apps/watch_os/Sources` into an actual embedded iOS Runner watchOS companion target; verify bundle IDs, signing and TestFlight/physical pairing.
3. Verify mobile iOS, standalone watchOS and Wear OS builds in macOS/Android CI and profile low-end devices. Replace placeholder app identifiers only with approved production identities.
4. Complete the Phase 3 health-read gates above, then begin Phase 4 user-controlled health-platform summary export only after the separate consent and provenance designs are verified.
5. Implement durable native watch workout recording, offline event transport, deduplication and the watch-to-phone-to-cloud two-stage ACK before claiming wearable logging support.

## CI/CD cutover status

Codemagic will become the main build/release provider, but `codemagic.yaml` is currently a **manual-only, intentionally failing template**. Refer to [Codemagic setup](CODEMAGIC.md). Existing GitHub Actions checks remain the only verified build automation until Codemagic is connected and equivalent builds pass. No CI template authorizes store delivery or watchOS companion release.

## Phase 4 stage 4b: record workouts on the Apple Watch (device checks, none run)

The watch starts a plan, today's program workout or a quick workout, logs sets, rests with a haptic, saves one workout to Apple Health and sends it to the phone. Implemented in source, **not released or device-verified**. Every row is not run. The watch App ID has HealthKit and the `beyondrep_watch_app_store` profile includes it (confirmed by the owner on 2026-11-27, see [IOS_TESTFLIGHT_CODEMAGIC.md](IOS_TESTFLIGHT_CODEMAGIC.md)); no signed build with it has been run yet.

| Check | Result |
|---|---|
| A 45-minute workout with the phone left in another room: every set is kept, and the workout reaches the phone when it is back in range | not run |
| Screen off during rest: the haptic fires at zero | not run |
| Force-quit the watch app mid-workout: it restores to the same set with the same rest | not run |
| Force-quit right after Save: one HKWorkout in the Health app, and the workout appears on the phone | not run |
| Force-quit right after Save, relaunch with the watch locked: one HKWorkout, and the workout still reaches the phone | not run |
| Deny the HealthKit prompt: the workout records without heart rate and still reaches the phone | not run |
| A second workout from the same plan imports on the phone (no `exercise_uuid_collision`) | not run |
| Discard: nothing appears on the phone | not run |
| Sign in as another account with an unsent workout: it waits ("from another account waiting"), is not sent as the new account's and is not deleted | not run |
| Dynamic Type on 41 mm: weight, reps and the rest timer are not truncated | not run |

## Phase 4 stage 4c: Apple Watch workout heart rate on the phone (device checks, none run)

The phone's history detail for an Apple Watch workout shows average and max heart rate and active energy read fresh from Apple Health through the stored receipt. Implemented in source, **not released or device-verified**. Every row is not run.

| Check | Result |
|---|---|
| Apple Watch workout detail on iPhone shows average/max heart rate and kcal from Apple Health | not run |
| Delete that workout in the Health app: the section disappears | not run |
| Disconnect Health in BeyondRep: the section disappears | not run |

## Phase 4 stage 5a: live watch workout on the phone (device checks, none run)

A workout started on the Apple Watch is followed and controlled from the iPhone over HealthKit workout mirroring (iOS 17 and watchOS 10), with `WCSession.sendMessage` as the fallback. Implemented in source, **not released or device-verified**; the Swift builds and passes its tests on CI only. Every row is not run.

Open decisions to verify first:

- **`workout-processing` background mode (Info.plist):** not added. Apple's documentation for `HKHealthStore.workoutSessionMirroringStartHandler` says the system launches the iPhone app in the background to call the handler and names no background mode. If the phone is not woken when the watch starts mirroring (phone locked, app not running), add `UIBackgroundModes` `workout-processing` to `apps/mobile/ios/Runner/Info.plist` and re-test.
- **No new phone HealthKit permission:** the phone only receives a session the watch starts. Confirm no new prompt appears on the phone and the existing Health permissions are unchanged.
- **Does the background launch run Dart at all?** The iOS app uses the implicit-engine UIScene setup. When HealthKit launches the phone app in the background to call `workoutSessionMirroringStartHandler`, check that the Flutter engine starts and the Dart live controller receives the first state, and that the bridge buffers messages until Dart says `ready` (`WorkoutMirrorBridge`). If no Dart runs, the mirror still works only after the person opens the app.
- **Does receiving a mirrored session need phone HealthKit authorization?** Test on a phone where BeyondRep has never asked for Health access (and again with access denied): the handler must still fire and deliver the watch's states.

| Check | Result |
|---|---|
| Start a workout on the watch, open the phone: the same set is current on both | not run |
| Log a set on the phone: "Saving..." clears and the watch shows it | not run |
| Phone locked for 10 minutes mid-workout, then unlocked: still live and current | not run |
| Walk out of Bluetooth range: "Apple Watch out of reach" and controls off; back in range, it resumes | not run |
| Health denied on the watch: the mirror works only with the app open (fallback path) | not run |
| Finish from the phone: one workout in BeyondRep history and one HKWorkout in Apple Health | not run |
| Discard from the phone: nothing in history, none in Apple Health | not run |
| Phone force-quit during the workout, relaunch: the mirror comes back or shows out of reach, never a second workout | not run |
| Starting a workout on the phone while the watch workout is live opens the mirror instead | not run |
| Background launch: phone locked and BeyondRep not running, start a workout on the watch: Dart runs and the card shows the workout on unlock | not run |
| Phone never granted Health access: the mirrored session is still received | not run |
| Mirroring reconnects after the phone goes out of range and comes back (the watch retries on its 30 s heartbeat; the phone card returns to live without reopening the app) | not run |
| A mirrored send that fails falls back to the WatchConnectivity message (turn the mirror off mid-workout, the state still reaches the open phone app) | not run |
| Force-quit the watch app right after a discard (before HealthKit ends), relaunch: no HealthKit workout keeps running on the watch | not run |
| The "already mirroring" error text on a second `startMirroringToCompanionDevice` matches the watch's check (`WorkoutRecorder.isAlreadyMirroring`) | not run |

## Phase 4: Apple Watch reads its own sleep, steps, HRV and resting heart rate (device checks, none run)

The watch Home tiles show values read from the watch's own HealthKit store, in memory only, before a phone sync (ADR-0012 decision 4 amendment 2026-11-27). Implemented in source, **not released or device-verified**. Every row is not run.

| Check | Result |
|---|---|
| First Home with a paired account shows the HealthKit permission prompt once (sleep, steps, HRV, resting heart rate, heart rate, active energy, workouts) | not run |
| Phone off or out of range: sleep, resting HR, HRV and steps show on Home with the caption "From this watch. Open BeyondRep on your iPhone for readiness" and no readiness | not run |
| Steps grow while walking (refresh on opening Home and every 5 minutes) | not run |
| After a phone sync the phone's sleep, resting HR and HRV replace the watch's, steps show the larger value, and the caption reads "as of" | not run |
| A phone snapshot sent mid-sleep keeps the phone's shorter night on the watch until the phone sends again (by design: the phone's value wins), even if the watch's own read is longer | not run |
| Deny the permission: the tiles show "—", not 0, and the prompt does not return | not run |
| Sign out on the phone: the watch values disappear; sign in as another account shows nothing from the first | not run |

## Phase 4 stage 5b: the watch joins a workout the phone owns (device checks, none run)

The phone owns the workout; the watch follows it and saves the one `HKWorkout`. Implemented in source, **not released or device-verified**; the Swift builds and passes its tests on CI only. Every row is not run.

| Check | Result |
|---|---|
| Start a workout on the phone: the watch opens at the same set | not run |
| Log a set on the watch: "Saving..." clears and the phone shows it | not run |
| Finish on the phone: one workout in history, heart rate and energy in "From Apple Health", one workout in Apple Health | not run |
| Discard on the phone: no workout in history and none in Apple Health | not run |
| Watch out of range, then back: "iPhone out of reach", controls off, then live again | not run |
| The watch joins late (launch arrives, first state after some seconds): "Connecting to your iPhone..." then the set | not run |
| The watch never joins (watch app not reachable): the phone workout is unaffected and no second workout appears | not run |
| A watch session already running: the phone workout starts without the watch joining | not run |
| `startWatchApp` needs no new permission prompt on the phone | not run |
| Watch force-quit mid-workout, relaunch: it follows again; finishing on the phone still saves one HKWorkout and links it | not run |
| Phone unreachable at finish: the link is resent until the phone acks it, never a second HKWorkout | not run |
| Missed end: take the phone out of range, finish (or discard) on the phone, bring it back: within about 30 s the watch asks again (`join`), the phone answers `ended`, and the watch saves its one HKWorkout and links it (finish) or drops it (discard); the HealthKit session does not keep running for 6 h | not run |
| Pause on the phone: the watch's HealthKit session pauses too (its elapsed clock and heart rate stop counting) and resumes with the phone | not run |
| Pause time is kept in memory on the phone: after a phone relaunch during a pause, the watch clock counts the earlier pause as workout time (display only; the saved workout is unchanged) | not run |
| Old watch app with the new phone: `startWatchApp` brings the old watch app to Home on every phone workout (it cannot join); nothing else changes | not run |
| A relaunch while HealthKit cannot answer (device locked): the follower row is kept and retried at the next launch, not dropped | not run |

## Wear OS stage 2: link, glance and Play install (device checks, none run)

The Android phone sends account binding, plans and today's health to the BeyondRep watch app over the Wear Data Layer; the watch shows Home and Train. Implemented in source, **not released or device-verified**: the Android parts (`WearLinkBridge.kt`, `apps/wear_os/app`) build and test on GitHub CI only, the Python and Dart tests ran locally, and the Codemagic job has never run. Needs an Android phone and a Wear OS watch (a Samsung Galaxy Watch or Pixel Watch). Every row is not run.

| Check | Result |
|---|---|
| Run `mobile-android-release` with `play_track` `internal`: both drafts appear (phone on internal, watch on the Wear OS internal track); Play accepts `wear:internal`; roll both out and add the watch's account as a tester | not run |
| Install the phone app and the watch app from the internal tracks; both show the same version name and the watch versionCode is the phone's + 1 | not run |
| Before sign-in the watch says "Open BeyondRep on your phone to sign in." | not run |
| Sign in on the phone: within a minute the watch Home shows the sync line, energy ring and four tiles with "vs usual" lines, and Train lists today's program workout first, then the program's other workouts | not run |
| Tap a plan on Train: a read-only preview with exercises and sets x reps, no Start button; tap tiles and the ring: the detail screens open and swipe back works | not run |
| Rotary (bezel or crown) scrolls the lists; two dots at the right edge show Home or Train | not run |
| Crown or rotary scrolling works on a real watch on the Home and Train pages, including a flick past the last tile and moving between the two pages: the app uses neither `ScreenScaffold` nor `TimeText` and pages with the foundation `VerticalPager`, so rotary input is not wired by a scaffold | not run |
| Round 192 dp and 240 dp watches at font scale 1.3 (and the largest system font size): no clipped text, the last tile is reachable | not run |
| TalkBack on the watch reads the ring, each tile ("Resting heart rate 54 beats per minute, 2 below your usual") and the plan rows | not run |
| Missing health shows "—", never 0; after midnight Home shows the refresh caption and dashes until the phone sends again | not run |
| Sign out on the phone: the watch returns to the sign-in text and shows nothing from the first account; sign in as another account shows nothing from the first | not run |
| Delete the account on the phone: the watch is wiped and the wipe is resent until acked | not run |
| Phone app force-stopped, then a watch ack or message produced: it reaches the phone on the next start, exactly once | not run |
| Watch in airplane mode, then back: the sync line says "Phone not nearby" and then "Synced" again; data stays dated | not run |
| A phone without the watch app, with a paired Wear OS watch: Today shows the install banner and its steps (Play Store on the watch), "Not now" hides it | not run |
| A phone with no Wear OS companion app (or no Play services): no banner, no footer line and no watch section in Account & sync | not run |
| After a sync the phone shows "Watch · synced ..." at the bottom of Today and a "WATCH" section in Account & sync | not run |
| Watch app or phone app updated alone: the link still works (same Data Layer version) | not run |

## Wear OS stage 3a: workout recording (device checks, none run)

The Galaxy Watch (or Pixel Watch) starts a plan, today's program workout or a quick workout, logs sets with the bezel or crown, rests with a haptic, records with a Health Services session in a foreground service and sends the workout to the phone until acked. Implemented in source, **not released or device-verified**: the Android code (`apps/wear_os/app`) compiles and tests on GitHub CI only; the `:core` JVM tests, the Flutter tests and the Python tool suite ran locally. Heart rate and calories are memory only (stage 3b sends them to the phone). Needs an Android phone and a Wear OS watch. Every row is not run.

| Check | Result |
|---|---|
| The first Start asks for sensors, activity recognition and notifications once; a denial still starts the workout | not run |
| Start from Today's card, from a plan and from "+ Quick workout" (the plan preview's Start too) | not run |
| The bezel or crown changes the outlined box (weight, reps or seconds) by the unit step (2.5 kg or 5 lb, 1 rep, 5 s); a tap on the other box moves the outline | not run |
| Log set shows the RPE question, then the Rest page with a countdown ring; one haptic at zero, also with the screen off (the pulse holds a partial wake lock until it fires; if the system kills the process there is no pulse); "+30 s" and "Skip" work | not run |
| The ongoing activity chip on the watch face returns to the workout | not run |
| Ambient mode dims the screen and updates the clock, set count and rest time once a minute, with no animation | not run |
| App killed from recents mid-workout, then reopened: the same sets, the rest deadline and the recording continue | not run |
| Android 14 and later with both sensor permissions denied: the workout records and saves without the foreground service and without a crash (the system may stop the process with the screen off; a relaunch restores it) | not run |
| Process killed by the system mid-workout: the service restarts (sticky), restores the workout from the journal and the notification returns; with nothing to restore the service stops itself | not run |
| TalkBack: the weight, reps and seconds boxes offer "Increase" and "Decrease" actions | not run |
| Tapping the ongoing notification or the chip returns to the one workout activity, no second copy stacks | not run |
| Heart rate permission denied: the overview shows "—", the workout records, the summary has no heart rate row | not run |
| A Samsung Health (or other app) workout running: Start says "Another workout app is recording. End it there first." and no workout is created | not run |
| Finish with the phone nearby: "Saved to phone" within a minute and the workout appears in phone history with the Watch tag, no heart rate row | not run |
| Finish in airplane mode: "Saved on watch · waiting for phone"; after reconnect it is delivered exactly once | not run |
| Several workouts finished while the phone is away for days: all arrive once the phone is reachable, none is lost | not run |
| Sign out on the phone mid-workout: the workout is discarded, the service stops and the watch shows the sign-in text | not run |
| A 60 to 90 minute session: record the battery drop; the service and the sensor session stop at finish and at discard | not run |
| Round 192 dp and 240 dp watches at font scale 1.3: Log set stays reachable on the Set page | not run |
| Whether Samsung Health or Health Connect shows a second copy of the session (input for stage 3b) | not run |

## Wear OS stage 3b: workout heart rate and calories to Health Connect (device checks, none run)

The phone writes a Wear OS workout's per-minute heart rate and total calories to Health Connect after the watch sends `workout_health`. Implemented in source, **not released or device-verified**; the Android code compiles and tests only on GitHub CI. Every row is not run.

| Check | Result |
|---|---|
| Health page with a Wear watch paired and the export switch on shows "Allow heart rate and calories"; the sheet button opens the Health Connect prompt for heart rate and calories | not run |
| A watch workout with permission: Health Connect shows one strength session with calories and heart rate, no second copy | not run |
| Samsung Health and Google Fit show the session and heart rate once (or note the duplicate) | not run |
| Switch off: the workout reaches phone history, nothing is written, the watch stops resending (`not_written`) | not run |
| Switch on but heart rate and calories not allowed: nothing is written, the watch keeps the series; after "Allow heart rate and calories" the watch resends and the session, calories and heart rate appear in Health Connect | not run |
| Phone history detail shows heart rate and calories only with Phase 3 health connected and `READ_HEART_RATE` granted (otherwise no rows, by design) | not run |
| Retry after a failed write (airplane mode off, Health Connect killed mid-write): the retry is accepted and replaces the record (client record version `workout version * 1000 + attempt`; check Health Connect does not ignore it and returns the record id) | not run |
| `adb logcat` during a watch workout write shows no bpm or calorie value from BeyondRep or the health plugin | not run |
| A phone-origin workout overlapping a watch workout shows no heart rate rows in its history detail on Android | not run |
| Phone off or out of range at Finish: the series arrives after the workout, written once | not run |
| Phone history detail of a watch workout shows average heart rate, max heart rate and Calories ("From Health Connect") | not run |
| Deleting the watch workout on the phone removes the Health Connect session, calories and heart rate | not run |
| Android 13 and lower: Health Connect app installed and permissions work as on 14 | not run |
| A 90 minute workout writes one heart rate record with 90 samples within Health Connect limits | not run |
| Sign out on the phone: the unsent series on the watch is dropped | not run |

## Phase 5: save phone workouts to Apple Health / Health Connect (ADR-0014, device checks, none run)

Opt-in per-account write of completed phone workouts. Implemented in source, **not released or device-verified**. Every row is not run.

| Check | Result |
|---|---|
| iPhone first use: Health page, switch, sheet "Turn on" shows the HealthKit workout prompt once; "Not now" shows no prompt | not run |
| Android first use: the Health Connect permission sheet lists exercise write and read; "Not now" shows none | not run |
| Backfill of a real history (more than 50 workouts): all appear in Apple Health / Health Connect after a few passes, one entry each, none twice | not run |
| Finish a workout on the phone: one Strength training entry with the workout name's start and end, no heart rate or calories, appears within a pass | not run |
| Delete a workout in BeyondRep: the entry is gone from Apple Health / Health Connect | not run |
| Edit-free rewrite: restore the account on a second phone (same Apple ID or a Health Connect device): no second entry appears for existing workouts | not run |
| The Apple Watch joined a phone workout (stage 5b): exactly one entry in Apple Health, ours is removed or never written | not run |
| iPhone with a paired watch: a workout finished on the phone is not written for 10 minutes | not run |
| Our own saved workouts do not show up under "From other apps" or add to training load | not run |
| Health Connect not installed or needs update: the row is hidden or says so, nothing crashes, no write | not run |
| Revoke write access in Settings, resume the app: the row says "Allow access in Settings", tapping opens a sheet whose "Open Settings" opens settings; after allowing it and resuming, waiting workouts are saved | not run |
| Switch off: no new writes, no deletes, entries already saved stay; switching on again does not rewrite them | not run |
| Airplane mode and low-power: a workout finished offline is saved locally and exported without needing the network | not run |
| Account A on, sign out, account B: B shows Off and writes nothing | not run |
| Store disclosures: App Privacy answers, App Store review notes, Play Health apps declaration and the privacy policy mention the write permission before release | not run |

## Log weight device QA (ADR-0016, owner actions, none done)

Log a new weight to Apple Health / Health Connect. Implemented in source, **not released or device-verified**. Every row is not run.

| Check | Result |
|---|---|
| iPhone first Save: the HealthKit weight prompt appears once; nothing is asked at connect | not run |
| Android first Save: the Health Connect permission sheet lists weight write; nothing is asked at connect | not run |
| Deny the prompt: the sheet stays open with "Open Settings"; after allowing it in Settings, Save works | not run |
| Save a weight: it shows in the Health app / Health Connect and as the latest weight on the Health page | not run |
| Undo in the snackbar removes that entry from the Health app / Health Connect | not run |
| Sheet cannot be closed while saving; the snackbar still appears after it closes | not run |
| VoiceOver and TalkBack read the sheet, the field error and the snackbar Undo | not run |
| Android: `adb logcat` during a Save shows no weight value or record id from BeyondRep or the `health` plugin | not run |
| Store disclosures: Play Health apps declaration lists `WRITE_WEIGHT`; App Privacy answers unchanged | not run |

## Programs replace plans, stage 1 (device checks, none run)

Owner actions on a physical iPhone, Android phone and, where available, both watches:

- [ ] Create a program (name, three workouts of different kinds, day slots, active on). It opens on Your program with the right days.
- [ ] Add, edit and swap the workout of a day on Your program; a workout replaced on its only day disappears from the day sheet's "In this program" list.
- [ ] With a muscle group logged yesterday, "Better fit today" shows on Your program; the swap starts the lighter workout in today's slot and today's day is marked done.
- [ ] Train and Today show no plan lists or "start a plan" wording; with no active program Today offers Pick a program and Quick workout (the name prompt appears), and a program store that cannot be read shows "Could not load your program" with Retry.
- [ ] Apple Watch and Wear OS Train pages list the active program's workouts, today's first, with the new "No workouts yet" and "This workout is not on your watch yet" texts (watch string edits are unbuilt and unverified).
- [ ] On a training day with another workout in the program, "Do a different workout" shows on Train and under Start on Your program; picking a workout starts it, finishing it marks today done, and the schedule is unchanged. It is hidden on a rest day, once today is done and with a single workout.
- [ ] Light/dark, 200% text and a tablet width for the builder, the day sheet and Your program.

## Programs replace plans, stage 2 (backup and restore, device checks, none run)

Needs the migration `20261129090000_program_backup.sql` deployed to the target project first (manual `supabase-database` Codemagic job, preview then apply), before any TestFlight or Play build that uploads programs. Owner actions on two phones signed in to the same account:

- [ ] Create a program on phone A. It uploads (Account & sync shows "All programs backed up") and appears on phone B after Sync now, inactive, with its workouts and exercises.
- [ ] Edit the program on A several times offline, then go online: B shows the latest version once.
- [ ] Edit the same program on both phones offline, then go online: one phone keeps the cloud version plus a "(this phone)" copy, the original keeps its active flag, and the Programs page says "We kept both versions. Your copy is named <name> (this phone)." once; OK clears it.
- [ ] A program with every day set to rest backs up and restores. Account & sync shows "n program(s) could not be backed up" for a refused one and "Program restore is paused." with Retry if a program from another device cannot be read.
- [ ] Delete the program on A. B archives it, the Programs page says it was deleted on another device, and nothing is active if it was. With the program open on B, Your program shows "This program was deleted on another device." and Back to programs works.
- [ ] Delete on A while B has an unsent edit: deletion wins on B.
- [ ] A program over 512 KiB (many long notes) is refused at save with "too big to back up", and the previous version stays.
- [ ] Airplane mode: edits save locally; Account & sync counts "program changes waiting to back up" and clears after reconnect.
- [ ] The cloud export file contains a `programs` array with the backed-up programs and no deleted ones; account deletion copy mentions backed-up programs.
- [ ] Sign out and in as another account mid-sync: nothing from one account appears in the other.
- [ ] Light/dark, 200% text and a tablet width for the notice cards and the deleted-program message.

## Phone activities, stage 1 (indoor and sports, ADR-0018, device checks, none run)

Needs the migration `20261129120000_workout_activity.sql` deployed to the target project first (manual `supabase-database` Codemagic job, preview then apply), before any TestFlight or Play build that uploads an activity. Owner actions on a physical iPhone, an Android phone and a second phone signed in to the same account:

- [ ] Start, pause, resume and finish an indoor run (type a distance) and a pool swim from Train, "Start activity". History shows both with distance and moving time, and a missing distance shows "—".
- [ ] Apple Health shows the run and the swim with the right workout type and the distance; no calories or heart rate were added by BeyondRep (needs "Save workouts" on).
- [ ] Android: Health Connect shows the distance permission prompt once, in the foreground, the first time an activity with a distance is saved (and when turning Save workouts on); with it denied the activity is saved without distance, and granting later does not add distance to activities already saved.
- [ ] Delete an activity: it disappears from Apple Health / Health Connect and from the second phone after Sync now.
- [ ] Restore on a second phone: the activities arrive with kind, distance and moving time; the cloud export file contains the `activity` objects.
- [ ] Energy and training load and the muscle map move after an activity, and strength workouts show the same numbers as before.
- [ ] Kill the app mid-activity and while paused: the session is recovered with its moving time.
- [ ] Airplane mode: an activity saves locally and uploads after reconnect.
- [ ] A distance below 0.01 km or above 1000 km is refused with a message.
- [ ] Starting an activity does not offer an Apple Watch or Wear OS follow; no program day is marked done by one.
- [ ] Light/dark, 200% text and a tablet width for the Start activity sheet, the running page and history detail.
- [ ] Today's Start activity (under the Next card) opens the same sheet as Train and starts an outdoor walk; it is hidden while a workout is unfinished. Check light/dark, 200% text and a tablet width.

## Phone activities, stage 2 (outdoor GPS, ADR-0018, device checks, none run)

Owner actions on a physical iPhone and an Android phone, outdoors. The native Android and iOS builds ran on CI only.

- [ ] iPhone: a 30 minute outdoor run with the screen locked keeps counting distance and shows the blue location indicator.
- [ ] Android: a 30 minute outdoor run with the screen locked keeps counting and shows the ongoing notification.
- [ ] Force-quit mid-run and reopen: the distance is kept and does not jump.
- [ ] A 400 m track run of 5 laps reads 2 km within 3%.
- [ ] Standing at a crossing auto-pauses, and walking on resumes.
- [ ] Permission denied, approximate location only and location services off each offer an indoor activity.
- [ ] Health shows the outdoor run with its distance (needs Save workouts on).
- [ ] No location prompt for an indoor activity, a swim or sports.
- [ ] If the OS starts the app in the background while an outdoor activity is in progress (for example a watch wake on iPhone), recording shows GPS unavailable and resumes when the app is opened; Android does not crash on a refused background location service start.
- [ ] The route is not in the cloud export file, on the second phone after restore, or in Apple Health / Health Connect; deleting the activity or the account removes it from the phone.

Owner tasks before any Play release: the Play Console foreground service (location) declaration with a short video; enter the App Store and Play privacy answers from `docs/PRIVACY_POLICY_INPUTS.md` 6.1 and 6.2 (location not collected). The website privacy and delete-account pages describe on-device routes (updated 2026-11-30).

## Phone activities, stage 3 (route view on OpenStreetMap tiles, ADR-0018, device checks, none run)

Superseded by "Vector route map, stage 1" below; do not run these.

Owner actions on a physical iPhone and an Android phone. Nothing here has run.

- [ ] A 5 km outdoor run shows its route on the map with the start and finish markers in the right places and 5 splits.
- [ ] Airplane mode shows the route on a plain background with the splits.
- [ ] A manual pause or a tunnel shows a gap in the line, not a straight line.
- [ ] Dark mode shows a calm grey map in the app's colours (dark land, dark minor streets with light edges, lighter main roads, paths and labels, no brown or salmon blocks; check at the zoom a 5 km run fits to) and the copper route stands out.
- [ ] Tapping the attribution opens the OpenStreetMap copyright page.
- [ ] An activity restored on a second phone shows "No route on this phone. A route stays on the phone that recorded it."
- [ ] Deleting the account removes the tile cache.

Owner tasks: enter the store answers from `docs/PRIVACY_POLICY_INPUTS.md` 6.1 and 6.2 in App Store Connect and Play Console. The tile source, the credit and the checks above that name OpenStreetMap tiles or the dark grey filter are superseded by the next section.

## Vector route map, stage 1 (OpenFreeMap vector tiles, ADR-0021, device checks, none run)

Implemented in source, **not released or device-verified**. Owner actions on a physical iPhone and an Android phone. Nothing here has run. No backend change and no deploy order.

- [ ] Light mode: the 5 km run card shows the calm Daylight map (soft land, water, parks and roads; street, water, park and neighbourhood names may show, labels start at zoom 13) with the route in a copper (`#A05228`) core and white outline, start and finish markers in the right places.
- [ ] Dark mode: the dark style with the copper route, its outline and a soft glow; no grey filter look, no light tiles; switching the system theme while the page is open swaps the map without a stale layer.
- [ ] Offline first open (airplane mode, never opened a map on this phone): the route is drawn on the plain land colour within about 15 s at most, no error shown. Opening it again online afterwards shows the map.
- [ ] After one online open, airplane mode still shows the map for that area from the cache.
- [ ] The tiny credit "© OpenMapTiles © OpenStreetMap" is on one line at the bottom right, no box; at 200% text it stays on one line. Tapping it opens the credits sheet, and its OpenFreeMap, OpenMapTiles and OpenStreetMap links open the right pages.
- [ ] Deleting the account removes the `route_map_tiles` cache folder (tiles and the style folder) and a new account's first map works.
- [ ] Low-end Android: scrolling the activity detail page with the map card is smooth and the card does not jank while tiles load.
- [ ] Tablet (card 320 dp from the wide breakpoint) and VoiceOver and TalkBack: the card is read as a route map, the credit is a button.

Owner tasks: the website privacy page lists OpenFreeMap (live when this merges); enter the store answers from `docs/PRIVACY_POLICY_INPUTS.md` 6.1 and 6.2 again (unchanged answers, rechecked); before a public release self-host the tiles (Cloudflare R2 plus PMTiles, set `MAP_VECTOR_TILEJSON_URL` and `MAP_GLYPHS_URL`) or accept OpenFreeMap's public service and its volume limits, then update the privacy page.

## Vector route map, stage 2 (pace colours, device checks, none run)

Implemented in source, **not released or device-verified**. Owner actions on a physical iPhone, an Android phone and, for the colour checks, a bike ride. Nothing here has run. No backend change and no deploy order. The route is coloured by the run's own pace: green is the faster pace, orange the slower, with sand and amber between, in about 30 m pieces (100 m window). Pieces get longer on long routes so there are never more than 400; a route with more than 400 recorded parts (pauses) shows one colour. A route under 400 m, one with unusable timestamps, or one whose pace stays within 3% shows a single accent line and no legend.

- [ ] Steady walk (outdoor walk with GPS): the card shows one accent line and no legend when pace varies less than about 3%. Real GPS walks often vary more, so mild colour steps on a walk you felt was even are expected. Note what you see so the 3% threshold can be tuned.
- [ ] Interval run: green and orange both show, with sand and amber between, and the legend "Green is your faster pace, orange your slower" is visible under the map.
- [ ] Paused and resumed run: no line is drawn across the gap where the activity was paused.
- [ ] Cycle ride: the route colours by pace the same way as a run.
- [ ] Text at 200%: the legend wraps without clipping and the map card stays usable.
- [ ] Dark mode: each pace colour has its outline and a soft glow, and stays readable against the dark map.
- [ ] Light mode: each pace colour stays readable against the white outline, with the legend carrying the meaning so colour is never the only signal.
- [ ] Low-end Android: scrolling the activity detail page with a 20 km route is smooth and the card does not jank while the colours draw.
- [ ] VoiceOver and TalkBack: the map is read as "Route map, coloured by pace".

Owner tasks: none new. Pace is computed on the phone for drawing only and is never stored, synced, backed up, exported or sent to Health or telemetry, so the privacy answers are unchanged. The throwaway web visual check of the colours on both styles is recorded in the pull request, not here.

## Vector route map, stage 3 (full-screen map, device checks, none run)

Implemented in source, **not released or device-verified**. Owner actions on a physical iPhone, an Android phone, an iPad or a large tablet, and a web or desktop browser for the scroll-wheel check. Nothing here has run. No backend change and no deploy order. Tapping the route card on a finished outdoor activity opens the map full screen, titled with the activity name. Drag, pinch, double-tap and scroll-wheel zoom work between 3 and 18, with no rotation. After the map moves, a "Re-centre map" button appears and jumps back to the route without animation. The OpenStreetMap credit and credits sheet are unchanged. The pace legend sits bottom-left when pace colouring applies.

- [ ] Tap opens: tapping the route card on a finished outdoor walk, run or cycle opens the full-screen map with the activity name as the title.
- [ ] Drag, pinch and double-tap zoom: the map pans with one finger, pinches smoothly, and a double tap zooms in. With reduced motion on, double-tap zoom jumps without animation.
- [ ] Scroll-wheel zoom: on a browser or desktop with a mouse wheel, scrolling zooms the map.
- [ ] No rotation: a two-finger twist does not rotate the map.
- [ ] Zoom limits: zoom stops at 3 and 18. Overzoom past the tile maximum looks acceptable (blurry is fine, blank or crashing is not).
- [ ] Re-centre: after panning or zooming, the "Re-centre map" button appears. Tapping it refits the whole route.
- [ ] Back button and iOS edge swipe: the back button and the iOS edge swipe return to the activity detail page with the card intact.
- [ ] Offline and slow first open: with airplane mode on and no cached tiles, the route still draws on the plain land colour without map labels or the credit, and it does not crash. On a slow first open the map tiles fade in once loaded.
- [ ] Credit and credits sheet: the OpenStreetMap credit line is visible on the full-screen map and opens the credits sheet.
- [ ] Legend with pace: on a run with pace colours, the legend sits bottom-left, does not cover the credit line or the Re-centre button, and wraps at 200% text.
- [ ] Text at 200%: the title, the Re-centre button and the legend stay readable with no clipping.
- [ ] Dark mode: the full-screen map, the Re-centre button and the legend are readable on the dark style.
- [ ] Tablet and split screen: the full-screen map fills the screen on a tablet and in split view, with the controls still reachable.
- [ ] VoiceOver and TalkBack: the route card is read as one button ("... Tap to open the full map."), and the credit is a separate link. The map takes no keyboard focus.

Owner tasks: none new. The map takes no new data. Tiles and fonts still come from OpenFreeMap, and the route is still kept only on the phone, so the privacy answers are unchanged.

## UX simplify, stage 1 (calm and copy, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run.

- [ ] Light and dark on phone and iPad (portrait and split view): Today, Train, Health, the logger, Programs and Account and sync read calmly, with no uppercase eyebrows and no all-caps headings.
- [ ] At 200% text on a 320 dp and a 390 dp phone, nothing overflows or is cut off on Today, Train (top buttons stack), the logger, the rest timer and the bottom navigation (labels may shorten but stay readable).
- [ ] VoiceOver and TalkBack: page titles are still announced as headers where eyebrows were removed, and no info button is read on Today tiles or the Train start card.
- [ ] Train shows exactly one copper button: `Start <workout>` on a training day or `Pick a program` without a program; Quick workout and Start activity are equal neutral buttons; a rest day, a done day and an unavailable workout show no copper button.
- [ ] A rest day card says "Rest day" without repeating the program name (it is on the Your program card below).
- [ ] Today shows the date (for example "Tuesday, 24 November") as a quiet line under the title, and it changes after midnight.
- [ ] The logger shows "Paused" and the route status in plain words, and the rest timer card reads "Rest timer", "Resting" and "Rest complete".
- [ ] Timed sets: an empty field says "Enter the seconds."; text, a decimal or a negative number says "Seconds must be a whole number."
- [ ] Bringing the app back from the background while on Train refreshes the energy note.

## UX simplify stage 2 (logger, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run.

- [ ] Light and dark on phone and iPad: the logger starts with the first exercise, the top bar shows the name, a ticking time, ⋯ and one copper Finish.
- [ ] 200% text on a 320 dp and a 390 dp phone: the top bar, the set table and the rest bar do not overflow and Finish stays tappable.
- [ ] VoiceOver and TalkBack: both ⋯ menus ("Workout options", "Options for <exercise>") and the rest bar ("Rest 1:24") read sensibly.
- [ ] Rest −15 s, +15 s and Skip change the countdown, and the new time survives killing and reopening the app.
- [ ] Remove exercise asks first, names the recorded sets, and a removed exercise stays gone after killing the app.
- [ ] An Apple Watch following a phone workout keeps working while an exercise is removed and rest is adjusted.
- [ ] The activity top bar (Pause, Discard, Finish) works indoors and outdoors, and the route keeps recording until Finish is saved.

## UX simplify stage 3 (server, none run)

Owner actions after merge. Nothing here has run; the migration is not deployed.

- [ ] Run the manual `supabase-database` Codemagic job (preview, then apply) and confirm 24/24 migrations are aligned.
- [ ] An existing program still uploads from the current TestFlight build after the migration (the upload is accepted and the stored row reads as v2). Expect Account & sync to show the program restore pause ("update BeyondRep") after that build's next program change, because it receives its own change back as v2; Retry does not clear it until the app is updated, and workouts are unaffected.
- [ ] Restore on a second phone with an old build shows the "update the app" note for programs and does not crash or lose local programs.
- [ ] Known limit, development builds only: an old phone that deletes a program another phone changed after the migration gets stuck on a conflict it cannot resolve, and its later program uploads wait until it is updated.
- [ ] A program backed up before the migration and edited after it keeps its revision history (no conflict copy appears).

## UX simplify stage 4a (routines in the app, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an Apple Watch. Nothing here has run; the stage 3 migration is not deployed.

- [ ] Run the manual `supabase-database` Codemagic job before uploading this build ("run `supabase-database` before uploading this build"); a build that uploads programs against an undeployed database will fail its program backup.
- [ ] Upgrading from the previous TestFlight build keeps every program, in the order of its first training days, with no repeated workout and the active program still active.
- [ ] A program change made on the old build and not yet uploaded (waiting in the outbox) still uploads after the upgrade and does not create a conflict copy.
- [ ] A phone whose program restore was paused by its own v2 change ("update BeyondRep") restores again after the upgrade without tapping Retry.
- [ ] Next moves to the following workout after Finish on the phone, after Finish from the Apple Watch and the Wear OS watch, and does not move after Discard.
- [ ] Next wraps from the last workout to the first, and shows the first workout again if the finished workout was removed from the routine.
- [ ] An empty program shows "Add a workout to <program>" on Train and Today and no Start.
- [ ] Two phones on one account restore the same order for the same program.
- [ ] The Apple Watch Train page and the Wear OS Train page say Next and list the routine in order; a program with no workouts shows no Next.
- [ ] "Better fit today" appears on the Train program card only when another workout fits better than Next, and its Start begins that workout.
- [ ] "Choose another workout" on the Train program card lists the routine in order with Next marked, starts the one picked (readiness note and unfinished-workout checks as for Start), is a plain text button next to the one copper Start, reads aloud as its label, and is absent for a program with one workout.
- [ ] Today, Train and Programs read well at 200% text and in dark mode, on phone and iPad.

## UX simplify stage 4b (program builder and catalogue release 5, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run; release 5 is not published.

- [ ] Publish release 5 through the manual `supabase-database` job; Programs then shows 17 programs on a build from this stage, and a build from before stage 4 keeps release 4 and shows "update the app" instead of the new list.
- [ ] Build a program from scratch: name it, add three workouts, add exercises to each, Save; it appears in Programs, is active when it is the first, and backs up.
- [ ] Reorder workouts by long-press drag, and with VoiceOver and TalkBack by Move up and Move down; the order survives Save, killing the app and a restore on a second phone.
- [ ] (Superseded by the Edit program redesign checks below.) Inline Sets and reps steppers on an exercise row work at 200% text and with a screen reader (increase and decrease actions).
- [ ] (Superseded by the Edit program redesign checks below.) Leaving the builder with unsaved changes asks "Discard changes?", and deleting the program asks first and archives it.
- [ ] Editing the same program on two phones: the second phone to Save sees "This program changed on another phone. Reopen it to edit." and loses nothing.
- [ ] Add a built-in program from its detail page: no weekday question, active only if the phone had none, and a snackbar says so.
- [ ] (Superseded by the Edit program redesign checks below.) iPad and landscape: the builder, Programs and Train use the wide layout without clipping.

## Edit program redesign (program page and workout page, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run; UI only, no sync change.

- [ ] Tap a workout card on Train (and its ⋯ Edit): that workout opens on its own page; Train's ⋯ Edit program opens the program page.
- [ ] On the workout page tap an exercise: the sheet changes sets, reps, rest and the note; Done, then Save; the targets read "1 set" and "3 sets × 8-12 reps" and survive killing the app.
- [ ] Reorder workouts on the program page (long-press drag, and Move up and Move down with VoiceOver and TalkBack); the order survives a restart.
- [ ] Add workout: Empty workout opens a new workout page; Use a ready-made workout adds one straight away.
- [ ] New program: name it, Create, then the program page opens; Going back creates nothing.
- [ ] The last row stays visible above the tab bar on Train, the program page and the workout page.
- [ ] All three pages at 200% text, in dark mode, and on an iPad (centred, up to 900 dp wide).

## UX simplify stage 5 (Train as a routine list, three tabs, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run.

- [ ] Train at 200% text on a small phone: workout names and exercise lists wrap or end in an ellipsis, and every Start is fully visible and easy to tap.
- [ ] VoiceOver and TalkBack read a card as "Next, <workout>. <exercises>" (or the name and exercises alone), announce it as a button with the hint Edit, reach its Start and its ⋯ menu, and the menu offers Edit and Remove from program.
- [ ] Remove from program asks first, and after removing the last workout Train shows "Add a workout to <program>".
- [ ] Finish a workout from a card: Next moves to the following workout without leaving Train.
- [ ] With a workout open, Resume is above the program and a card's Start refuses a second workout with a message.
- [ ] iPad and landscape: the cards sit in a grid and the header and top buttons span the width.
- [ ] Open Health from Today (the Health heading's Open and the energy line), open a detail page, and go back to Today; the bar shows three items with Today selected on every Health page.
- [ ] Light and dark mode: only the Next card's Start is copper on Train and on Today.

## Card refresh stage 1 (metric colours, cards, formats, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run.

- [ ] Light and dark mode on iPhone and Android: cards have no border, the light canvas is a warm cream (`#F5F0EA`) and white cards stand out.
- [ ] 200% text on a small phone: numbers with units wrap or scale without clipping.
- [ ] Tablet (840 dp or more): Today, Health, Progress and workout detail keep their two-column layouts with the same cards.
- [ ] Numbers are coloured by metric on Today, Health, Progress and the workout detail page (volume and sets in training colour, time yellow, distance blue, heart red, energy mint, sleep purple, steps and active kcal soft green, weight pink), with the unit small in the same colour.
- [ ] A missing value shows a muted "—", never 0 and never coloured.
- [ ] Nothing sits under the floating nav on any scrolling page, including at 200% text and with the home indicator.
- [ ] Times follow the phone's 12 or 24 hour setting (change it in system settings and reopen); dates read "Tue 24 Nov", "Today" or "Yesterday"; a session reads "47:12" and totals "1h 15m".

## Card refresh stage 2 (Today, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run. UI only, no storage, sync, contract or permission change.

- [ ] Light and dark mode on iPhone and Android: Today shows the action card, Start activity, Health (with Open), the This week card, with 10 between cards and 24 above the Health heading.
- [ ] 200% text on a small phone (320 dp wide is the worst case): no clipping or overflow with no program, with a Next workout, and with an unfinished workout; the round primary moves under the text.
- [ ] iPad and landscape (840 dp or more): the action card, Start activity and This week sit on the left, Health on the right.
- [ ] No program: "Start with a program" with Pick a program, Build your own and Quick workout; VoiceOver and TalkBack read the round button as "Pick a program".
- [ ] Empty program: "Add a workout to <program>"; the round button reads "Add a workout to <program>" once, not twice.
- [ ] Next workout: the Next tag, the workout name, "<program> · <n exercises>", and Start; tapping the card opens Train.
- [ ] Unfinished workout: the Unfinished tag, a run icon for an activity and a dumbbell for strength, and Resume; no Start activity while it is open.
- [ ] Health connected with a ready energy score: one energy card above the four tiles; a Low score shows a Low tag; the card opens Health.
- [ ] Health not connected: the connect card shows and the Health heading's Open still opens the Health overview.
- [ ] Missing data: a tile with no data shows words and no picture, and never 0.
- [ ] This week: workouts and time in their metric colours, a dot per day (filled when trained, outlined when not, a ring on today), and a tap opens Progress.

## Card refresh stage 3 (finished workout and Progress) device checks (none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Every row is not run on iOS and not run on Android. UI only: no storage, sync, contract or permission change, so there is no deploy order. Light, dark, tablet and 2x text screenshots are not taken.

- [ ] Light and dark mode (iOS: not run; Android: not run): finished workout, outside workout page and Progress show borderless cards 10 apart.
- [ ] 200% text on a 320 dp phone (iOS: not run; Android: not run): Progress, a strength workout with a warm-up, an outdoor run and an outside workout do not clip or overflow.
- [ ] Tablet list and detail (iOS: not run; Android: not run): from 840 dp a Progress row opens the workout in the right pane.
- [ ] Strength workout with Health values (iOS: not run): average and max heart rate and calories show in Workout details with "From Apple Health".
- [ ] Watch workout (Android: not run): Calories shows from Health Connect and the Watch tag shows.
- [ ] Outdoor run with route and splits (iOS: not run; Android: not run): Route card with the map, Splits card with pace per km.
- [ ] Workout with no route on this phone (iOS: not run; Android: not run): the card says the route stays on the phone that recorded it.
- [ ] Rating add and edit, and a conflict-blocked edit (iOS: not run; Android: not run): How it felt shows Felt n/10, the note, and the blocked reason when backup has a conflict.
- [ ] Delete a workout (iOS: not run; Android: not run): confirmation, then it leaves Progress.
- [ ] Outside workout page (iOS: not run; Android: not run): headline, details and source; distance with two decimals.
- [ ] Progress with Health connected (iOS: not run; Android: not run): outside workouts in Sessions and calendar dots; "Workouts from other apps are read from Apple Health (or Health Connect) and never saved." under the list in every period, with "They go back 90 days." added in All time.
- [ ] Progress without Health connected (iOS: not run; Android: not run): no outside rows and no such line.
- [ ] Empty history (iOS: not run; Android: not run): a card with a title and a short message, no action.
- [ ] Period chips (iOS: not run; Android: not run): 30 days, 90 days and All time change the Sessions list.

## Card refresh stage 4 (Health and detail pages) device checks (none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Every row is not run on iOS and not run on Android. UI only: no read, permission, storage, sync or contract change, so there is no deploy order. Light, dark, tablet and 2x text screenshots are not taken.

- [ ] Light and dark mode (iOS: not run; Android: not run): Health and the five detail pages show borderless cards 10 apart, values in their metric colours.
- [ ] 200% text on a 320 dp phone (iOS: not run; Android: not run): Health and each detail page do not clip or overflow.
- [ ] Tablet at 840 dp (iOS: not run; Android: not run): the Energy card is full width and the four cards sit in two columns; detail pages use two columns.
- [ ] Health connected with full data (iOS: not run; Android: not run): Sleep, Heart, Activity and Body cards show values, charts and info buttons.
- [ ] Phone only, no watch (iOS: not run; Android: not run): cards fill from the phone's own data and nothing reads zero.
- [ ] A declined metric and a failed read (iOS: not run; Android: not run): the declined card offers Manage, the failed card says "Couldn't …" with Try again, and Try again re-reads.
- [ ] First load (iOS: not run; Android: not run): skeleton cards show, then the cards replace them without a jump.
- [ ] Energy Good, Fair and Low (iOS: not run; Android: not run): the score shows once beside the ring; Low shows the amber Low tag; no number is red or amber.
- [ ] Energy building and not enough data (iOS: not run; Android: not run): the card explains and shows no score.
- [ ] Stale energy after midnight (iOS: not run; Android: not run): the card shows the stale state rather than yesterday's score as today's.
- [ ] Each detail page at 7 and 30 days (iOS: not run; Android: not run): Energy, Sleep, Heart, Activity and Body switch range, charts redraw and the headline stays one large value.
- [ ] Sleep last night with and without stages (iOS: not run; Android: not run): stages show awake in grey, or the stage panel is absent.
- [ ] Log weight from the Body card and from Body detail (iOS: not run; Android: not run): the sheet saves and the weight updates in both.

## Card refresh stage 5 (Train, logger, live activity, watch mirror, account) device checks (none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Every row is not run on iOS and not run on Android. UI only: no read, permission, storage, sync or contract change. No deploy order: UI only. Light, dark, tablet and 2x text screenshots are not taken.

- [ ] Light and dark mode (iOS: not run; Android: not run): Train, programs, library, logger, live activity, watch mirror and Account show borderless cards 10 apart.
- [ ] 200% text on a 320 dp phone (iOS: not run; Android: not run): every one of those pages does not clip or overflow.
- [ ] Tablet at 840 dp (iOS: not run; Android: not run): Train workout cards sit in two columns; the logger and mirror use their wide layouts.
- [ ] Train with a program, with no program, with an empty program, and with a workout open (iOS: not run; Android: not run): Start is round (copper on Next only) and absent while a workout is open; Resume is the one filled button.
- [ ] Long-press and ⋯ on a routine card, then Remove from program (iOS: not run; Android: not run): the menu opens from both and the workout leaves the program.
- [ ] Log, edit and swipe-remove a set (iOS: not run; Android: not run): the row fills and ticks only after it shows done (saved only after the local commit).
- [ ] Rest start, +15 s, -15 s and skip (iOS: not run; Android: not run): the rest bar clock, label and buttons follow.
- [ ] An outdoor walk before and after the first GPS fix (iOS: not run; Android: not run): distance shows a dash, then a value; moving time and distance are large.
- [ ] An Apple Watch workout mirrored, with Add set and the current set (iOS: not run; Android: not run): the On your watch tag sits above the set the watch is on.
- [ ] Account back with nothing to pop (iOS: not run; Android: not run): the back button still leaves the page.
- [ ] Conflict review back (iOS: not run; Android: not run): the back button returns to Account.

## Card refresh stage 6 (watches) device checks (none run)

Owner actions on a physical Apple Watch (with iPhone) and on small and large round Wear OS watches. Every row is not run on Apple Watch and not run on Wear OS. UI only: no journal, session, link, contract, permission or health read change. No deploy order: UI only. Screenshots are not taken. Apple Watch: only the unsigned simulator build runs in CI.

- [ ] Home glance: tile labels ink, values and units in the metric colours, "—" muted. (Apple Watch: not run; Wear OS: not run)
- [ ] The energy ring and score in mint, with Good, Fair and Low (Low as a tag). (Apple Watch: not run; Wear OS: not run)
- [ ] Energy detail factor rows. (Apple Watch: not run; Wear OS: not run)
- [ ] Sleep detail stage shades and the score caption in the sleep colour. (Apple Watch: not run; Wear OS: not run)
- [ ] Resting HR, HRV and Steps detail values and charts, with faint bars that are not today. (Apple Watch: not run; Wear OS: not run)
- [ ] Train title, and the Next card with a tag and no border. (Apple Watch: not run; Wear OS: not run)
- [ ] Set page clock in time, heart rate in the new heart red, and Log set copper. (Apple Watch: not run; Wear OS: not run)
- [ ] Rest ring and countdown in time. (Apple Watch: not run; Wear OS: not run)
- [ ] Overview Time and Heart rate colours. (Apple Watch: not run; Wear OS: not run)
- [ ] End: Save workout copper, still disabled with no sets. (Apple Watch: not run; Wear OS: not run)
- [ ] Summary: Time in time, Average heart rate in heart with bpm, Done copper, status line unchanged. (Apple Watch: not run; Wear OS: not run)
- [ ] Saved only after the journal commit: the summary appears only after Save succeeds, and a failed log shows no RPE. (Apple Watch: not run; Wear OS: not run)
- [ ] Always-on and ambient stay grey. (Apple Watch: not run; Wear OS: not run)
- [ ] Largest text size: no clipping, and Log set is reachable. (Apple Watch: not run; Wear OS: not run)
- [ ] The Apple Watch follower header, rest and Log set. (Apple Watch: not run; Wear OS: not run)

## Exercise swap (#122, device checks, none run)

Owner actions on a physical iPhone and an Android phone. Nothing here has run.

- [ ] Swap an exercise mid-workout before any set is logged: the new exercise takes its place with the same number of planned sets.
- [ ] Swap after one set is logged: the logged set stays on the old exercise, the new exercise appears right after it with the remaining planned sets.
- [ ] While an Apple Watch follows a phone workout, a swap shows the new exercise on the watch, and a watch tap on the old exercise does not break the workout.
- [ ] Swap a program workout's exercise, Finish and choose "Update <workout>": the program's workout shows the new exercise, and Account & sync shows the program backed up.
- [ ] Swap, Finish and choose "Just today": the program workout is unchanged.
- [ ] Swap, force-quit the app mid-workout and reopen: the swap is still there and Finish still offers the choice.
- [ ] Choose "Pick any exercise" and pick one logged a different way: the message "Pick an exercise logged the same way." is visible above the swap sheet.
- [ ] The equipment chosen in the swap sheet is still selected the next time it opens, and a second account on the phone starts empty.
- [ ] Swap in the workout editor keeps sets, reps, rest and note.
- [ ] Large text (200%) keeps the swap sheet and the Finish sheet readable and usable, in light and dark mode.

## Exercise picker page (device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run. UI only, no storage, sync or contract change.

- [ ] iPhone with the keyboard up: at least 5 exercise rows are visible in the picker.
- [ ] Workout page: tick 3 exercises, tap Add 3, and they are added in the order ticked.
- [ ] Live workout: Add exercise, tick 3, tap Add 3, and they are added after the last exercise in the order ticked.
- [ ] Back from the picker without Add discards the ticks and adds nothing.
- [ ] The equipment chip sits in the one filter row (also on Exercise library) and filters the list.
- [ ] Swap, then "Pick any exercise": one tap picks the exercise, with no Add button.
- [ ] Android back gesture leaves the picker without adding.
- [ ] iPhone edge swipe back leaves the picker without adding.
- [ ] Tablet width and dark mode: the page is readable and the Add N button stays in the top bar.

## Create custom exercise from the picker (device checks, none run)

Owner actions on a physical iPhone and an Android phone. Nothing here has run. UI only: the exercise is saved by the existing custom exercise path, so no storage, sync, contract or database change, and no watch change.

- [ ] Live workout, Add exercise: "Create custom exercise" is the first row. Create "Dynamic stretching" with a primary muscle and it is ticked; tap Add and it is in the workout.
- [ ] Workout page, Add exercises: the same, and exercises ticked before creating stay ticked.
- [ ] Type a name with no match: "Create "<name>"" appears and opens the form with that name filled in.
- [ ] Swipe the form away without saving: nothing is added and the picker is unchanged.
- [ ] Swap, then "Pick any exercise": creating one picks it and closes the picker.
- [ ] The new exercise also shows in Exercise library under Custom only.
- [ ] New exercise form: "Tracking" offers "Reps and weight" (default) and "Time". Create "Dynamic stretching" as Time, add it to a live workout, and its sets log seconds with a timer-style entry; finish and check it appears in history.
- [ ] A Time exercise created here also logs seconds when added to a program workout, and on a watch workout it is offered as timed.
- [ ] Editing a custom exercise does not show Tracking (the mode is fixed once it exists).

## Favourites and training calendar (#124, #125, device checks, none run)

Owner actions on a physical iPhone, an Android phone and an iPad. Nothing here has run. Favourites are local only; the calendar reads Apple Health or Health Connect and changes no storage, sync or contract.

- [ ] Star an exercise in the picker, on the Exercises page and on the exercise page: the star stays after force-quitting and reopening the app.
- [ ] A second account on the phone starts with no favourites.
- [ ] In the picker, tapping the star does not select the row; tapping the row still selects it.
- [ ] Favourites come first in the picker only while the search is empty; typing keeps the normal search order.
- [ ] The Favourites chip filters the list and combines with the muscle and equipment filters; with no favourites it shows "No favourites yet. Tap the star on an exercise to add it."
- [ ] With the keyboard up, the picker still shows at least 5 rows.
- [ ] Progress calendar: a day with a BeyondRep workout is shaded by its minutes (under 30, 30 to 59, 60 or more), and a day with an Apple Health or Health Connect workout from another app shows a dot.
- [ ] A workout from another app that overlaps a BeyondRep session is not counted twice (one session, no extra dot or minutes).
- [ ] Tap a day with one workout: it opens. Tap a day with several: the day sheet lists them and each row opens. On an iPad, the workout opens in the detail pane.
- [ ] Total sessions, week streak and workout time include workouts from other apps; volume does not.
- [ ] Health not connected: Progress shows BeyondRep workouts only and no error.
- [ ] VoiceOver and TalkBack read each day, for example "3 December, 45 minutes, 2 workouts, 1 from another app", and "3 December, no workout".
- [ ] Light mode, dark mode and 200% text keep the calendar, legend and stars readable.

## Workout rating (#126, device checks, none run)

**Before any TestFlight build that uploads a rating or note, the owner must run the manual Codemagic `supabase-database` job (preview, then apply, with the full reviewed commit SHA) for migration `20261201100000_workout_feel_note.sql`.** Until then an upload carrying `feel` or `note` is rejected by the server. Nothing here has run on a device (ADR-0020, implemented in source).

- [ ] Finish a strength workout, pick 7 and type a note: history shows "Felt 7/10" and the note; the backup contains both after sync.
- [ ] Finish and skip both: the workout is saved as before and shows "Add how it felt".
- [ ] Finish an activity: the sheet asks for effort and a note, with no 1 to 10 "feel" row; the note shows in history.
- [ ] Edit the rating and note from history: "Saved." shows after the local save, and the edit uploads as the next revision.
- [ ] Edit while offline, then go online: the edit uploads once.
- [ ] Edit the same workout on two phones: conflict review shows the notes (and "Felt N/10") for both versions; "Keep mine" and "take theirs" still work. While it waits, Edit shows "Resolve the backup conflict first".
- [ ] Restore on a second phone: the rating and note appear; restoring an edit onto a phone that has the older version updates them.
- [ ] The cloud JSON export contains `feel` and `note` once the edit has uploaded (an edit not yet uploaded is not in it).
- [ ] Delete the workout: both values are gone locally and on a restored copy.
- [ ] An older build restoring a workout with a rating or note shows the unknown-key pause; update every install.
- [ ] The rating and note appear nowhere in Apple Health, Health Connect, the watch apps or telemetry.
- [ ] Light mode, dark mode, 200% text and an iPad: the Finish sheet with the keyboard up, the history section and the edit sheet stay readable and Finish stays reachable.

## Input sheet device QA (owner actions, none done)

The text input sheet (Start an empty workout, Rename workout, Rename program, Description, New and Edit exercise) is implemented in source, **not released or device-verified**. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| The sheet sits directly on top of the keyboard, with the field and the button visible, in light and dark mode | not run | not run |
| Tablet width (840 dp or more): the sheet stays readable and sits on the keyboard | not run | not run |
| Large text (200 %) on a small phone: the sheet scrolls and nothing is cut off | not run | not run |
| The keyboard done key confirms a single-line field; the Clear and Close buttons work | not run | not run |

## Unified activities PR 1 / #152 — Apple Watch follower (not run)

PR #156 merged at f67f0eb; all six head CI workflows passed. Physical checks remain not run; no new database migration. Install matched iPhone/watch builds from the same commit, signed in and paired. First verify existing phone-only GPS and strength following; enable the existing Health save setting if testing fallback/reconciliation and authorize watch workout access.

| Physical check | Result |
|---|---|
| Start indoor walk/run/cycle, outdoor walk/run/cycle/hike and sports from phone; watch shows correct type, no strength sets, owner metrics and ticking clock | not run |
| Outdoor walk/run and cycling with location and new HealthKit distance read permissions granted/denied/revoked on Apple Watch (first prompt and existing install): phone keeps recording, saved watch Health workout has native distance when available, no fabricated distance or raw route transfer | not run |
| Watch follows pause/resume/finish/discard; pause for at least 2 minutes, verify 30-second paused heartbeat and working Resume, disconnect/rejoin, 15-second active cadence, terminal cannot reopen | not run |
| Watch finish while GPS tracking holds/checkpoints route at tap; phone history has one summary with GPS provenance; optional manual distance/effort/note absent when watch finishes | not run |
| Swim remains phone-only; phone saves correct swim type; strength following unchanged | not run |
| Phone finish with watch offline >10 min; fallback Health entry later reconciles via workout_link to one correctly typed Health workout; BeyondRep distance remains phone distance | not run |
| Native session launch, wrong/stale configuration, app relaunch and screen lock; no incorrectly typed Health copy | not run |
| No GPS coordinates or vitals in live state, cloud, logs or telemetry; account switch and deletion checks | not run |

CI, format, analyze, Flutter tests, Swift and native watch build must pass before device handoff. Owner deferred PR 1/2 hardware acceptance to PR 4; hardware evidence remains a release gate.

## Unified activities PR 2 / #153 — P0b feasibility (not passed)

Draft ADR-0023; synthetic probe removed per review (historical ff08b41). See [device runbook](superpowers/specs/2026-12-02-apple-watch-route-feasibility.md). Paired route transport and forward migration implemented in source. No HealthKit route permission implemented. Hardware transfer, private staging, storage benchmark, Health route attachment/readback, migration/re-pair and baseline PR 1 checks remain not run. Owner records hardware results at PR 4 before release, per updated #127 decision. No production probe.

### PR 2 review follow-up — implementation and deploy gate

P1/P3/P4/P5 source: forward validator `supabase/migrations/20261202123000_watch_origin_activity.sql`; 49-case pgTAP suite (12 additional tests); native standalone recorder and live follower; protected Watch route archive and outline/history; atomic phone route import; separate WatchConnectivity file exchange and durable receipt markers, durable background grant and protected native iPhone staging, queued control/file delivery, phone manifest fallback, local/paired tombstones, account cleanup, saved per-account on-by-default setting. Full database job passed on 84c69b0 (run 46882322360, job 143464597630); latest full CI still required. Reviewer asked for timestamped SQL directly; earlier migrations untouched. Before **any** app build uploads watch-origin activities, owner runs manual `supabase-database` preview then apply with reviewed full commit SHA. Agents never deploy or merge.

HealthKit workout-route consent/read/share/attachment is explicitly deferred per the review's allowed option; no new Health route permission. Native workout and distance behavior remain existing HealthKit behavior. Route storage cap is provisional (1,000,000 total points on Watch; stop capture without evicting the only unsynced copy).

| PR 4 physical acceptance (matched builds) | Evidence |
|---|---|
| Standalone indoor/outdoor walk/run/cycle/hike, denied location/HealthKit, active/paused/resume/finish/discard and process death; one summary and one native Health workout where authorized | not run |
| 15s active/30s paused owner metrics, reconnect, commands, no double-counted distance | not run |
| On by default and still on after an app restart; turn off and restart: stays off; from Account & sync, phone-to-Watch and Watch-to-phone completed route; independent route ACK after durable commit, screen lock/disconnect/relaunch/re-pair; disable cancels staging, no effect on local recording or summary sync | not run |
| Complete a Watch workout with phone app suspended/not open; route arrives before/after summary, survives process restart; repeat phone-to-Watch with watch app not open. Verify OS delivery, not assumed after force-quit. | not run |
| Recent routes queue without charging; historical backfill waits for charging, max four files per direction, no repeated delivered-route sends; native battery/power measurements. | not run |
| Corruption, mismatch, stale peer/account, bounds, interrupted transfer and replays; verify no location bytes in logs/telemetry/cloud/export, protected storage excluded from unintended backup and OS transfer behavior | not run |
| Delete on phone while Watch offline and switch off; reconnect, durable deletion tombstone, no resurrection; sign out purges acknowledged copies and hides unsynced old-account routes; account deletion erases all matching routes/staging/receipts | not run |
| Existing phone route map and Watch outline/history; measured archive capacity and battery; recovery from surviving same-account copy after pairing change (not guaranteed on erase or unpair) | not run |

Physical checks deferred to PR 4, before release. No native device or hosted deployment claimed.


### Unified activity — Wear OS parity (issue #154, P6–P7)

Source work in PR #158; no deployment, release or physical-device evidence. Matched phone/watch builds required. Owner must apply the existing PR 2 forward migration through the manual supabase-database workflow before any watch-origin activity upload; no new migration is needed here.

- P6: native Health Services indoor/outdoor walk/run/cycle and outdoor hike, platform-measured distance when available, durable activity checkpoint and atomic summary/outbox, permission fallback and restore, local bounded route archive, route outline/history and explicit local route deletion, existing Android workout_health inbox exports the activity type/distance. Missing metrics are not invented.
- P7: transient MessageClient live link with a unique nearby app peer and bound account, both strength and activity directions, lifecycle commands, durable command/revision checks, active activity 15-second and strength/paused 30-second send cadence. No live raw route or vitals. Swimming remains phone-only.
- **Fail closed:** Nearby-only Wear route delivery cannot be established from the native contract: [Data Layer overview](https://developer.android.com/training/wearables/data/overview) explicitly allows all clients to use Google cloud paths; [ChannelClient](https://developers.google.com/android/reference/com/google/android/gms/wearable/ChannelClient) does not expose a Bluetooth-only route selector. A nearby-node observation is not an atomic routing guarantee. No route transport or route staging enabled, no assets workaround, no route hash/index in cloud, no new Health Connect route consent. The approved plan permits this deferral. Route replication, independent receipt/deletion propagation, re-pair recovery and Health Connect attachment/readback remain outstanding and cannot be claimed. Watch-local route deletion is explicit; sign-out quarantines the sole route copy irrespective of summary ACK; account wipe removes it.
- Provisional limits: 200,000 points/4,096 segments per activity, 1,000,000 points across local archives, accuracy up to 25 m, breaks on pause/resume, restore and >30 s gap. Capture stops accepting points on capacity; show incomplete warning; no silent eviction. Measured storage and battery remain unverified.

| PR 4 physical acceptance (matched builds) | Evidence |
|---|---|
| Strength live in both directions; supported phone activities and sports; swim exclusion; pause/resume/finish/discard, reconnect, duplicate commands and simultaneous starts | not run |
| Standalone activities offline, permission grant/deny/revoke, unavailable sensors, foreground service, process death, summary ACK/import/export and correct Health Connect type/distance | not run |
| 15 s activity / 30 s paused and strength cadence, local clock, stale ordering, terminal behavior, battery and small round screen | not run |
| Outdoor loop, tunnel, stationary jitter, route segments, preview/history, capacity warning, sign-out/rebind, account wipe and explicit local deletion | not run |
| Raw route not present in backup/export/live/logs, protected device storage, Android Play location/foreground-service declarations | not run |
| Nearby-only native channel including disconnect/reroute, bidirectional transfer/receipts/deletion, upgrade recovery and consent-gated Health Connect route attachment/readback | blocked/deferred; no production transfer |

CI evidence is recorded in the PR; source changes and tests are not device proof. No agent merge or deployment.

## Watch build level and route cleanup (device checks, none run)

Source only; no deployment or device evidence. No database migration and no Supabase job are needed. Ship the phone, Apple Watch and Wear OS builds from the same commit: an older watch build rejects the new `deleted_workouts` context entry and the new `link_revision` field on every message until it updates, which is the case the new "update needed" notice exists to explain.

| Check | Evidence |
|---|---|
| Matched builds: no "update needed" on the phone Today card, the Account & sync watch row, or either watch's Home and sync screen | not run |
| Old (pre-level) watch build with new phone: the old watch rejects every new message (one-time break); the phone shows "Update BeyondRep on your watch" only after the old watch sends a workout, otherwise "Waiting for the watch"; after updating the watch everything clears | not run |
| New watch with an older phone build: watch Home shows "Update BeyondRep on your phone/iPhone", the sync screen explains it | not run |
| Wear OS: record an outdoor walk, let it sync, delete it on the phone; the watch's activity history no longer lists it and its route is gone | not run |
| Wear OS: an unsent watch activity deleted on the phone is not lost before its summary reaches the phone | not run |
| Wear OS: sign out on the phone, sign in as a different account; the first account's routes of activities the phone already received are gone from the watch, while a route whose activity has not synced yet stays. Signing back in as the same account (no other account in between) keeps them | not run |
| Wear OS: a long outdoor recording with an existing route archive keeps logging points without stutter (capacity check no longer counts per point) | not run |
| iPhone: a route that arrives in the background without its summary is dropped after 7 days and offered again by the watch when the summary is there | not run |

## Widgets foundation (#83 PR 1, device checks, none run)

Source only; no deployment or device evidence. No `supabase-database` job is needed for PR 1 (no migration), and no widget is visible yet: widgets arrive in PRs 2-4. The checks cover the snapshot file and the `beyondrep://open` links.

| Check | Evidence |
|---|---|
| Android: `adb shell am start -a android.intent.action.VIEW -d beyondrep://open/health/sleep in.beyondrep.app` opens Sleep | not run |
| Android cold start: kill the app, then `adb shell am start -a android.intent.action.VIEW -d beyondrep://open/progress in.beyondrep.app` opens Progress | not run |
| iOS simulator: `xcrun simctl openurl booted beyondrep://open/train` opens Train | not run |
| Android: a link sent while the app runs opens in the existing task (no second app instance in recents) | not run |
| A crafted link `beyondrep://open/../x` opens Today | not run |
| Signed in, a link opens its destination; signed out, a link opens sign-in then Today (the link is dropped and not replayed after sign-in or into another account) | not run |
| Flutter's own deep linking stays off: no `beyondrep://` link ever shows go_router's error page | not run |
| After sign-out, `adb shell run-as in.beyondrep.app ls no_backup/widgets` shows no snapshot | not run |
| The snapshot updates after finishing a workout (`run-as` file time changes) | not run |

## Android widgets (#83 PR 2)

Implemented in source; no deployment and no device evidence. No `supabase-database` job is needed (no migration), and there is no Dart behaviour change apart from a test. The Glance unit tests run in `mobile_ci` (step "Android widget unit tests"); no hosted run is recorded yet. All device checks below are not run.

| Check | Evidence |
|---|---|
| Add, resize and remove each of the 13 widgets | not run |
| Every widget in light and dark | not run |
| Every widget at the largest font size | not run |
| Signed out, widgets show "Open BeyondRep to set up" | not run |
| Account switch: widgets show nothing from the previous account | not run |
| Midnight expiry turns health values to "—" | not run |
| Sunday week rollover | not run |
| Every tap destination with the app closed and with the app open (it reuses the running app) | not run |
| Metric widget: configure, reconfigure and cancel | not run |
| Launcher preview images in the widget picker | not run |
| Time zone change (rollover may be hours off until the app next publishes) | not run |
| Small layouts at 2x2 on a real launcher | not run |
| Force-stop, battery optimisation and OEM task killers, then wait past midnight (expiry relies on WorkManager; after a force-stop, values can stay until the app next opens) | not run |

## iPhone and iPad widgets (#83 PR 3)

Implemented in source; no deployment and no device evidence. No `supabase-database` job is needed (no migration). The Swift package `BeyondRepWidgetCore` (`apps/mobile/ios/Packages/`), the WidgetKit extension `BeyondRepWidgets` (iOS 17+, bundle id `in.beyondrep.app.widgets`, embedded into `Runner.xcodeproj` by `tool/embed_widget_target.rb`) and the App Group snapshot bridge (`group.in.beyondrep.app`) are covered by the GitHub Actions workflow `watchos_smoke.yml` on macOS: at commit f78013290776948b1179120f1700e1e986adbc69 the core package tests pass in the `watch` job and the unsigned app build with the embedded extension passes in `ios-with-watch` (macOS CI). The signed archive and the TestFlight upload were not run. All device checks below are not run.

Apple setup the owner does (after the code is done, before the next TestFlight build from main):

1. In Certificates, Identifiers & Profiles:
   - Create the App Group `group.in.beyondrep.app`.
   - Enable App Groups on the App ID `in.beyondrep.app` and tick that group.
   - Create the App ID `in.beyondrep.app.widgets` with App Groups enabled and the same group ticked.
2. Regenerate the App Store profile `beyondrep_app_store`, since the App ID changed, and create a new App Store profile `beyondrep_widgets_app_store` for `in.beyondrep.app.widgets` with the "Apple Distribution" certificate.
3. Upload both profiles to Codemagic.
4. `codemagic.yaml` lists `beyondrep_widgets_app_store` in the TestFlight workflow's `provisioning_profiles` (added in PR 3 with owner approval, 2026-12-05).

**Until steps 1 to 4 are done, a TestFlight build from main fails at code signing of the archive** (Runner's profile lacks the App Group entitlement and the extension has no profile), not at export. Merging is safe, but the next TestFlight build depends on this setup.

| Check | Evidence |
|---|---|
| Add, resize and remove each widget on iPhone and iPad | not run |
| Lock Screen accessories locked and unlocked (health values hidden while locked) | not run |
| StandBy (health values hidden while locked) | not run |
| Light, dark and tinted (accented) rendering | not run |
| Largest text size | not run |
| VoiceOver | not run |
| Midnight expiry with the app closed | not run |
| Sunday week rollover with the app closed | not run |
| Every tap destination, cold start and with the app already running | not run |
| Metric widget: Edit Widget, change and cancel | not run |
| Sign-out and account switch: widgets show nothing from the previous account | not run |
| After a restart, before first unlock (the snapshot file is protected until first unlock) | not run |
| After a restart, widgets recover after the first unlock without opening the app | not run |
| Time zone change (the Sunday rollover may be hours off until the app next publishes) | not run |
| Signed archive and TestFlight upload (also needs the Apple setup first) | not run |

## Watch complications and Tiles (#83 PR 4)

Implemented in source; no deployment and no device evidence. No `supabase-database` job is needed (no migration). The watch link moves to build level 3 (`plans_snapshot` gains a `training` object), so the phone and both watches must update together: a watch below level 3 rejects the new `plans_snapshot` until it updates. Swift runs only on macOS CI (`watchos_smoke.yml`) and the Wear `:app` module only in `mobile_ci` job `wear_os`; neither run is recorded here for this change.

Apple setup the owner does (after the code is done, before the next TestFlight build from main):

1. Enable App Groups on the App ID `in.beyondrep.app.watchkitapp` and tick `group.in.beyondrep.app`.
2. Create the App ID `in.beyondrep.app.watchkitapp.widgets` with the same group.
3. Regenerate `beyondrep_watch_app_store`. Create `beyondrep_watch_widgets_app_store` ("Apple Distribution").
4. Upload both to Codemagic with exactly those reference names.

`codemagic.yaml` lists `beyondrep_watch_widgets_app_store` in `provisioning_profiles` (owner-approved 2026-12-05). **Until steps 1 to 4 are done, a TestFlight build from main fails at archive code signing.**

Play Console: before a Wear OS release, complete the background body sensors declaration for `BODY_SENSORS_BACKGROUND` (passive heart rate on the watch face). Also confirm the permission list from the merged manifest of a CI build (WorkManager adds its own).

| Check | Evidence |
|---|---|
| Each Apple Watch complication family on several faces | not run |
| Smart Stack widgets on the Apple Watch | not run |
| Each Wear OS complication on several faces | not run |
| Each Wear OS Tile (Today, Training, Recovery, Consistency) | not run |
| Taps open the right screen, cold start and with the app running, on both watches | not run |
| Midnight expiry with the app closed, on both watches | not run |
| Time zone change (a flight): health values expire at the new local midnight, on both watches | not run |
| Sign-out and account switch: nothing from the previous account on either watch | not run |
| Locked watch: Apple Watch hides health values; Wear OS shows nothing before first unlock | not run |
| Ambient and always-on mode | not run |
| Phone disconnected | not run |
| Wear OS passive permission prompt, and a denial | not run |
| Battery over a day with passive monitoring | not run |

## Phone widgets refresh steps in the background (device checks, none run)

Bug: iPhone and Android widgets showed the steps and active energy from the last time the app ran. Fix in source (ADR-0024 amendment 2026-12-09): native background refresh of those two values only; energy, sleep, heart and weight still change only when the app runs (rebuilding the whole snapshot in the background is a later option A). No database job.

Before the next TestFlight build: in the Apple developer portal open App ID `in.beyondrep.app`, HealthKit capability, tick Background Delivery, regenerate `beyondrep_app_store` and upload it to Codemagic with the same reference names, or archive signing fails. Before a Play release: declare the Health Connect background read permission in Play Console's health permissions form.

- [ ] iPhone: connect health, open the app once, add a Steps widget, close the app and walk 300+ steps: within about an hour the widget moves without opening the app.
- [ ] iPhone after a restart and a first unlock: the widget still updates without opening the app.
- [ ] iPhone, health disconnected or permission off, then the app opened once: widgets show no steps; nothing shows 0. (A permission revoked while the app stays closed keeps the last written steps until the app next runs.)
- [ ] iPhone locked the whole time while you walk 300+ steps: note when the widget updates. HealthKit data cannot be read while the phone is locked, so it may only move after the next unlock (if so, the ADR-0024 amendment says "after unlock").
- [ ] iPhone with no widgets or health never connected, a day on battery: no unusual background activity (the wake exits after a small file read).
- [ ] Android: connect health in the app (the Health Connect screen now also asks for background reading), close the app, walk 300+ steps: the Steps widget moves within about 15 to 30 minutes.
- [ ] Android with background reading denied: the widget behaves as before (updates when the app opens).
- [ ] Open the app after either: its own values replace the patched ones with no flicker back to old numbers.

## Complications update without opening the app (device checks, none run)

Bug: Apple Watch complications (steps first noticed) stayed stale until the watch app was opened, because only a foreground health read rewrote the complication file. Fix in source: a background refresh task every 15 minutes (a hint to the system, a few per hour at most) that re-reads HealthKit and republishes. The system sets the real timing (a few wake-ups per hour, more with a complication on the active face), so expect delays. HealthKit background delivery also wakes the app when new steps, sleep, HRV or resting heart rate arrive (owner approved 2026-12-09). It needs the `com.apple.developer.healthkit.background-delivery` entitlement: before the next watch build, in the Apple developer portal open the watch App ID `in.beyondrep.app.watchkitapp`, HealthKit capability, tick Background Delivery, regenerate `beyondrep_watch_app_store` and upload it to Codemagic under the same reference name, or archive signing fails. Refresh tasks and observer wake-ups share the system's background budget.

- [ ] Apple Watch: with the watch app closed, walk 300+ steps; within about an hour the Steps complication moves without tapping it (expect delays; the system sets the timing).
- [ ] Reboot the watch, unlock once, do not open the app: the complications refresh within about an hour.
- [ ] Open and close the app: no extra battery drain over a day (Settings, Battery) versus before.

## Steps and sleep complications keep moving (device checks, none run)

Bug (2026-12-11): the Steps and Sleep complications kept old values until the app was opened. Steps: both watches showed the larger of the phone's count and the watch's own count, and the phone's count (sent only when the phone app runs) is usually higher, so the face stuck on it. Fix in source: steps now show the phone's count plus the steps the watch recorded since the phone counted (never below either). Apple Watch: the next background refresh is now requested before the health read, so a refresh that expires mid-read no longer stops the chain; each task is completed once; a wake from the phone (WatchConnectivity) also re-reads health; after a write only the complication kinds whose content changed reload (no longer all 10), so frequent step updates do not spend watchOS's daily background reload budget; a phone clock up to 5 minutes ahead of the watch's still gets a steps baseline, and a failed baseline query keeps the held one for the same phone count. Wear OS: a passive steps batch inside the 10 minute window now schedules a delayed update instead of being dropped; new journal table `passive_baseline` (`user_version` 6). Follow-up (2026-12-12): reloading only the changed kinds still let Steps spend its own budget by evening, so overnight and after waking the face stayed on dashes until the app was opened; background reloads are now spaced to at most one per kind every 40 minutes (36 a day, under the budget's low end), a value that appears on a face showing a dash (the day's first steps, last night's sleep) and a new day reload at once (also Friday to Saturday, whose timeline dates match), a held-back reload is caught up by the next wake, a time-zone change reloads every complication once, a cold launch straight into the app counts as open, and reloads while the app is open are not limited (ADR-0012 amendment 2026-12-12). Known limit: on Wear OS, Sleep, HRV and resting HR come only from the phone, so they still change only when the phone app runs. No database job, no contract break (the golden cases gain an optional `device.steps_baseline`).

- [ ] Apple Watch: open the phone app (it sends its step count), close both apps, walk 500+ steps: within about an hour the Steps complication rises above the phone's count without tapping it (the system sets the timing).
- [ ] Apple Watch: sleep with the watch on, wake up and do not open either app: the Sleep complication shows last night within about an hour of waking.
- [ ] Apple Watch: leave the watch app closed for a day: the Steps complication keeps changing through the day.
- [ ] Apple Watch, reload budget: with Steps, Sleep, Energy and Weekly training on the face and the watch app closed all day, walk in the evening (after 18:00): the Steps complication still rises within about an hour, and the other complications have not frozen on old values.
- [ ] Apple Watch, after a normal day: wear the watch all day with the watch app closed (do not open it in the evening either), sleep with it on, and in the morning do not open either app: within about 30 minutes of waking the Sleep complication shows last night and the Steps complication shows a value (not a dash), without opening the app.
- [ ] Apple Watch, Friday night to Saturday: with the watch app closed, keep Steps and Weekly training on the face past midnight from Friday to Saturday: after midnight Steps shows a dash (not Friday's count), and the first steps on Saturday show within about an hour, without opening the app.
- [ ] Wear OS: open the phone app, close it, walk 500+ steps and stop: within about 10 minutes the Steps complication shows the phone's count plus those steps.
- [ ] Wear OS: upgrade from the previous build: existing journal opens (version 5 to 6), workouts and binding kept.

## Readable watch complications (device checks, none run)

UI only on both watches; no database job and no change to the watch link. Round complications show the kind's symbol with the value (owner chose option A, 2026-12-07), and the Energy ring shows a bolt where the clipped word "Energy" was. Wear OS text and ranged complications carry a per-kind icon.

- [ ] Apple Watch, Modular or Infograph face, circular slots: Energy shows a ring with 66 in the middle and a bolt in the gap, with nothing clipped; Sleep shows a bed over "5h 20m"; Steps, HRV, Resting HR and Active kcal each show their symbol over the number.
- [ ] Weekly training and Muscle recovery circular: an open ring with "2/4" and a calendar or figure symbol.
- [ ] 41 mm watch and the largest text size: the value shrinks to fit and the symbol stays visible.
- [ ] Locked watch: health values are hidden, the symbol still shows which complication is which.
- [ ] Wear OS: on a face with short-text slots, each BeyondRep complication shows its icon with the value (faces that draw only text still show the number).
- [ ] Wear OS ranged slots (Energy, Weekly, Recovery): the icon shows inside the ring where the face supports it.

## Logger Previous column (device checks, none run)

UI only; no database job.

- [ ] On an iPhone, log 45 kg × 12 in a workout, then start the same workout again: Previous shows "45 × 12" in full, with no "…".
- [ ] A heavier value such as 102.5 × 12 shrinks slightly to fit instead of being cut; at 200% text it is still whole.
- [ ] A previous set logged in lb while this set is in kg shows its unit ("100lb × 12"); tapping it still copies the values.

## Apple Watch follows a phone workout: set values and one notice (device checks, none run)

UI and watch logic only; no database job. Ship phone and watch from the same commit as usual.

- [ ] Start a quick workout on the phone with an exercise that has no previous values, let the watch join, and lock the phone. The watch shows 10 reps; tap Log set without turning the crown: the set is ticked on the phone with 10 reps (before, the watch said "Your iPhone didn't take that").
- [ ] Log set 1 at 7.5 kg × 10 from the watch, then go to set 2: the watch starts set 2 at 7.5 kg × 10, and Log set saves exactly that.
- [ ] A timed exercise with no seconds: the watch shows 30 s and Log set saves 30 s.
- [ ] A set the phone already has values for (a routine target) starts from those values on the watch.
- [ ] Put the phone out of reach and log two sets: one "Couldn't save" notice shows at a time, not a stack. Try again resends that set; Dismiss shows the next notice, if any.
- [ ] A previous set of 12 kg (off the watch's 2.5 kg crown step): the watch shows 12.5 kg for the next set and Log set saves 12.5 kg, never a weight other than the one shown.
- [ ] Repeat the first row with the phone unlocked and BeyondRep open, and again with the phone locked in a pocket for several minutes.

## Unified activities PR 4 / #155 — consolidated release hardening (P8, nothing run)

Checkpoint P8 of the [approved plan](superpowers/plans/2026-12-02-unified-watch-activities.md). This is the single place the owner records hardware evidence for the whole epic: physical acceptance for PRs 1-3 was deferred here by the [owner's test-sequencing update](https://github.com/mishraaditya595/BeyondRep-Health/issues/127#issuecomment-7342718662). The PR 1, PR 2 and Wear OS sections above stay as the per-PR record; their rows are still not run and are repeated here in the order to test them.

**Nothing below has been run.** No build exists from these commits, no device has been tested, no hosted deployment has happened and no release is approved. Source review and CI are not device evidence. A failed gate is either fixed or explicitly rescoped by the owner before release.

### Checkpoint to commit

| Checkpoint | Work | Merge commit |
| --- | --- | --- |
| P0a, P2 | Apple Watch follows phone activities (#152) | PR #156, `f67f0eb` |
| P0b, P1, P3-P5 | Standalone Apple Watch activities and paired route sync (#153) | PR #157, `dc58526` |
| P6, P7 | Wear OS standalone activities and live link (#154) | PR #158, `d479f0f` |
| P8 follow-ups | Watch build level 2 and Wear OS route cleanup | PR #159, `cbed142` |
| P8 | This section, the consolidated gates and the review record | this PR |

### Before the test session (owner actions, none done)

- [ ] Run the manual `supabase-database` job (preview, then apply) with the full reviewed SHA `dc5852646ed910a641951a63ae443f5f66e8e04b` for `20261202123000_watch_origin_activity.sql`, **before** any build uploads a watch-origin activity.
- [ ] Build the iPhone, Apple Watch and Wear OS apps from the **same commit**. Build level 3 is in force: an older watch or phone app refuses every `watch_link` message until both sides update.
- [ ] Apple signing: the watch App IDs, App Groups and profiles listed under "Watch complications and Tiles" above are in place.
- [ ] Play Console: the Wear OS location, foreground-service and body-sensors declarations listed under "Store and compatibility gates" below are submitted.

### 1. Baseline before the new work (not run)

| Check | Evidence |
| --- | --- |
| Phone-only GPS walk, run and cycle still record, save and show their map and splits | not run |
| Phone-started strength workout with the Apple Watch following, and the same on Wear OS, unchanged | not run |
| Pairing, watch workout import and the existing Health export settle still behave as before | not run |

### 2. Apple Watch follower, PR 1 rows (not run)

Repeat of the PR 1 matrix above, which stays the authority on detail.

| Check | Evidence |
| --- | --- |
| Phone starts indoor and outdoor walk/run/cycle, outdoor hike and sports: the watch shows the right type, no strength sets, owner metrics and a ticking clock | not run |
| Watch location and HealthKit distance permissions granted, denied and revoked (first prompt and an existing install): the phone keeps recording, the watch Health copy has native distance when available, nothing fabricated, no raw route moves | not run |
| Pause at least 2 minutes (30-second paused heartbeat, working Resume), resume, finish, discard, disconnect and rejoin, 15-second active cadence, a terminal state cannot reopen | not run |
| Watch finish while GPS is tracking: one phone summary with GPS provenance, route checkpointed at the tap | not run |
| Swim stays phone-only and saves as before; strength following unchanged | not run |
| Phone finish with the watch offline more than 10 minutes: the fallback Health entry reconciles to one correctly typed Health workout; BeyondRep distance stays the phone's | not run |
| Native session launch, stale configuration, app relaunch and screen lock: no wrongly typed Health copy | not run |

### 3. Standalone Apple Watch and routes, PR 2 rows (not run)

| Check | Evidence |
| --- | --- |
| Standalone indoor and outdoor walk/run/cycle/hike, denied location or HealthKit, active/paused/resume/finish/discard and process death: one summary and one native Health workout where authorized | not run |
| 15 s active and 30 s paused owner metrics on the phone mirror, reconnect, commands, no double-counted distance | not run |
| Route transfer setting on by default and still on after a restart; turned off it stays off; phone-to-Watch and Watch-to-phone completed routes; independent route ACK only after a durable commit; screen lock, disconnect, relaunch and re-pair; disabling cancels staging without touching recording or summary sync | not run |
| A Watch workout finished with the phone app suspended or closed: the route arrives before or after the summary and survives a process restart; the same phone-to-Watch with the watch app closed; OS delivery verified, not assumed | not run |
| Recent routes queue without charging; historical backfill waits for charging, at most four files a direction, no repeated sends of a delivered route; native battery and power measurements recorded | not run |
| Corruption, mismatch, stale peer or account, out-of-bounds values, an interrupted transfer and replays; no location bytes in logs, telemetry, cloud or export; protected storage excluded from unintended backup | not run |
| Delete on the phone while the Watch is offline and the switch is off; on reconnect the deletion tombstone holds and nothing resurrects; sign-out purges acknowledged copies and hides an unsynced old-account route; account deletion erases every matching route, staging file and receipt | not run |
| Phone route map and Watch outline/history; measured archive capacity and battery; recovery from a surviving same-account copy after a pairing change (not guaranteed after erase or unpair) | not run |

### 4. Wear OS parity, PR 3 rows (not run)

| Check | Evidence |
| --- | --- |
| Strength live both directions; supported phone activities and sports; swim excluded; pause/resume/finish/discard, reconnect, duplicate commands and simultaneous starts | not run |
| Standalone activities offline, permission grant/deny/revoke, missing sensors, foreground service, process death, summary ACK, import, export and the right Health Connect type and distance | not run |
| 15 s activity and 30 s paused and strength cadence, local clock, stale ordering, terminal behaviour, battery and a small round screen | not run |
| Outdoor loop, tunnel, stationary jitter, route segments, preview and history, capacity warning, sign-out and rebind, account wipe and explicit local deletion | not run |
| No raw route in backup, export, live state or logs; protected device storage; Play location and foreground-service declarations | not run |
| Wear route transfer and Health Connect route attachment stay off (fail closed, ADR-0023): the watch offers no cross-device route recovery and nothing route-shaped crosses the Data Layer | not run |

### 5. Build level and route cleanup, PR #159 rows (not run)

The rows under "Watch build level and route cleanup" above are part of this gate, including an old watch build with a new phone, a new watch with an old phone, Wear route deletion following a phone deletion, the account-switch purge and the 7-day iPhone staging expiry.

### 6. Cross-platform regression (not run)

| Check | Evidence |
| --- | --- |
| One BeyondRep workout and one Health workout per activity, whichever device started it; history, Progress, energy, muscle load and training load count it once | not run |
| An activity on each of the three devices on the same day: no duplicate, no double distance, correct day boundaries in the owner's time zone | not run |
| A watch-origin activity backed up, then restored on a second phone of the same account: summary and provenance survive, routes behave per ADR-0023 | not run |
| Account separation: sign in as a second account, no activity, route or live state of the first appears anywhere, including the widgets and complications snapshot | not run |
| A watch-origin activity in the JSON export and in `Account & sync`: summary only, no coordinates | not run |

### 7. Accuracy, battery and storage (not run)

| Measurement | Evidence |
| --- | --- |
| Outdoor track loop of a known distance on phone, Apple Watch and Wear OS: quantified error, no fabricated distance | not run |
| Stationary jitter and a tunnel or underpass: segments break, splits stay on one basis, missing stays missing | not run |
| Battery drain per hour for a phone-owned activity with a following watch, and for each standalone watch activity, at the 15-second cadence; whether 15 s stays the right value | not run |
| Measured route archive size per hour on each device against the provisional caps (1,000,000 points on the Watch; 200,000 points and 4,096 segments per Wear activity) and the capacity warning before any eviction | not run |

### 8. Privacy and security gates (not run)

| Gate | Evidence |
| --- | --- |
| No coordinates, route file, route hash or index, or vitals in Supabase rows, the JSON export, live `session_state`, logs or telemetry, checked on the wire and in the database | not run |
| Route staging and archives are account-bound and protected on all three devices, and excluded from iCloud, iTunes and Android backups | not run |
| Cross-account and stale-peer delivery attempts are refused; a replayed transfer cannot resurrect a deleted route | not run |
| Account deletion and sign-out leave no route, staging file or receipt behind on any device | not run |

### 9. Accessibility gates (not run)

| Gate | Evidence |
| --- | --- |
| VoiceOver on the iPhone activity screens and TalkBack on Android read each metric with its unit, and the stale, paused and update-needed states are announced, not only coloured | not run |
| 200% text on the phone activity screens and the route card: nothing clipped or cut off | not run |
| VoiceOver on the Apple Watch activity and route screens, including the controls and the route outline, on a 41 mm watch | not run |
| TalkBack and font scaling on a small round Wear OS screen, with 48 dp targets | not run |

### 10. Store and compatibility gates (not run)

| Gate | Evidence |
| --- | --- |
| App Store privacy answers and Play Data Safety from `docs/PRIVACY_POLICY_INPUTS.md` 6.1 and 6.2, rechecked against what the watches now collect | not done |
| Play Console: foreground service (location) declaration with its video, the Wear OS location permission declaration, and the background body-sensors declaration for Wear | not done |
| The website privacy page and the in-app privacy text describe watch-recorded routes and routes moving between paired devices | not run |
| Public (non-matched) release compatibility: `watch_link` capability negotiation is still absent and is a public-release gate, not an internal one; mixed builds refuse messages and retain their undelivered data | not run |
| Older **phone** build and the cloud: a watch-origin activity or a `platform_measured` distance makes an older app report `invalid_activity` and pause cloud restore for that account until it updates. Confirm on a device with an older build, and that updating clears it | not run |
| Owner release decision recorded here with the device and OS versions actually used | not done |

### 11. Source review record (this PR, no device evidence)

A read-only review of the merged PR 1-3 source for privacy and security, accessibility, and mixed-version and store compatibility. Nothing here was device-tested, and the findings are not fixed in this PR: each needs its own small change with a test, or is a gate above.

**Privacy and security.** The payload, export, live-state, validation, purge and file-protection paths were checked and hold: the cloud payload carries only the six activity summary keys and the server validator closes the key set, the live contract rejects unknown keys and pace without distance, no route or activity file logs anything, route packets are validated before allocation, the receipt is sent only after a durable commit, and every route file, marker and grant is protected and excluded from backup. Open findings:

| Finding | Severity | Action |
| --- | --- | --- |
| A route file received over WatchConnectivity is read and staged but its delivered copy is never deleted (`apps/mobile/ios/Runner/WatchLinkBridge.swift`, `apps/watch_os/Sources/Connectivity/PhoneLink.swift`); the OS inbox is not the protected, backup-excluded directory the feature hardens | medium | Delete the delivered file after reading and sweep the inbox at launch. Until then, the device check "no location bytes outside protected storage" in section 8 must look in the app container, not only in the route archive |
| The route map tile cache is cleared on account deletion but not on sign-out, so tiles of areas the user moved through outlive the session | low | Clear it in the sign-out path too |
| The WatchConnectivity delegates commit staging with `DispatchQueue.main.sync`, so a stalled main thread blocks route staging and ACKs silently | low | Note it in ADR-0023 or add a timeout |
| No pgTAP case for an extra **top-level** key on a watch-origin activity (coordinates inside `activity` are pinned) | info | One more case in `workout_watch_origin.test.sql` |
| Route copying is on by default per account, so a first pair backfills existing phone routes to the watch without a prompt (owner decision 2026-12-02) | info | Make sure the release copy says so |

**Accessibility.** The phone mirror, status banners and watch follower are in good shape: notices are live regions with full text and never colour alone, metrics merge their label and value, the kit is used throughout and the 2x and narrow-phone tests exist. Open findings:

| Finding | Severity | Action |
| --- | --- | --- |
| Wear OS "Phone out of reach" is a `BrTag`, which clears its semantics, so TalkBack never announces that the controls are disabled | high | Use readable text, as the Apple Watch does |
| Wear OS and Apple Watch standalone activity screens show the clock and distance with no label or semantics, so a screen reader reads a bare number | high | Label each metric and reuse the existing metric helpers |
| The Routes-on-Apple-Watch setting is a tappable card with "· On" in its title instead of `NsSwitchRow`, so it reads as a button, not a toggle | medium | Use `NsSwitchRow` |
| The phone mirror's activity metrics print raw text ("Pace: 5:30 /km") instead of `NsMetricValue`, bypassing the metric colours and reading "slash k m" | medium | Mirror `activity_session_body.dart` |
| The failed-command note is a fixed row of two buttons, which can overflow a 320 dp phone at 2x text; the 2x test never shows a failed command | medium | Wrap it and extend the test |
| Smaller: watch set-box labels read "kg 20" rather than "Weight 20 kilograms", the new watch buttons miss the 44 pt minimum, route outlines have no label on Wear, route-history rows are three VoiceOver stops, "Moving: 540 s" is spoken as raw seconds, and a paused activity says nothing but "Resume" | low | Fold into a watch accessibility pass |
| Pre-existing: a follower set value can only be changed with the Digital Crown, which VoiceOver claims, so with VoiceOver on it cannot be changed (same shape as the existing set page) | medium, pre-existing | Track separately, not an epic regression |

**Mixed version and store.** `link_revision` is detection only: there is no capability negotiation, and a single additive key makes a whole message fail on an older build, which is why phone and watches must ship from the same commit. Undelivered data is retained rather than dropped, which was verified. Two further findings: an older **phone** build pauses cloud restore for the whole account on a watch-origin activity (gate row in section 10), and its "Cloud restore paused" message does not tell the user to update, unlike the program equivalent. `docs/SYNC_PROTOCOL.md` and `docs/PRIVACY_POLICY_INPUTS.md` are corrected in this PR for watch origin, `platform_measured`, the watch route stores, the Wear permissions and the missing Play declarations.

### 12. Review findings fixed in source (device checks, none run)

The findings of section 11 that had their own fix. Source only, no migration and no Supabase job; phone, Apple Watch and Wear OS still ship from the same commit.

| Check | Evidence |
| --- | --- |
| iPhone and Apple Watch: copy a route in each direction, then look in the app container (through a sysdiagnose or a container dump): no leftover route file in the WatchConnectivity inbox, only the protected archive | not run |
| Sign out on the phone: the route map tile cache is gone (the next route map redraws its tiles), and signing in as another account shows no tiles of the first | not run |
| Account & sync on iOS: "Routes on Apple Watch" is a switch; VoiceOver says "switch, on" or "off" rather than reading the state out of the title, and turning it on still asks first | not run |
| Watch mirror of a phone activity: VoiceOver reads "Distance 5.00 kilometres", "Moving time 12 minutes 34 seconds" and "Pace ... per kilometre", and the metrics carry the documented colours | not run |
| Watch mirror with a failed command at 200 % text on a small phone: the note and its two buttons wrap instead of squeezing the text | not run |
| An older build meeting a cloud change it cannot read: the paused card tells the user to update BeyondRep, and Review sync issues still retries | not run |
| Apple Watch standalone activity: VoiceOver reads each metric with its name, says "Paused" while paused, and every button is at least 44 pt | not run |
| Wear OS follower with the phone out of reach: TalkBack says "Phone out of reach"; the activity screen reads each metric with its name and says "Paused"; the route outline and the update notice are reachable, the notice at 48 dp | not run |

## Copper palette (device checks, none run)

Implemented in source, **not released or device-verified**. UI only: no database change, no `supabase-database` or `supabase-functions` job and no deploy order. Phone and watches do not have to ship from the same commit for this change (no contract changed). Nothing here has run; Swift and Android `:app` build on CI only.

| Check | Evidence |
| --- | --- |
| Phone, light and dark: Today, Train, Progress, Health and the logger show warm surfaces and copper actions with no lime or cool blue-grey left; text is readable on cards, tags and the selected tab | not run |
| Phone, light and dark: training numbers are copper, activity (steps, active kcal) is soft green, and the training calendar, strength trend use the copper ramp with legible day numbers, and week dots are copper | not run |
| Tablet and iPad, light and dark: same palette in the two-column layout, navigation rail and split screen | not run |
| Route map, light and dark: copper (dark) or `#A05228` (light) route line, sand steady pace, warm dark map with blue water, readable place labels | not run |
| Apple Watch: Train, set page, rest, summary and Overview use the warm dark values; Log set, Start, Save workout and Done are copper with dark text | not run |
| Wear OS app: same screens as Apple Watch, with the Next card's Start copper | not run |
| Wear OS Tiles and complications: warm background and copper accents, readable in ambient mode | not run |
| iOS widgets and Android widgets, light and dark: warm background, copper accent, readable text | not run |

## App icon: uphill runner on copper (device checks, none run)

Assets only: no code, migration or Supabase job. The source artwork is in `docs/brand/`.

| Check | Evidence |
| --- | --- |
| iPhone home screen, Spotlight and Settings show the copper runner icon, not the Flutter placeholder; TestFlight upload accepts the 1024 px icon (no alpha) | not run |
| Apple Watch app grid and Watch app on the iPhone show the runner inside the circle, with the path ends not cut off | not run |
| Android phone launcher on a circle mask and a squircle mask shows the whole runner; with themed icons on (Android 13+), the monochrome runner shows | not run |
| Wear OS launcher shows the runner icon instead of the default robot; the BeyondRep complication shows the runner mark tinted by the face | not run |
| beyondrep.in browser tab, home screen bookmark (apple-touch-icon) and the header logo show the copper runner | not run |

## Fatigue levels on muscle recovery (device checks, none run)

Implemented in source, **not released or device-verified**. UI and on-device calculation only: no database change, no `supabase-database` or `supabase-functions` job and no deploy order. No contract changed, so phone and watches do not have to ship from the same commit. Swift and Android `:app` build on CI only.

| Check | Evidence |
| --- | --- |
| Phone, light and dark: after a leg day the Progress body map shows heavy muscles in brick, moderate in copper, light in sand and recovered in grey; the legend reads Recovered, Light, Moderate, Heavy | not run |
| Phone: the muscle list under the map reads one line per level ("Heavy: Quads, Glutes"), heaviest first; at 2x text on a small phone the legend and lines wrap without clipping | not run |
| VoiceOver and TalkBack read the map as "Body map. Heavy fatigue: …. Moderate fatigue: …. Light fatigue: …." | not run |
| A 60 minute walk shows the legs as Light at most, and the legs are back to Recovered 12 hours after the walk; two walks in a day stay Light | not run |
| iOS and Android Muscle recovery widgets, light and dark: each load bar takes its level colour and the spoken row includes "heavy fatigue" (or light, moderate) | not run |
| Apple Watch Muscle recovery page and complication: bars in level colours, VoiceOver reads "Chest, heavy fatigue, 70 percent load"; tinted faces stay one colour | not run |
| Wear OS Muscle recovery page and tile: bars in level colours, TalkBack reads the level and load | not run |

## Quick effort after each set (device checks, none run)

Implemented in source, **not released or device-verified**. UI only: RPE was already a set field, so no database change, no `supabase-database` job and no deploy order. Watch contracts unchanged; phone and watches need not ship from the same commit.

| Check | Evidence |
| --- | --- |
| Phone logger, light and dark: tick a working set and Easy, Good, Hard, Max appear under it; tap Hard and a "Hard · 1 left" tag replaces them; tick the next set and the question moves | not run |
| Warm-up sets are never asked; tapping the tag reopens the choices; the set options sheet still edits the exact RPE | not run |
| 2x text on a small phone and a tablet: the four choices wrap without clipping | not run |
| VoiceOver and TalkBack read "Set 2 effort: Hard, 1 rep left" and the tag "Set 2 effort Hard, change" | not run |
| Paused workout: the choices and the tag cannot be changed | not run |
| Apple Watch and Wear OS: after Log set, "How hard was it?" shows Easy, Good, Hard, Max and Skip and still closes itself after 5 s; the chosen effort shows on the phone's set row | not run |
| Apple Watch 40/41 mm at the largest text size: the question scrolls and Skip is reachable | not run |
| The effort shows in workout history detail as before ("RPE 9") and feeds muscle fatigue | not run |

## Catalogue release 6 (coverage expansion, device checks, none run)

Owner actions on a physical iPhone and an Android phone. Nothing here has run; release 6 is generated in source and not published to any Supabase project.

- [ ] Deploy order: the owner has read the review sheet, merged, and the `supabase-database` job has applied `20261208120000_catalog_release_6.sql`. No app update is needed, and a phone picks the release up on its next check or with pull to refresh.
- [ ] The Exercises page shows the new exercise count (517 in the generated release). Searching "thigh adductor" still finds nothing until stage 2 of the [spec](superpowers/specs/2026-12-07-catalogue-expansion-design.md); searching "farmer" finds nothing until stage 3.
- [ ] Searching "hang snatch" finds Barbell hang snatch; "wide-grip bench" finds Barbell wide-grip bench press; "medium grip incline" and "incline bench press medium grip" still find Incline barbell bench press; "chain press" finds Barbell bench press with chains.
- [ ] Add a Box jump or a Jump squat (conditioning exercises) to a workout: it logs reps with an optional load, and the muscle recovery body map still draws.
- [ ] Scroll and search the larger list on a low-end Android phone: no stalls, and the equipment and muscle group chips still combine with search.

## Catalogue release 7 (new muscles and mobility, owner actions, none done)

Release 7 (`20261215100000_catalog_release_7.sql`, 619 exercises, schema 2, `minAppCatalogSchema` 2) is generated in source only: **not published to any Supabase project, released or device-verified**. It adds 17 adductor, neck and hip flexor exercises and 85 non-training mobility exercises, including Warm-up ([CATALOG.md](CATALOG.md#release-7-new-muscles-and-mobility)). Review sheet first: the borderline rows are listed at its top. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: `20261208130000_muscle_vocabulary_v2.sql` is applied to the project **before or with** release 7; never release 7 alone | not run | not run |
| Deploy order: after merge, the `supabase-database` job (preview, then deploy) has applied `20261215100000_catalog_release_7.sql`, and the `supabase-storage` job has uploaded the 87 new drawings | not run | not run |
| The Exercises page shows 619 exercises; "thigh adductor" finds Hip adduction machine; "neck" finds the six neck training exercises and the neck stretches; "warm-up" finds Warm-up | not run | not run |
| "Warm-up & mobility" chip lists the stretches, foam-roll and balance moves; Foam roller in the equipment menu filters to the foam-roll moves | not run | not run |
| Log Warm-up, a stretch and a Copenhagen plank in one workout: the first two save as warm-ups with no load; the plank is timed and shows on the inner thigh of the recovery map | not run | not run |
| A neck exercise and a hip flexor exercise: after Finish the neck (front and back) and front of the hip shade on the body map; the workout backs up | not run | not run |
| New drawings show for Seated straight-leg raise, Lying leg crossover and Kneeling camel stretch (or the fallback tile until the storage job has run); Couch stretch and Spiderman lunge show the fallback tile | not run | not run |
| Scroll and search the 619-exercise list on a low-end Android phone: no stalls | not run | not run |

## Catalogue release 8 (loaded holds and strongman, owner actions, none done)

Release 8 (`20261215110000_catalog_release_8.sql`, 648 exercises, schema 2, `minAppCatalogSchema` 2) is generated in source only: **not published to any Supabase project, released or device-verified**. It adds 29 exercises: loaded holds (`duration_load`), timed conditioning and strongman lifts ([CATALOG.md](CATALOG.md#release-8-loaded-holds-timed-conditioning-and-strongman)). Review sheet first: the borderline rows are listed at its top. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: the carry, sled and sprint build is with testers **before** release 8 is published (see [Carry, sled and sprint logging, phone](#carry-sled-and-sprint-logging-phone-device-checks-none-run)); then the `supabase-database` job (preview, then deploy) applies `20261215110000_catalog_release_8.sql` and the `supabase-storage` job uploads the 16 new drawings | not run | not run |
| The Exercises page shows 648 exercises; "farmer" finds the dumbbell and trap bar farmer's holds; "atlas" finds Atlas stone load; "burpees" finds Burpee | not run | not run |
| Log a Weighted plank and a Dumbbell farmer's hold: load and seconds with "Start timer", load optional; history reads "20 kg × 45 s" | not run | not run |
| Log a Battle rope wave (seconds only) and a Tire flip (reps and load): both save and the recovery map draws | not run | not run |
| An install still on a build from before the carry, sled and sprint build: release 8 downloads, the loaded holds are missing from the pickers and every other exercise shows | not run | not run |
| New drawings show for Atlas stone load (a stone, not the trainer), Tire flip and Battle rope wave; Dumbbell crucifix hold keeps the fallback tile | not run | not run |

## Catalogue release 9 (distance exercises, owner actions, none done)

Release 9 (`20261215120000_catalog_release_9.sql`, 668 exercises, **schema 3, `minAppCatalogSchema` 3**) is generated in source only: **not published to any Supabase project, released or device-verified**. It adds 20 `distance_load` exercises: carries, sleds, sprints and the rowing machine ([CATALOG.md](CATALOG.md#release-9-carries-sleds-sprints-and-rowing-by-distance)). Review sheet first: the borderline rows are listed at its top. Every row is not run.

| Check | iOS | Android |
| --- | --- | --- |
| Deploy order: publish release 9 only after every TestFlight and Android install is updated to the carry, sled and sprint build (see [Carry, sled and sprint logging, phone](#carry-sled-and-sprint-logging-phone-device-checks-none-run)) and release 8 is live; then the `supabase-database` job (preview, then deploy) applies `20261215120000_catalog_release_9.sql` and the `supabase-storage` job uploads the 9 new drawings | not run | not run |
| An older build with release 9 live shows "Update BeyondRep to get the latest exercises." and keeps its cached release 8 | not run | not run |
| The Exercises page shows 668 exercises; "farmer's walk" finds Dumbbell farmer's carry; "prowler" finds Sled push; "yoke walk" finds Yoke carry; "rowing" finds Rowing machine | not run | not run |
| Log a Dumbbell farmer's carry and a Sled push: load and metres, load optional; history reads "24 kg × 40 m"; the exercise page shows Longest distance | not run | not run |
| Log a Sprint and a Rowing machine set with the load blank: they save, count as working sets and add no volume | not run | not run |
| Templates and programs show no distance exercise; adding a Sled push to a program reads "3 sets" | not run | not run |
| New drawings show for Sled push, Yoke carry, Rowing machine and Sandbag bear hug carry (the sandbag load drawing); Barbell Zercher carry keeps the fallback tile | not run | not run |

## Rest timer vibration (device checks, none run)

Implemented in source, **not released or device-verified**. No database change, no `supabase-database` job and no deploy order. Watch contracts and the watch build level are unchanged, so phone and watches need not ship from the same commit, but the watch follower buzz needs the new watch builds. New permissions: iOS notifications (asked the first time a rest starts), Android `SCHEDULE_EXACT_ALARM` ("Alarms & reminders"). Design: [rest timer vibration](superpowers/specs/2026-12-09-rest-timer-vibration-design.md).

| Check | Evidence |
| --- | --- |
| iPhone, app open on the workout: a light tap at 10 s left and a stronger buzz at 0; a 10 s rest only buzzes at 0 | not run |
| iPhone locked in a pocket: "Rest ends in 10 s" and "Rest over, next set" arrive on time and vibrate; nothing shows workout values | not run |
| First rest asks for notification permission; after denying, the in-app buzz still works and nothing else is asked again in that run | not run |
| Android phone locked, "Alarms & reminders" allowed: both notifications vibrate on time | not run |
| Android, "Alarms & reminders" not allowed: the Settings hint and Allow show; Allow opens the system page; buzzes may be late but arrive | not run |
| -15 s, +15 s, Skip, Pause, Finish, Discard and sign-out during a rest: pending buzzes move or disappear; no stale notification fires; returning to the app clears delivered ones | not run |
| Control Centre pull or a split-screen dialog during rest: one buzz each, never two | not run |
| Settings "Rest timer vibration" off: the phone never buzzes or notifies; turning it back on works from the next rest | not run |
| Apple Watch own workout, wrist down: tap at 10 s left, buzz at 0, once each | not run |
| Apple Watch following a phone workout: the watch taps and buzzes; the phone stays silent and the iPhone does not forward a second buzz to the watch | not run |
| Walk away with the phone during a phone workout the watch joined: once the watch is unreachable, the phone buzzes from the next rest change | not run |
| Apple Watch following, wrist down for a whole rest: only the watch buzzes (the phone hears the watch's join every 30 s) | not run |
| Phone showing a workout that runs on the Apple Watch: only the watch buzzes | not run |
| Wear OS own workout and following an Android phone workout, screen off: short pulse at 10 s left, long pulse at 0; phone silent while following | not run |

Android posts the two buzzes on two notification channels, "Rest ending soon" (short vibration) and "Rest over" (long vibration), with a monochrome small icon; the user can change either in the system notification settings.

## Drop sets (PR 1 phone and cloud, device checks, none run)

Implemented in source, **not released or device-verified**. **A database migration is needed:** run the manual `supabase-database` Codemagic job with the full merge commit SHA (`20261210100000_set_drops.sql`) **before** any app build that uploads drops. The watch apps (PR 2) are not part of this change. Design: [drop sets](superpowers/specs/2026-12-10-drop-sets-design.md).

| Check | Evidence |
| --- | --- |
| Logger: type reps on a working set, tap "Add drop" (or the badge, then "Add a drop"): a drop line appears with 80% of the weight; fill reps; tick the set: one set row, one rest timer for the whole set | not run |
| On a set that is already ticked, add a drop, type its reps: it saves by itself about a second later (no rest timer, no second tick); removing a drop saves at once; a half-typed drop line shows no error and waits | not run |
| Tick set 1, then tick set 2: set 1 no longer shows "Add drop" (a drop it already has stays); the latest ticked set still does | not run |
| A set with 5 drops hides the add buttons; a drop with weight but no reps refuses to save and says why; the x removes a line | not run |
| Warm-up and timed sets do not offer drops; changing a set with drops to Warm-up removes them | not run |
| Next session: the Previous column shows "60 x 6" with "↓ 50 x 4" under it; tapping it fills the drops too | not run |
| Workout history, Progress volume and the muscle recovery map count the drops (volume goes up by load x reps of each drop) | not run |
| After the DB job: finish a workout with a drop, sign in on a second phone or reinstall: the drop restores on the set; before the job the upload is refused and stays queued | not run |
| Light, dark, tablet width and large text: drop lines stay aligned with the weight and reps columns | not run |

## Drop sets (PR 2 watches, device checks, none run)

Implemented in source, **not released or device-verified**. Needs PR 1's database migration first (see above). **Ship the phone and both watches from one commit:** the watch link level goes from 3 to 4, so an older phone or watch shows the "update needed" prompt and rejects a message that carries drops.

| Check | Evidence |
| --- | --- |
| Apple Watch own workout: on a working set tap "+ Drop"; the crown changes the drop weight (starts at 80% of the weight above), tap its reps box and change reps; Log set once: one rest timer; the set row on the phone shows the drop line | not run |
| Apple Watch: Remove drop, five drops hide "+ Drop", warm-up and timed sets show no "+ Drop"; the RPE sheet after the set keeps the drops | not run |
| Wear OS own workout: same checks (rotary crown moves the focused drop box) | not run |
| Watch workout finished and synced: the phone's history, volume and recovery count the drops; a workout restored on a second phone shows them | not run |
| Apple Watch or Wear OS following a phone workout: no "+ Drop" is offered; a drop logged on the phone survives when the watch logs the next set | not run |
| Log a set with a drop on a watch, then fix its reps from the phone's mirror of the watch workout: the drop stays | not run |
| Old phone with new watch (or the reverse): the update prompt shows and nothing is lost | not run |

## Exercise history and records (device checks, none run)

Implemented in source, **not released or device-verified**. UI only: no DB job, no watch change, no new permission, storage or sync. Everything is computed on the phone from completed workouts already stored. Design: [exercise history and records](superpowers/specs/2026-12-10-exercise-history-and-records-design.md).

| Check | Evidence |
| --- | --- |
| Tap an exercise name in an active workout: its page opens with Summary and History tabs; back returns to the workout with typed set values intact | not run |
| Tap an exercise name in a past workout (Progress, history detail): same page; an exercise without a library entry is plain, untappable text | not run |
| Summary chart: range pills 1M, 3M, 6M, 1Y, All and the three metric pills change the line and the big number; one session shows one point and a number | not run |
| A warm-up set is in History (labelled Warm-up) but in no record and not in the chart | not run |
| A drop set raises Best set volume and Best session volume but not Heaviest weight, est. 1RM or Set records | not run |
| An exercise logged in lb shows lb (the unit of the latest set); a mix of kg and lb sessions compares correctly | not run |
| A timed exercise shows Longest time and Best session time, no weight rows; a bodyweight exercise shows Most reps | not run |
| An exercise never logged shows "No sets logged yet." on both tabs; the technique cues no longer appear on the exercise page | not run |
| History card tap opens that workout; with the history read failing, "Try again" reloads without blocking the page | not run |
| Tablet (840 dp and wider): Summary in two columns; light and dark; large text; a screen reader reads the tabs as selected or not and the chart summary | not run |


## Finished workout page (device checks, none run)

Implemented in source, **not released or device-verified**. Phone only: no DB job, no migration, no watch or contract change, no new permission, storage or sync. Muscles worked, heart rate (read fresh from the existing own-workout health read and kept in memory only) and PR badges are computed on the phone from data already there. Design: [workout body map](superpowers/specs/2026-12-10-workout-body-map-design.md).

| Check | Evidence |
| --- | --- |
| A watch workout shows, in order: Workout details, Muscles worked, Heart rate (graph with start and end time, Low, Avg and High in bpm, source line), How it felt, Exercises | not run |
| On Android, or on iOS without a Health receipt, a phone strength workout shows Muscles worked but no Heart rate card and no Active energy row | not run |
| A watch walk or run shows the Heart rate card (it used to show avg and max in the details grid) but no Muscles worked and no sets | not run |
| A walk or run shows neither Muscles worked nor sets; its own facts stay | not run |
| Workout details: Volume, Working sets and Exercises in one row, a divider, then a full-width Active energy row with a heart icon (Calories on Android); the row is missing without health data | not run |
| A set that beats every earlier completed working set of the exercise shows one PR badge (PR weight, PR 1RM, PR set or, for a timed hold, PR time) and a screen reader lists all kinds earned; a tie, the first time doing an exercise and warm-ups show none | not run |
| Drops sit under their set and count towards PR set; every set, warm-ups and timed sets included, is listed | not run |
| How it felt: a pencil button (48 dp, "Edit how it felt") at the top right opens the same sheet; with nothing logged the card shows one "Add how it felt" line | not run |
| Light, dark, tablet (840 dp and wider), 200% text and a screen reader on a workout with all cards | not run |

## Bodyweight volume (device checks, none run)

Implemented in source, **not released or device-verified**. Phone only: no DB job, no migration, no watch or contract change. The latest body weight is read from Apple Health / Health Connect when volume is shown and held in memory only; nothing is stored or synced. Design: [bodyweight volume](superpowers/specs/2026-12-10-bodyweight-volume-design.md).

| Check | Evidence |
| --- | --- |
| With a logged weight in Health, a workout of pull-ups with no added weight shows volume (about body weight x reps) on its page, in the history list and in the week overview | not run |
| Push-ups count 65% of body weight, inverted rows 60%, pull-ups and dips 100%; added weight is added on top | not run |
| With no weight in Health, Health not connected or access denied, a pull-up-only workout shows no volume, as before | not run |
| In the logger a bodyweight exercise shows "+kg" above the weight field and the note "Added weight is optional"; a weighted exercise shows "kg" and no note; saving with the field empty works | not run |
| Warm-ups and timed sets add no body weight | not run |
| Light, dark, tablet and 200% text for the logger note | not run |


## Exercise images and logger stats (ADR-0025)

Implemented in source in stages, **not released, deployed or device-verified**. **Deploy order:** (1) the `supabase-database` job applies `20261211100000_exercise_images_bucket.sql`; (2) the `supabase-storage` job (preview, then deploy with the full reviewed commit SHA) builds and uploads about 8 MB of drawings; (3) only then an app build that shows images. Until the upload exists the app shows fallback tiles. No watch change.

| Check | Evidence |
| --- | --- |
| Bucket `exercise-images` is public, accepts only WebP and JSON, and an anonymous client cannot upload | not run |
| `https://<project>.supabase.co/storage/v1/object/public/exercise-images/v1/index.json` opens without a login | not run |
| First view of an exercise online shows the drawing; the same exercise offline later shows the cached one | not run |
| Airplane mode on first view shows the tinted tile, no error or spinner loop | not run |
| Airplane mode switched on mid-download leaves no broken image; the next view retries | not run |
| Starting a workout, going offline, then opening it still shows its exercises' images | not run |
| Custom exercises and the 55 exercises without a drawing show the tile | not run |
| Lat pulldown shows the Wide-Grip Lat Pulldown drawing (needs a fresh `supabase-storage` run after this change merges) | not run |
| Light, dark, tablet, 200% text and reduced motion (frame 0 only) | not run |

| Check (logger stats strip) | Evidence |
| --- | --- |
| A new strength workout shows Volume 0, Sets 0 and an empty body map at the top of the logger list; the strip scrolls away with the list | not run |
| Ticking a working set updates Volume and Sets and shades the worked muscles (secondary lighter); warm-ups and unticked sets change nothing | not run |
| Pull-ups with a logged weight in Health add body weight to Volume; drops add to Volume | not run |
| Walk, run and other timed activities show no strip | not run |
| At 200% text the strip drops the body map and nothing overflows (320 dp, light, dark, tablet) | not run |

| Check (pictures beside exercises everywhere) | Evidence |
| --- | --- |
| The drawing shows beside the name in the Exercise library, the Add exercises picker, Swap, a workout's edit page, a template, a finished workout and the exercise options sheet | not run |
| Rows stay compact in the picker with the keyboard up; at 200% text the library card drops the picture and nothing overflows | not run |
| Exercises without a drawing and custom ones show the tinted tile in each place | not run |

## Carry and sled sets (server)

Implemented in source, **not deployed, released or device-verified**. Server and contracts only (PR 1 of [carry, sled and sprint logging](superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md)): workout sets accept `distance_meters` (1 to 100000 m, never with reps) and program exercise snapshots accept the `duration_load` and `distance_load` input modes. An app build uploads either only once catalogue release 8 is live (the phone's mode gate, [ADR-0027](adr/0027-carry-sled-sprint-logging.md) decision 7). **Deploy order:** run the manual `supabase-database` Codemagic job (preview, then deploy with the full reviewed commit SHA) with `20261215090000_distance_sets_and_carry_modes.sql` **before** any app build from the phone PRs of this stage. Then update every TestFlight and Android install to that build before using a second device: an older build refuses a restore page with a distance set (`unsupported_field`) and pauses program restore on a program with the new modes (`invalid_change`). A phone build with the distance data layer lifts these decode pauses once, on its first restore after the update, and asks for the same page again; until that update, the workout-restore pause clears only when the person taps "Retry restore" on the conflict review page, and the program pause only with "Try again" on the Account page. Safe to deploy at any time: existing rep, timed and drop-set payloads and v1 and v2 programs validate as before. pgTAP ran on a local PostgreSQL 16 with pgTAP 1.3.2 and stubbed Supabase auth, storage and cron objects, not on the Supabase CLI; CI is authoritative.

| Check | Evidence |
| --- | --- |
| Deploy order: the `supabase-database` job has applied `20261215090000_distance_sets_and_carry_modes.sql` to the project under test **before** any app build that uploads `distance_meters` or a program with `duration_load` or `distance_load` exercises | not run |
| After the job, an existing rep, timed and drop-set workout still uploads and restores, and an existing program still backs up | not run |

## Wear OS sleep and steps detail without opening the phone app (device checks, none run)

Bug: on Wear OS the Sleep and Steps detail screens were empty until the phone app ran that day. Fix in source (ADR-0024 amendment 2026-12-14): the phone refreshes the watch's health snapshot from Health Connect in the background every 15 minutes. No database job.

Before a Play release: the Health Connect background read declaration in Play Console's health permissions form must also cover sleep (it is now read in the background for the watch).

- [ ] Android with a Wear OS watch: health on in the app, background reading allowed. Open the phone app once, close it (swipe it away), and the next morning open Sleep on the watch without opening the phone app: last night's hours and stages and the 7-night chart show within about 30 minutes of waking.
- [ ] Same day, walk 300+ steps with the phone app closed: the watch's Steps detail moves within about 15 to 30 minutes, and the 7-day chart has the past days.
- [ ] Open the phone app afterwards: the sleep score, energy, resting heart rate and HRV come back on the watch; nothing flickers to older values.
- [ ] Background reading denied, or health turned off in the app: the watch behaves as before (fills when the phone app runs).
- [ ] Sign out on the phone, or switch account: the watch shows no health from the old account, and nothing reappears after 15 minutes.
- [ ] Phone app left running in the background past midnight: the next morning the watch still gets the new day's sleep and steps.
- [ ] A day on battery with a watch paired: no unusual battery use from BeyondRep in Android's battery settings.

## Strength by muscle in Trends (device checks, none run)

UI only: no database job, no watch change, nothing to deploy. The separate Strength trend card, its exercise dropdown and kg/lb toggle are gone; Trends (Weekly and Monthly tabs alike) holds a monthly Strength change section for the last 6 months.

| Check | Result |
| --- | --- |
| Progress, light and dark: no Strength trend card; Trends shows Strength change, "Monthly · last 6 months", under both tabs | not run |
| With logs in 2+ months for a muscle: its chip is selectable, up to 4 lines draw in copper, sand, rose, taupe, and each shown muscle lists its exercises with load from → to and a percent | not run |
| A month with no workout for a muscle shows a dotted bridge, not a drop to zero | not run |
| A muscle logged in one month only is not offered as a chip and is dimmed "not enough data" in "All 17 muscles" | not run |
| No muscle with 2 months of logs: one "Not enough strength data yet" message, no chart | not run |
| Loads show in lb when the latest loaded set was logged in lb | not run |
| Large text on a small phone: chips wrap, nothing clips | not run |


## Glass surfaces (ADR-0029, stage 2 of #218; device checks, none run)
UI only: no database job, no watch change, nothing to deploy. The tab bar, every bottom sheet (`showNsSheet`, `showNsActionSheet`, `showNsInputSheet`) and the logger rest bar use `NsGlass`. The theme's bottom sheet is now transparent and the kit draws the surface and drag handle. The rest bar has nothing scrolling behind it, so it is tint and border only (no blur layer).

| Check | Result |
| --- | --- |
| iPhone, light and dark: tab bar and sheets frosted over the page, text readable, handle visible | not run |
| Low-end Android: scroll a long list under the tab bar; frame rate feels the same as before. If not, set `NsGlass.blurEnabled = false` for Android | not run |
| Android "remove animations" and iOS "Reduce Motion": tab bar and sheets are solid, no blur | not run |
| Open the exercise picker, an action sheet and a text input sheet: keyboard lifts the input sheet, rows tap with ink, nothing clips at 200% text | not run |
| Tablet 1024 and 1366 width: sheets and tab rail unchanged in layout | not run |

## Dot-matrix numbers (ADR-0029, stage 3 of #218; device checks, none run)
UI only: no database job, no watch change, nothing to deploy. Four values are drawn as dot-matrix numbers (`NsDotNumber`): the rest countdown in the logger, the Energy score on Today and on the Health Energy card, the leading "PR" of a PR tag on a finished workout, and the "BR" brand mark on the sign-in page. Everything else stays plain text. Screen readers read the real value (for example "Rest 1:24", "Energy 77 of 100, Good", "PR weight"); above 130% text size these fall back to plain text. The Energy cards were not put on glass: nothing scrolls behind them, so there is nothing to frost.

| Check | Result |
| --- | --- |
| Logger, light and dark: the rest countdown is dots in the time colour, readable at arm's length, ticks each second, and shows `0:00` then "Rest done" | not run |
| Rest across 9:59 to 10:00 and +15 s past 9:59: no clipping or jump in the row | not run |
| Today Energy card and Health Energy card: score in dots in the energy colour, band word and ring unchanged | not run |
| Finished workout with a PR set: tag shows PR in dots then the kind in text; VoiceOver and TalkBack read "PR weight" | not run |
| Sign-in page: BR dot mark above BeyondRep, not announced by the screen reader | not run |
| 200% text: all four fall back to plain text with no overflow | not run |

## Muscle map as dots (ADR-0029, stage 4 of #218; device checks, none run)
UI only: no database job, no watch change, nothing to deploy. The front and back body figures (Progress muscle recovery, the finished workout page, the exercise page and the logger stats strip) are drawn as a field of dots instead of filled shapes. Muscle level colours, legend, labels and screen-reader text are unchanged. The dot positions are worked out once per side and reused. Under 60 dp wide (the logger stats strip) the lattice is coarser and the dots bolder so they stay visible; the neck and hip flexors can vanish there. The plan also listed small goal rows and a chart backdrop; the app has no goal rows, and the chart backdrop is left out to keep the charts plain.

| Check | Result |
| --- | --- |
| Progress, light and dark: both figures read as a body, worked muscles clearly in sand, copper and brick, unworked muscles slightly brighter than the bare body | not run |
| Neck, hip flexors and adductors (small muscles) still show their level colour | not run |
| Low-end Android: opening Progress and the logger stats strip is as fast as before (roughly 2,000 dots per figure at the normal size; the dot positions are worked out on first use, not measured here) | not run |
| Tablet 1024: figures scale with the card, dots stay round and evenly spaced | not run |
| Logger stats strip: mini body map still readable at its small size | not run |

## Glass and dot-matrix combined device gate (ADR-0029, #218; none run)
Stages 1 to 5 are implemented in source and UI only: no database job, no watch change, nothing to deploy. The per-stage rows are in "Glass surfaces", "Dot-matrix numbers" and "Muscle map as dots" above; stage 5 turned the logger stats strip into a glass card (no blur layer, figures stay plain text). Run all of them on one TestFlight and one Play build, then decide whether `NsGlass.blurEnabled` stays on for Android.

| Check | Result |
| --- | --- |
| Logger stats strip, light and dark: glass card with Volume, Sets and the two mini figures, all readable; no blur layer | not run |
| Whole flow on an iPhone: sign in (BR mark), Today (Energy dots), Train, logger (rest dots, glass bar, sheets), finished workout (PR dots, dot map), Progress (dot map) in light and dark | not run |
| Same flow on a low-end Android: no stutter opening sheets or scrolling under the tab bar; otherwise set `NsGlass.blurEnabled = false` there | not run |
| Reduce motion / remove animations and 200% text: solid glass, plain-text numbers, nothing clipped | not run |
| Tablet 1024 and 1366: layouts unchanged | not run |
