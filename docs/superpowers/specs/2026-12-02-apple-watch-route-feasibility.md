# P0b — Apple Watch standalone activity and paired-route feasibility

**Issue:** [#153](https://github.com/mishraaditya595/BeyondRep-Health/issues/153). Parent #127; [approval](https://github.com/mishraaditya595/BeyondRep-Health/issues/127#issuecomment-7338537530). **State:** source-level spike only; no physical device evidence yet. PR 1 merged at f67f0eb; all its head CI checks passed, physical checks still not run. Owner deferred device testing to PR 4; P1/P3–P5 may proceed after source review and automated/native checks. Hardware gates remain not run. No new route permissions, schema, SQL migration or production route transfer in this checkpoint.

## What source inspection and documentation establish

| Question | Evidence | Remaining unknown |
|---|---|---|
| Paired file transport | Existing PhoneLink and WatchLinkBridge each own the WCSession delegate. Apple documents asynchronous transferFile, temporary receive URLs, transfer completion callbacks and paired-device testing. | Actual delivery, lock/background behavior, retries and private staging on supported hardware. |
| Native security | Apple platform security documents encrypted paired-device communication. Existing account_key is a deterministic identifier, not a secret. | Correct active peer/account lifecycle and data protection in the actual app; no claim of an independent cryptographic audit. |
| Health route | HealthKit supports HKWorkoutRouteBuilder.finishRoute(with:metadata:completion:), HKWorkoutRouteQuery and read/share of workout and route types. | Attachment to the correct existing workout, permissions, route-only retry, cross-device availability, recovery and deletion. |
| Storage | Phone RoutePointCodec uses four int32 values (16 bytes/point), with segment boundaries in chunks. WatchJournal has no route table. | Real Watch archive overhead, available storage, lock behavior, performance and retention. |
| Upgrade | Apple describes watch backup and new iPhone pairing, including flows requiring unpairing. | Whether an excluded-from-backup local archive survives the chosen transfer flow; Health route restoration on that specific device/account configuration. |

References (checked 2026-12-02): [WatchConnectivity transferFile](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferfile%28_%3Ametadata%3A%29), [receive delegate](https://developer.apple.com/documentation/watchconnectivity/wcsessiondelegate/session%28_%3Adidreceive%3A%29), [Apple sample](https://developer.apple.com/documentation/WatchConnectivity/transferring-data-with-watch-connectivity), [watchOS security](https://support.apple.com/en-in/guide/security/secc7d85209d/web), [create route](https://developer.apple.com/documentation/healthkit/creating-a-workout-route), [read route](https://developer.apple.com/documentation/healthkit/reading-route-data), [pair new iPhone](https://support.apple.com/en-in/104956), [watch backup](https://support.apple.com/en-in/108358). API availability is not evidence that BeyondRep has executed these paths.

## A. Run the temporary synthetic transfer probe

Historical commit ff08b41 adds a Debug-only probe (removed from the current branch per review). It inside the existing native WatchConnectivity delegates and Watch Sync screen. It sends a deterministic pseudo-random 1 MiB byte payload (not coordinates, account data or health values), echoes it from the paired iPhone, checks exact bytes, and retains the Watch source and echo in its own application-support test directory marked excluded from backup. Phone echo uses protected temporary storage and removes it after transport completion. This is deliberately not the production route protocol or durable ACK implementation. No new dependencies or permissions. Release/TestFlight builds do not include the probe; it has been removed from the implementation branch. Use the historical commit only in a separate diagnostic build.

Prerequisites: Mac/Xcode with an existing signed development setup for both targets, matching iPhone and Watch Debug builds from this branch, physical pair, signed-in test account so Sync screen is reachable. Use the existing Runner workspace and embedded Watch scheme; do not regenerate native projects or change production bundle IDs or signing material. The owner controls installation. If a signed local build isn't available, record blocked; do not expose the probe in the regular TestFlight release job. Simulator file transfer is not a valid substitute.

1. Open both apps; on Watch Home, tap the sync status to open Sync. Tap Send synthetic probe; expect 1 MiB queued.
2. Tap Check probe after receipt. Success is "Round trip verified: 1 MiB each way. Source retained." This means the Watch compared both exact local payloads, not that a real route was imported.
3. Repeat with the phone app backgrounded/locked, then disconnected and reconnected. Record queued-to-echo latency as a rough observation, not a guarantee. No new app should be launched for a real workout during this test.
4. After success, terminate and relaunch Watch app; Check probe again. Verify source/echo still match. Repeat after device restart if convenient. Clear probe when finished. Do not reset/unpair a primary watch just for this spike.
5. Confirm Debug UI is absent in a normal Release build. Inspect data protection/backup attributes on the signed device using development tooling; the test checks exclusion, but does not prove the actual protection class or that OS restores will retain anything. Verify no real GPS, health, account identifiers or file content in logs. The probe's simple echo does not test production account binding, tombstones, retries or durable receipts.

## B. Health route attachment and readback (separate native feasibility experiment)

Not implemented in this PR yet. Use Apple's documented route APIs in an isolated signed test app or a separately reviewed Debug-only experiment, with a test Health environment and explicit permission. Do not write invented routes to a personal Health record or alter unrelated workouts. Test with a short intentionally recorded outdoor activity; report only status/counts, no coordinates or real Health exports. The steps below specify the experiment, not an existing UI.

- Request read/share HKObjectType.workoutType() and HKSeriesType.workoutRoute() plus when-in-use location; demonstrate denied route access still allows normal recording. HealthKit does not disclose read denial directly; an empty query is not proof of absence.
- Start a correctly configured native workout and obtain the route series builder from the live workout builder. Feed filtered timestamped locations with explicit discontinuities in the local archive. Stop location updates at end, finish the workout once, then finish the route with that exact returned workout. Verify source and stable external workout UUID; do not create another workout to retry.
- Query route samples for that workout, read points in batches with HKWorkoutRouteQuery, verify count/order and endpoints privately, and confirm the phone can read the synchronized route with separate authorization. Record whether original segment boundaries survive (assume not until proven).
- Test failure after the workout saves but before route attach, denied/revoked authorization, and readback before attempting retry. Record whether reattachment without a second workout is safe; do not assume route builder survival across process death. Verify cleanup only for the dedicated test record. Leave actual HealthKit write/recovery design gated until results are reviewed.

## C. Storage and migration experiments

- The packed payload at one point/second is 57,600 bytes/hour = 56.25 KiB/hour; 365 one-hour routes are about 20.05 MiB before metadata, indexes, gaps, copies and SQLite overhead. The 1 MiB synthetic probe is roughly 18.2 hours of raw points. Actual archive capacity needs a representative multi-route benchmark with database overhead; do not set a production retention cap on arithmetic alone.
- Record available space from Settings, local probe storage, observed lock/restart behavior and whether backup exclusion is supported. Define a measured storage budget and user-facing cleanup policy in the implementation spec before building the archive. Never silently delete the only unsent route.
- With spare test hardware and backups, exercise an actual iPhone replacement/restore flow documented by Apple. Record whether the Watch app's local archive survives; a re-pair involving erase can destroy it. Re-pair without an archive is not a pass for Watch replay. Do not erase a primary phone/watch or change personal iCloud settings merely to test. Separately verify recovery of the authorized test Health route after supported migration; if no spare device is available, record blocked/not run. No promise of recovery if all copies are gone.
- For same-account replay after a surviving archive: P5 will restore the completed summary, reconcile manifests and import the route once. Different account, deleted workout, stale route and duplicate transfer tests belong to P5, not the synthetic echo.

## D. Evidence form (owner completes with non-sensitive results)

Build SHA, device models, OS versions, Debug signing/install status, test date. Never attach real GPS coordinates, screenshots of private maps, raw Health samples, account identifiers or credentials.

| Gate | Pass criterion | Result |
|---|---|---|
| P0b-1 transfer | Exact 1 MiB each way, foreground/background, interruption/reconnect on physical pair | not run |
| P0b-2 private staging | Backup exclusion, protection/lock behavior observed, release probe absent | not run |
| P0b-3 retention | Synthetic source/echo survive relaunch/restart; measured representative archive overhead/capacity | not run |
| P0b-4 Health | Native workout + route authorized, exact workout identity, readback on watch/phone, denied/retry behavior | not run |
| P0b-5 upgrade | Surviving archive replay feasibility; separately authorized Health recovery; document destructive flows and limitations | not run |
| P0b-6 baseline | PR 1 physical checklist in RELEASE.md passes | not run |
| P0b-7 decisions | Owner reviews proposed ADR-0023, account-switch/retention/consent choices, evidence and any blockers | pending |

**Hardware gate disposition:** Not passed; deferred to PR 4 by owner. A simulator build or documentation alone does not prove hardware feasibility. Do not release until these checks pass or scope is explicitly revised.

## E. Implementation checkpoints in this same PR (physical acceptance deferred)

- P1: read latest validator (currently 20261201100000_workout_feel_note.sql) and all later migrations; extend only activity origin/distance provenance via new forward migration, retain feel/note; shared codecs/fixtures, ObjectBox mapper/import/restore/export and pgTAP. Owner preview/apply before builds upload watch-origin data.
- P3: native standalone walk/run/cycle indoors/outdoors and outdoor hike, crash-safe journal + route checkpoints, activity summary delivery with existing atomic receipt/outbox. No second source of distance.
- P4: extend existing watch-owned phone live screen and controls (15 s active, 30 s paused, immediate lifecycle/command replies); owner stays Watch.
- P5: bounded binary route contract, completed-route import transaction, separate receipt/retry/tombstones, both-device history/preview, re-pair manifest replay and conditional consent-gated native Health route recovery. Preserve segments and avoid incorrect split equivalence.
- Each checkpoint has its own tests and logical commits; one PR, no agent deploy or merge. Probe removed per review; retain evidence matrix for PR 4.
