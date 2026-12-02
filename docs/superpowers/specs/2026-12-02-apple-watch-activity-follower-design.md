# Apple Watch follows phone activities — PR 1 / P0a and P2

**Status:** Approved scope per [#127 approval](https://github.com/mishraaditya595/BeyondRep-Health/issues/127#issuecomment-7338537530). Implementation tracked by #152. Not built or device-verified.

## Decisions

- Extend ADR-0018 stage 4 and ADR-0012 phone-owned follower. The iPhone is the sole owner of BeyondRep workout, distance and route; the watch runs its own HealthKit workout with correct native activity/location type and independent outdoor GPS distance. It never replaces the phone's distance. No migration, route transfer, platform_measured provenance, standalone watch activity or new crypto in PR 1.
- Support walk, run, cycle, hike and phone-started sports; gate swim completely off the link (phone Health save remains). Strength behavior unchanged.
- Add optional activity variant to session_state with required kind/indoor and nullable distance_meters, moving_seconds and pace_seconds_per_km or speed_meters_per_second. Exercises required and empty for activity. No raw GPS coordinates, vitals or health values in live state. Only pause/resume/finish/discard; reject other commands with not_allowed. Never write a strength HKWorkout for an activity.
- Active activity snapshots every 15 seconds; lifecycle, join/reconnect and command results immediate. While paused, send a 30-second liveness snapshot with unchanged moving time; no active-rate metrics. Existing ended-state resend and strength 30-second cadence retained. Follower uses owner time, paused_seconds/paused_at_utc, not message arrival, for running clock. Latest state ordering must reject stale snapshots even at equal revision; terminal state cannot reopen. No transferUserInfo for live state.
- Request watch location when in use, only for outdoor activity, with explicit rationale. HealthKit uses native distance for its copy where authorized/supported; denied/missing measurements never fabricated. No new raw route storage in PR 1.
- Reuse existing workout_link and planHealthExport settle delay / lookup / SupersedeByWatch. Verify eventual one Health record, including delayed receipts >10 minutes and distance, no unrelated record deletion. Phone continues existing fallback on failed watch save.
- Keep strict v1 decoder policy for matched internal builds; no capability negotiation yet. Owner alone merges/deploys. Update privacy/location disclosures and permission guard; no route moves yet.

## Implementation and verification checkpoints

1. Contract schema and shared fixtures: active/paused/ended activity, invalid kind/swim, invalid exercise payload, missing distance, command rules; Python contract tests and Swift/Dart decoding. 
2. Phone controller: activity gate, owner metric projection (use current GPS state, no coordinates), 15s heartbeat and immediate transitions; idempotent command paths and stored terminal reply. Flutter controller tests.
3. Watch: follower state decoding, monotonic ordering, elapsed clock, activity UI with distance/pace/speed and lifecycle controls, HealthKit configuration and permission/denial paths. Swift core tests and watchOS simulator build; permission guard.
4. Health export regression and privacy documentation; record physical checks in RELEASE.md. Test on paired iPhone/Apple Watch: indoor/outdoor, swim excluded, strength unaffected, GPS denied/granted, disconnect >10 min, end/discard/reconnect and Health duplicates. All device checks initially not run.

## Deferred

P0b (PR 2) requires actual route attachment/readback, re-pair, retention/storage and transport feasibility evidence before dependent work. See [approved plan](https://github.com/mishraaditya595/BeyondRep-Health/issues/127#issuecomment-7337791034). No backend migration or deployment in PR 1.
