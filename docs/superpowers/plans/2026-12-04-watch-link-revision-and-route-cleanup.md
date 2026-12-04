# Watch link revision gate and route cleanup (#155)

Owner request (2026-12-04): one PR with the version compatibility gate and three review follow-ups.

## Decisions (Claude, stated in the PR)

- **Link revision.** Every `watch_link/v1` message gains an optional envelope field `link_revision` (integer 1..1000). Absent means 1 (builds before this change). This change is revision 2. `schema_version` stays 1.
- **Detection only, never silent loss.** Each receiver peeks the peer's revision from the raw JSON before strict decoding. A message that still decodes is handled as today; one that does not stays unacked, so the sender keeps it. The receiver shows:
  - peer revision lower: "Update BeyondRep on your watch" (phone) or "Update BeyondRep on your phone" (watch);
  - peer revision higher: "Update BeyondRep on this phone/watch".
- **Bump rule.** Raise the revision whenever a message gains a field, type or value an older build would reject. `contracts/watch_link/v1/link_revision.json` holds the number; a tool test pins the Dart, Swift and Kotlin constants to it.
- **`deleted_workouts` (phone to watch, context, latest wins).** Body: `generated_at_utc`, `workout_ids` (unique UUIDs, at most 100). The phone lists watch-origin activities deleted in the last 30 days. Wear OS deletes the local route and the delivered activity row; Apple Watch decodes it and ignores it (its routes already get RouteWire deletes).
- **Hidden Wear routes.** When an account binds the Wear watch, route points and route-only activity rows of every other account are erased. Same-account re-sign-in keeps them, as before.
- **Wear route capacity.** The 1,000,000-point total is counted once per journal and then tracked in memory; any delete resets the cached count.
- **iPhone background inbox expiry.** Dart drains a staged route whose workout summary is still unknown 7 days after the workout's end time: it is consumed without import (the watch keeps its own copy).

## Tasks (test first)

1. Contract: schema, fixtures (valid with revision, `deleted_workouts`; invalid revision 0, string, too many ids, duplicate ids), README, `link_revision.json`, tool test pinning constants. Check: `python3 -m unittest tool.test_watch_link_contract`.
2. Dart envelope: `watchLinkRevision`, optional decode, encode on new messages, `watchLinkRevisionOf(json)`, `DeletedWorkouts`. Check: `flutter test test/watch/contract_fixtures_test.dart`.
3. Dart status: `WatchUpdateRequired` / `PhoneUpdateRequired` in `watchStatusOf`, Today banner and Account section. Check: watch status/banner/section tests.
4. Dart context: `buildDeletedWorkouts` from ObjectBox tombstones, sent with the context. Check: watch_sync_controller tests.
5. Dart background inbox expiry. Check: watch_sync_controller_test route test.
6. Kotlin core: envelope, `DeletedWorkouts`, PhoneInbox revision capture, delete apply, other-account purge, capacity counter. Check: `./gradlew :core:test -Pbeyondrep.coreOnly=true`.
7. Wear app: show update message on Root. Check: CI `:app` build and tests.
8. Swift core and Apple Watch app: envelope, `deletedWorkouts`, revision capture and message. Check: CI watch builds and `swift test`.
9. Docs: WEARABLES.md, RELEASE.md rows, privacy page, ADR-0023 note, ROADMAP.
