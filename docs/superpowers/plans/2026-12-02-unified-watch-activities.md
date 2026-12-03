# Unified Activity Tracking — approved implementation plan

**Status:** Owner-approved 2026-12-02; implementation and device verification pending. See [approval](https://github.com/mishraaditya595/BeyondRep-Health/issues/127#issuecomment-7338537530). The 15-second activity cadence supersedes earlier 15-second proposals.

**Owner decisions (2026-12-02):** Four PRs stay. Routes may move between paired devices, should be visible on both, and remain on the watch after sync to support phone upgrades. The recording device's distance is authoritative for BeyondRep. Apple Watch gets location permission and measures its own distance for its Health copy. Swimming is excluded from this epic, including phone-started swim following; the phone continues to save swims as today. Sports remain supported for phone-started following.

### 1. Scope and architecture

- Native Apple Watch and Wear OS standalone indoor/outdoor walk, run and cycle, plus outdoor hike. Follow phone-started supported activities and sports; no swimming on the watch link.
- The starting device owns the session until completion; companion mirrors authoritative state and sends idempotent commands. No mid-session ownership transfer. For phone-owned activities, the Apple Watch independently measures GPS for its HealthKit distance (and, later, its HealthKit route), not as a second BeyondRep route/distance authority. Never combine measurements from two devices.
- Continue recording without phone/internet. Journal checkpoints and completion before displaying Saved; account-bound durable phone import/ACK, then existing ObjectBox outbox/Supabase backup independently.
- Reuse workout model, native SwiftUI/HealthKit and Kotlin/Health Services cores and Flutter screens. No separate backend or direct watch Supabase credentials.
- Exactly one BeyondRep workout; one correct platform Health workout after reconciliation when authorized. Existing energy, muscle load, training load and history count the activity once. Temporary duplicate Health entries during delayed reconciliation must be tested and documented, not described as impossible.
- No raw vitals in cloud or live session_state; retain existing platform Health permissions and Wear workout_health boundaries.

### 2. Distance, live state and GPS accuracy

| Field | Policy |
|---|---|
| Distance, pace/speed, moving time | Owner is authoritative; watch HealthKit measurements separate for phone-owned sessions |
| Distance source | Existing gps and typed; add platform_measured in PR 2 for native wearable measurement/estimate |
| Routes | Account-bound durable archive; replicate owner-recorded route after completion in both directions |
| Watch UI | Offline completed-route preview and minimal access to past routes; richer history UX and retention budget subject to measurement |
| Phone UI | Existing detail, OpenFreeMap vector route map (ADR-0021), splits and offline fallback |
| Supabase / JSON export | Completed summary only; no coordinates, route files, route indexes/hashes or vitals |

Use common synthetic Dart/Swift/Kotlin GPS cases (loops, stationary jitter, tunnels, pauses, recovery). Preserve segment gaps and a consistent distance/moving-time basis for splits. Do not present route-derived splits as matching different native or typed distances. Missing metrics stay missing.

**Live contract:** Keep exercises required and empty for activities; add a bounded activity variant (kind, indoor, distance, moving time, pace or speed with explicit units and nullability). Only pause, resume, finish and discard commands apply; reject strength commands with not_allowed. Add active/paused/ended, missing-distance, command/rejection and swim-exclusion goldens. No raw route points or vitals in live state.

**Cadence:** Extend the existing phoneStateEvery/heartbeat (currently 30 seconds for strength), not an independent competing timer. Activities send latest-wins state every 15 seconds while active (owner decision 2026-12-02, for battery), immediately on pause/resume/finish/discard, join/reconnect and command ACK/rejection (including when paused). While paused, retain the 30-second liveness heartbeat with frozen moving time; no active-rate metric updates. Retain existing terminal resend behavior and reconnect semantics. Tick the displayed clock locally from authoritative started_at_utc, paused_seconds and paused_at_utc, freeze when ended; distinguish elapsed wall time from unpaused workout time and moving time. Use existing HealthKit mirrored session with reachable sendMessage fallback, never queue live state via transferUserInfo. Wear uses corresponding live transport. Ignore stale/out-of-order snapshots even when last_sequence (workout revision) has not changed between GPS updates: define an owner-scoped monotonic snapshot ordering rule including restart/rejoin behavior, terminal-state precedence and golden tests. Fifteen seconds is a starting parameter, subject to device battery testing.

### 3. Route transfer, retention and restoration

- Separate workout completion and route delivery. Workout ACK never deletes the route archive; failed route delivery never blocks workout backup.
- Define a bounded versioned binary route contract (workout UUID, account/peer binding, transfer ID, route version, point count, segment boundaries, timestamps, integrity checksum), explicit byte order and fixtures based on existing packed int32 points. Integrity checksum detects corruption, not authentication.
- Use native paired-device transport security: Apple WatchConnectivity transferFile; Wear nearby ChannelClient with durable retries, not cloud-capable DataItem assets. No custom app-layer encryption or pairing-secret exchange in this scope. account_key is an account identifier, not a secret or encryption key. Validate actual platform protections, trusted peer, nearby-only behavior on Wear (including disconnect/reroute), and protected private staging before enabling transfer. Fail closed or defer route transfer if the agreed privacy boundary cannot be demonstrated; revisit the threat model if a concrete gap emerges.
- Validate sizes, account, peer, timestamp/coordinate bounds, integrity, version and tombstones. Stage bounded files arriving before summary. Import only against known completed outdoor activity; commit route header/chunks/receipt atomically and ACK only after commit. Duplicate/interrupt/reorder cases retry safely.
- Retain completed routes on both devices after ACK. Measure archive budget and actual watch capacity; provide storage management and warnings before eviction. Never silently evict the only unsynced copy. Propagate deletion, reject stale deliveries and handle offline peers/account changes; clear account-scoped data according to existing policy. Exclude raw app archives from unintended OS backups.
- Re-pair/new phone: restore summary, rebind same BeyondRep account and reconcile manifests with surviving watch. Previous ACK does not prevent replay. Preserve owner-recorded BeyondRep route, including when an independent watch HealthKit route exists for a phone-owned session. Minimal historical route access/preview on watch remains required by owner; richer browsing may be reduced after storage/UX tests. If essential storage/retention cannot be met, raise a blocker rather than dropping it silently.
- Additional recovery: authorized native HKWorkoutRouteBuilder/HKWorkoutRouteQuery attached to the existing correctly identified HKWorkout, and Health Connect ExerciseRoute support. Request specific read/write access (HealthKit workout route; Android WRITE_EXERCISE_ROUTE and appropriate read access/consent). No second Health workout to attach a route. The health plugin cannot write these routes; native implementation is required. Verify stable identity, route-only retry/dedup, permissions/revocation, deletion and readback. Platform-reconstructed routes may not preserve original segment/split information and must not silently replace a surviving canonical BeyondRep route. User-managed Health migration/backup is conditional; if all local and authorized platform copies are lost, restore summary only.

### 4. Four PRs — revised sequencing

P0–P8 are internal checkpoints, not additional PRs. Each PR has separate logical commit series per checkpoint, a PR-body checkpoint-to-commit table, relevant automated tests and its own RELEASE.md rows. Review checkpoint by checkpoint. PR 4 does not replace testing in earlier PRs.

| PR | Checkpoints | Deliverable and dependencies |
|---|---|---|
| PR 1 — Apple Watch follows phone activities | P0a, P2 | First approve follower ADR/spec and implement the already-designed Part 1, including live contract, watch location permission, native GPS for HealthKit and existing Health deduplication. No cloud migration, route transfer, new distance provenance or custom crypto. No dependency on Part 2 feasibility spikes. |
| PR 2 — Standalone Apple Watch and route synchronisation | P0b, P1, P3–P5 | After PR 1: Part 2 route/privacy/storage/Health feasibility checkpoint, watch-origin migration and native distance provenance, offline recorder/import, phone mirror, route delivery in both directions, history/preview and conditional Health route recovery. |
| PR 3 — Wear OS live link and activity parity | P6–P7 | Builds unstarted ADR-0015 stage 4, including **strength** live following both ways, standalone activity recording and both activity mirror directions, Health Connect and nearby route transfer, route archive/preview. Depends on PR 2 shared activity/route contracts; standalone work may start in parallel once its shared foundation is stable. |
| PR 4 — Integration and release hardening | P8 | Cross-platform regression, accuracy/battery/storage profiling, privacy/security, re-pair/upgrade recovery, accessibility, store compliance, compatibility and actual release evidence. Depends on PRs 1–3. |

#### Engineering checkpoints (review in execution order)

| Checkpoint | Work and exit criteria |
|---|---|
| P0a — Follower design | Approve follower ADR/spec, verify existing phone tracking and watch strength prerequisites, permissions and privacy text; identify device checks. Do not block follower on route or migration spikes. |
| P2 — Apple follower | Replace strength-only gate with supported activity gate (swim excluded). Correct HKWorkoutConfiguration and location usage string/when-in-use permission with guard test; independent watch HealthKit distance; activity state/commands and cadence. Reuse existing workout_link receipt/exporter deduplication with distance-specific and late receipt tests. |
| P0b — Standalone/route feasibility | Approve new numbered ADR or amendment covering ADR-0018/0012/0014/0015 route/health changes, retention, transport, permission and recovery policy. Spike native route attach/readback, re-pair, nearby behavior, protected staging, background GPS and storage. Update privacy promises in same PR that first moves route. Record evidence and blockers before dependent changes. |
| P1 — Watch-origin data foundation | Extend completed_workout activity schema, Swift/Kotlin/Dart codecs, distance provenance, ObjectBox import/restore/export and current SQL validator in new forward migration. Preserve existing strength/phone/feel/note behavior. Add pgTAP, fixtures and goldens. Internal matched-version rollout only; do not add full negotiation now. |
| P3 — Standalone Apple Watch | Native distance/location, activity state machine, checkpoints and durable route archive, permission fallback, crash recovery, completed_workout delivery and one HealthKit workout after reconciliation. |
| P4 — Phone follows Apple Watch | Extend stage 5a activity screen/banner, authoritative controls, stale-state indication, reconnect, duplicate/out-of-order commands and concurrent starts. No phone GPS recording for watch-owned activity. |
| P5 — Apple routes | Native secured transfer with independent durable ACK; atomic completed-route import, watch history/preview and phone map/splits; new-phone replay and consent-gated HealthKit route integration subject to feasibility. Both directions. |
| P6 — Wear standalone | Kotlin activity machine/journal, Health Services capability checks, foreground service/location, Compose screens, native distance and offline delivery/route retention. Extend existing workout_health/Health Connect path. |
| P7 — Wear live and routes | Build ADR-0015 stage 4 strength live link and extend for both activity directions; nearby route transfer/retention, previews, migration/re-pair and native Health Connect route integration subject to supported permissions and platform feasibility. |
| P8 — Hardening | Physical-device matrix, accuracy/battery/storage, compatibility, privacy/security, accessibility, store and CI checks. Owner review of release evidence. |

### 5. Repository and deployment requirements

- contracts/watch_link/v1/message.schema.json: add activity variant to session_state in PR 1, completed_workout.cloud_workout activity in PR 2; strength-only commands rejected for activity. Strict schemas reject unknown keys: internal paired phone/watch builds must be updated together, including Wear OS; retain undelivered journals/routes and surface update requirement rather than silently discard. Full capability negotiation/backwards compatibility is a public-release backlog item and release gate, not a new prerequisite for internal PRs.
- The current validate_workout_v1 is in supabase/migrations/20261201100000_workout_feel_note.sql (not the original activity migration). In PR 2 create a forward migration from latest main preserving feel/note and all existing rules, widening activity origin and provenance only as needed; test both origins and invalid combinations. **Agents never deploy. Owner runs manual supabase-database job (preview, then apply) before any build uploads watch-origin activities.** Verify restore/export and matched-version rollout.
- Reuse PhoneLiveSessionController, WorkoutRecorder.swift, CompletedWorkoutBuilder.swift, Swift/Kotlin WatchJournal, ObjectBoxWatchWorkoutImporter, WatchWorkoutHealthInbox. Reuse planHealthExport / workout_health_exporter.dart settle delay (10 minutes), pre-write watch lookup, workout_link receipt and SupersedeByWatch. No separate writer arbitration. Test phone distance export followed by delayed watch receipt and eventual removal of phone copy; preserve fallback when watch Health save fails. Verify correct type/identity and do not delete unrelated workouts.
- ObjectBoxActivityRouteStore checkpoint path accepts only in-progress/paused: add atomic completed-route import without reopening session; preserve stable UIDs and tested migration.
- Update AGENTS.md, docs/HEALTH_DATA.md, CLOUD_SYNC.md, SYNC_PROTOCOL.md, WEARABLES.md, ROADMAP.md, RELEASE.md, website privacy and store declarations when the related change lands. Suggested plan path: docs/superpowers/plans/2026-12-02-unified-watch-activities.md. Document route privacy change in PR 2 when first moving routes; PR 1 updates location permission disclosures. Create four linked child issues after approval. No agent merges.

### 6. Release acceptance (initially unverified)

- [ ] Existing phone GPS, native strength recording, pairing and import verified on physical devices.
- [ ] Outdoor track loops, stationary jitter, GPS loss/tunnels, indoor activity and sensor denial tested; no fabricated measurements; quantify accuracy.
- [ ] Apple Watch location grant/deny/revoke and correct HealthKit activity types; phone swim stays off watch link and saves as before.
- [ ] Watch records/finishes without phone or internet; screen lock, recovery, checkpoint and battery tests pass.
- [ ] Both live directions, controls, paused command replies, reconnect and 15-second cadence; delayed/equal-revision snapshots cannot regress metrics or reopen ended activity.
- [ ] Wear strength live link works in both directions without regression.
- [ ] Duplicate completion, lost ACK, delayed Health receipt (including beyond 10-minute settle) and native-save crash: one app workout, eventual one correct Health workout when authorized; failure/reconciliation behavior documented.
- [ ] Routes visible on both devices, retained after ACK; interrupted/corrupt/oversized/duplicate/reordered transfer safe and recoverable.
- [ ] Same-account phone upgrade/re-pair with surviving watch restores route; platform recovery tested separately; loss of all copies reports unavailable.
- [ ] Account switch, deletion, late delivery, cross-account attempts and unexpected transport paths do not leak or resurrect data.
- [ ] No raw routes/vitals in Supabase, JSON export, telemetry, logs or unintended backup; privacy/store declarations accurate.
- [ ] History, energy, muscle load and training load count activity once; mixed internal versions preserve unsent data; public compatibility gate tracked.
- [ ] Flutter, Swift, Kotlin, contract, pgTAP, migration, security and accessibility checks pass; record actual device/OS evidence in RELEASE.md.

### 7. Non-goals

Swimming (including phone-started follower), standalone sports, live/interactive watch map, ownership handoff, GPX export, cross-platform route migration guarantee, cardio PRs, HR zones, km haptics, advanced goals and hybrid programs. Full version negotiation deferred to public-release gate. No new paid backend/route service required; existing usage applies.

### 8. Review disposition and justification

All 13 points reviewed. Accept the seven must-change items with the safeguards below; incorporate suggestions without increasing PR count.

| Review point | Disposition / justification |
|---|---|
| 1–2: follower first, migration/owner deploy | Accepted. Phone origin is unchanged in Part 1; new validator belongs to Part 2. Latest validator confirmed in 20261201100000_workout_feel_note.sql. Preserve feel/note. Only owner deploys. |
| 3: drop custom crypto | Accepted with native transport/privacy gate. An extra secret sent through the same trusted channel adds lifecycle complexity without a named threat. Nearby checks, account binding, private storage, integrity and replay/deletion validation still required. Google Data Layer may use cloud paths; verify nearby ChannelClient behavior rather than making unconditional no-cloud claims. |
| 4: reuse Health dedup | Accepted with explicit delayed-receipt test. Source confirms 10-minute settle, lookup and SupersedeByWatch. A watch offline longer may temporarily produce two records before reconciliation; require eventual single record and preserve existing fallback, not a new arbitration system. |
| 5: watch GPS | Accepted. Phone summary/route remains authoritative; independent watch measurements only for HealthKit. Add permission/guard and disclosure. |
| 6: update rate | Accepted with refinement. Source already has 30-second phone heartbeat; extend it to 15 seconds for active activities (owner chose 15 s over the suggested 5 s for battery; distance and pace on the follower may lag up to 15 s). Immediate join/command responses even while paused and monotonic snapshot ordering are necessary because last_sequence is a workout revision, not a GPS-update counter. Measure battery before treating cadence as final. |
| 7: swimming | Accepted. Explicitly gate swims off the watch link and retain phone export. |
| 8–9: checkpoint reviews and Wear live link | Accepted. Four PRs with logical commit series; PR 3 explicitly implements unstarted strength live link before activity parity. |
| 10: version negotiation | Accepted for internal builds only. Existing watch-link README permits strict decoder rejection in matched TestFlight builds. Retain pending data and track public compatibility as a release gate. |
| 11: activity state | Accepted. Empty required exercises, explicit activity metrics, only four lifecycle commands and golden cases. |
| 12: watch route history | Partially accepted. Owner explicitly wants both-device route visibility and upgrade recovery, so archive plus minimal historical route access are not optional. Richer browsing depends on storage/UX. Existing 16-byte point format gives about 56.25 KiB per hour at 1 point/sec (~20 MiB for 365 one-hour activities before overhead); measure actual storage, report blockers rather than silently cut the requirement. |
| 13: platform routes | Accepted. Native HealthKit route builder/query and Health Connect ExerciseRoute APIs and additional permissions exist; plugin alone cannot write routes. Actual attachment, consent, readback, deletion and upgrade restoration remain P0b physical-device feasibility gates. |

**Review requested:** confirm these refinements, particularly native transport gate, temporary Health duplicate reconciliation, live ordering, minimum historical route access, internal-only version policy and conditional platform recovery. Four PRs remain; no extra architecture or deployment work is authorized by this comment alone.

Once approved, create four linked child issues and version-controlled plan/spec/ADR checkpoints. Keep #127 as parent until mandatory stages and release gates are complete. Source inspection is not physical-device evidence; no builds, tests or deployments were performed in this review.

References: [ADR-0012](https://github.com/mishraaditya595/BeyondRep-Health/blob/main/docs/adr/0012-apple-watch-companion.md), [ADR-0015](https://github.com/mishraaditya595/BeyondRep-Health/blob/main/docs/adr/0015-wear-os-companion.md), [ADR-0018](https://github.com/mishraaditya595/BeyondRep-Health/blob/main/docs/adr/0018-phone-activities.md), [ADR-0021](https://github.com/mishraaditya595/BeyondRep-Health/blob/main/docs/adr/0021-vector-route-map-openfreemap.md), [Apple workout routes](https://developer.apple.com/documentation/healthkit/creating-a-workout-route), [Apple Watch pairing with new iPhone](https://support.apple.com/en-in/104956), [Wear Data Layer clients](https://developer.android.com/training/wearables/data/client-types), [Health Connect exercise routes](https://developer.android.com/health-and-fitness/health-connect/features/exercise-routes).


---
_Generated by [Claude Code](https://claude.ai/code)_

## Owner sequencing update (2026-12-02)

Physical testing deferred to PR 4 per [owner update](https://github.com/mishraaditya595/BeyondRep-Health/issues/127#issuecomment-7342718662). P0b source/API/CI review precedes P1/P3–P5; no claim of hardware feasibility until actual tests. Remove temporary probe and continue on PR #157; no extra PR or deployment. All hardware gates remain release blockers.
