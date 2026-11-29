# Programs replace plans, stage 2: back up and restore programs — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every non-archived program a user has (custom or added from the catalogue, with its workouts) is backed up to Supabase and restored on another phone, with the same safety rules as completed workouts.

**Architecture:** One versioned JSON aggregate per program, sent through a new `sync_program` RPC that copies the `sync_workout` pattern (operation UUID replay with hash-only receipts, server expected-revision compare-and-set, sticky tombstones) and read back through a `get_program_changes` owner feed with its own counter and epoch. On the phone, a separate program outbox, remote-state and restore-cursor set of ObjectBox entities, written in the same transaction as each program content change, and a program lane in the existing foreground `WorkoutUploadCoordinator` after the workout lane.

**Tech Stack:** Postgres/Supabase migrations and pgTAP, Flutter 3.47.7, Riverpod, ObjectBox (new entities, committed generated code and model JSON), supabase_flutter.

**Spec:** `docs/superpowers/specs/2026-11-28-programs-replace-plans-design.md`, "Stage 2: program backup and restore", plus the stage 1 results recorded in `CLAUDE.md` (unused program workouts are archived automatically, so a payload holds only workouts a day uses).

## Global Constraints

- Read `AGENTS.md`, `apps/mobile/AGENTS.md`, `docs/CLOUD_SYNC.md`, `docs/SYNC_PROTOCOL.md`, `docs/OBJECTBOX.md` first. Copy existing patterns; do not change workout sync behaviour, its outbox, cursor or RPCs.
- Program content write and its outbox entry commit in **one** ObjectBox transaction. A response is never treated as dequeued until the receipt is persisted.
- Payload `schema_version: 1`, strict, additional fields rejected at every level, **512 KiB** cap (`octet_length(payload::text) <= 524288` on the server; the phone checks the UTF-8 length of its JSON). Limits: name 1-100, description up to 1000, `source_id` 1-100, `source_release` 0-100000, `first_day_weekday` 1-7, exactly 7 days with `day_index` 0-6 unique, `workout_id` nullable UUID present in `workouts`, 0-30 workouts (0 for an all-rest week) each with name 1-100, description up to 1000, 1-100 exercises; row bounds from `PlanExerciseRecord.validate()` (sets 1-30, reps 1-1000 with max >= min, duration 1-3600 never with reps, rest 0-3600, notes up to 1000). Every exercise row carries a full exercise snapshot: `exercise_id` (UUID string or a `builtin.v1.*`/catalogue id string, 1-128 chars), `name` 1-100, `muscle_group`, `equipment`, `movement_category` (each up to 64), `input_mode` in `reps_load|duration`, `primary_muscles` and `secondary_muscles` (arrays of up to 12 strings of up to 64), `is_built_in` boolean.
- Not in the payload: active flag, `activatedLocalDate`, sessions, done/missed marks, health data, `createdAtMs` of local rows.
- Activation writes nothing to the outbox. Archive sends `action: 'delete'` (tombstone).
- Retention: records until delete or account deletion; tombstones for the account lifetime; receipts expire after 90 days and are pruned by a new pg_cron job beside the workout one. `auth.users` delete cascades.
- No hosted identifiers, keys or real data in Git. Migrations deploy only through the manual Codemagic `supabase-database` job (owner runs it).
- Exact user-visible copy is fixed below. The stage 1 wording guard (`test/plan_wording_guard_test.dart`) must keep passing.
- Gate at the end, from `apps/mobile/`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`; from the repo root `python3 -m unittest discover -s tool -p 'test_*.py'`. pgTAP needs the Supabase CLI and Docker; if unavailable here, say "not run" and rely on CI (`.github/workflows/` database job).

## Review Focus

1. A program edited offline several times then brought online sends one upload of the latest snapshot, not a stale one after a newer one (Task 4 test `newer snapshot supersedes a never-sent pending entry`; `attempted entry is resent with its own operation UUID before the newer one`).
2. A restore on a second phone that already has a program with the same UUID but a pending local edit never overwrites that edit silently (Task 6 test `incoming change for a program with a pending upload is skipped and retried after upload`).
3. A tombstone for a program this phone still has open on Your program archives it and the page shows "This program was deleted on another device." instead of crashing (Task 6 widget test).
4. Signing out mid-upload, or switching accounts, never writes another account's receipt or imports into the wrong partition (Task 5 test reusing the coordinator's identity checks).
5. A program whose snapshot would exceed 512 KiB is refused at save with "This program is too big to back up. Remove some notes or exercises." and nothing is written (Task 3 test).

---

### Task 1: ADR-0017 and the backup-scope docs

**Files:**
- Create: `docs/adr/0017-back-up-training-programs.md`
- Modify: `AGENTS.md` (Data ownership: Supabase now also backs up the user's programs with their workouts and exercise snapshots; "custom plans" leaves the never-backed-up list), `docs/CLOUD_SYNC.md` (new "Program backup" section, "Never upload" list), `docs/SYNC_PROTOCOL.md` (program payload v1 field table), `docs/ARCHITECTURE.md` (one line), `apps/website/src/pages/privacy.astro` and `delete-account.astro` (programs are backed up and included in the export; plans wording gone)

- [ ] **Step 1:** Write the ADR (Status: Accepted by the owner 2026-11-28; Context; Decision as in the spec's stage 2 section and this plan's Global Constraints; Consequences: two-device behaviour, deletion wins, active flag per phone, duplicates of the same catalogue program kept).
- [ ] **Step 2:** Update the docs listed. Run `python3 -m unittest discover -s tool -p 'test_*.py'` and `cd apps/website && npm ci && npm test && npm run build && npm run check-links`. Expected: pass.
- [ ] **Step 3: Commit** `docs(adr): ADR-0017 back up training programs`.

### Task 2: Server schema, RPCs and pgTAP

**Files:**
- Create: `supabase/migrations/20261129090000_program_backup.sql`
- Create: `supabase/tests/program_sync.test.sql`

**Interfaces (produced):**
- `public.program_records(user_id uuid references auth.users on delete cascade, program_id uuid, payload jsonb null, server_revision bigint, server_change_seq bigint, deleted_at timestamptz null, updated_at timestamptz, primary key(user_id, program_id))`, RLS on, owner-only SELECT policy, no client INSERT/UPDATE/DELETE.
- `public.program_sync_operations(user_id, operation_id, request_sha256, program_id, server_revision, server_change_seq, committed_at, expires_at)` keyed `(user_id, operation_id)`, deny-all RLS.
- `northstar_private.program_owner_cursors(user_id primary key, last_seq bigint)` and `northstar_private.program_restore_epoch` (one row, uuid), mirroring the workout ones.
- `northstar_private.validate_program_v1(jsonb) returns void` raising `22023` with a stable message on any violation of the Global Constraints shape.
- `public.sync_program(p_operation_id uuid, p_program_id uuid, p_expected_revision bigint, p_action text, p_payload jsonb) returns jsonb`: SECURITY INVOKER wrapper over a private SECURITY DEFINER implementation with the same lock order, receipt hashing, replay and response keys as `sync_workout` (`result applied|conflict`, `revision`, `change_seq`, `replay`, `processing`, plus `reason: 'deleted'` on a write to a tombstone). `action` is `upsert` or `delete`; `delete` with a matching revision writes a tombstone; a repeated `delete` on a tombstone is applied idempotently.
- `public.get_program_changes(p_after_seq bigint default 0, p_limit int default 100, p_cursor_epoch uuid default null) returns jsonb`, same response shape and reset rules as `get_workout_changes`, max 200.
- `public.get_program_for_resolution(p_program_id uuid) returns jsonb` (owner point lookup, like the workout one) for conflict handling.
- pg_cron job `northstar-prune-expired-program-receipts` daily at 03:27 UTC calling `northstar_private.prune_expired_program_receipts()`.
- Anonymous role: no EXECUTE on any of these.

- [ ] **Step 1: Write the pgTAP file** first, modelled on `supabase/tests/workout_sync.test.sql`, `workout_restore_feed.test.sql`, `workout_conflict_lookup.test.sql` and `receipt_prune_schedule.test.sql`. Cover: valid upsert applied at revision 1; replay returns the original ack with `replay: true`; reused operation id with different content is a validation error; wrong expected revision gives `conflict`; delete writes a tombstone and nulls payload; upsert after delete gives `conflict` with `reason: 'deleted'`; repeated delete is idempotent; each Global Constraints limit rejected (8 days, duplicate day_index, unknown workout_id, 31 workouts, 101 exercises, reps with duration, extra key at program/day/workout/row/exercise level, 512 KiB + 1); owner separation (user B cannot read or write user A's program); anon has no execute; feed paging, epoch reset and tombstones; cascade on auth user delete; cron job scheduled.
- [ ] **Step 2:** Run `supabase test db` if the CLI and Docker exist here. Expected: FAIL (functions missing). Otherwise note "not run locally".
- [ ] **Step 3:** Write the migration.
- [ ] **Step 4:** Run `supabase db reset && supabase test db` (or note CI). Expected: PASS. Run `python3 -m unittest discover -s tool -p 'test_*.py'` (migration naming and layout guards).
- [ ] **Step 5: Commit** `feat(supabase): program backup records, sync_program and the program change feed`.

### Task 3: Program payload codec and size check

**Files:**
- Create: `apps/mobile/lib/features/programs/domain/program_payload.dart`
- Create: `apps/mobile/test/programs/program_payload_test.dart`
- Create: `contracts/program_backup/v1/fixtures/valid/*.json`, `contracts/program_backup/v1/fixtures/invalid/*.json` (synthetic only), and a Python check in `tool/test_program_backup_contract.py` that the Dart codec's output for the valid fixtures round-trips and the invalid ones are rejected by a Python mirror of the shape rules (keep it small; the server is the authority).

**Interfaces (produced):**

```dart
const programPayloadSchemaVersion = 1;
const programPayloadMaxBytes = 524288;

class ProgramTooLargeToBackUp implements Exception { const ProgramTooLargeToBackUp(); }

/// Builds the v1 payload for a live program from the current store contents.
/// Only workouts a day uses are included (stage 1 archives the rest).
Map<String, Object?> encodeProgramPayload(ProgramSnapshot snapshot);

/// Strict decode; throws FormatException on any shape violation.
ProgramSnapshot decodeProgramPayload(Map<String, Object?> json);

/// UTF-8 length of jsonEncode(payload).
int programPayloadBytes(Map<String, Object?> payload);

class ProgramSnapshot {
  final String programId, name, description, sourceId;
  final int sourceRelease, firstDayWeekday;
  final List<String?> week; // 7 workout ids or null
  final List<ProgramWorkoutSnapshot> workouts;
}
class ProgramWorkoutSnapshot { final String workoutId, name, description; final List<ProgramRowSnapshot> rows; }
class ProgramRowSnapshot { final String rowId; final int position, targetSets; final int? repsMin, repsMax, durationSeconds, restSeconds; final String notes; final ExerciseSnapshot exercise; }
class ExerciseSnapshot { final String exerciseId, name, muscleGroup, equipment, movementCategory, inputMode; final List<String> primaryMuscles, secondaryMuscles; final bool isBuiltIn; }
```

JSON keys are snake_case as listed in Global Constraints (`program_id`, `name`, `description`, `source_id`, `source_release`, `first_day_weekday`, `days: [{day_index, workout_id}]`, `workouts: [{workout_id, name, description, exercises: [{row_id, position, target_sets, target_reps_min, target_reps_max, target_duration_seconds, rest_seconds, notes, exercise: {...}}]}]`, `schema_version`). Nullable numeric fields are present as `null`.

- [ ] **Step 1: Write failing tests**: encode/decode round trip; decode rejects each Global Constraints violation with `FormatException`; `programPayloadBytes` matches `utf8.encode(jsonEncode(p)).length`; a program with long notes over 512 KiB is detected.
- [ ] **Step 2: Run** `flutter test test/programs/program_payload_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** it and `python3 -m unittest tool.test_program_backup_contract`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(programs): v1 program backup payload`.

### Task 4: Program outbox entities and transactional enqueue

**Files:**
- Create: `apps/mobile/lib/features/programs/data/program_sync_entities.dart` (`ProgramSyncOutboxEntity`, `ProgramRemoteStateEntity`, `ProgramRestoreCursorEntity`, `ProgramRestoreSkipEntity`, `ProgramSyncNoticeEntity`)
- Create: `apps/mobile/lib/features/programs/data/objectbox_program_outbox.dart`
- Modify: `apps/mobile/lib/features/programs/data/objectbox_program_repository.dart`, plan editor save path for program-owned workouts (`objectbox_workout_library_repository.dart` `savePlan` when `programUuid != null`)
- Regenerate: `apps/mobile/lib/objectbox.g.dart`, `apps/mobile/lib/objectbox-model.json` (`dart run build_runner build --delete-conflicting-outputs`; new entities only, existing UIDs untouched)
- Test: `apps/mobile/test/programs/objectbox_program_outbox_test.dart`, a migration test opening a stage-1 database (copy the pattern of `test/watch/objectbox_watch_receipt_migration_test.dart`)

**Interfaces (produced):**
- `ProgramSyncOutboxEntity { operationUuid (unique), programUuid (index), action ('upsert'|'delete'), payloadJson, state ('pending'|'attempted'|'acked'|'conflict'|'rejected'), createdAtMs, attemptedAtMs?, attempts, serverRevision?, serverChangeSeq?, errorCode? }`
- `ProgramRemoteStateEntity { programUuid (unique), ownerAccountId, serverRevision, serverChangeSeq, cursorEpoch, deleted }`
- `ProgramRestoreCursorEntity { ownerAccountId (unique), cursorEpoch?, nextCursor, blockedCode?, blockedAtMs? }`
- `ProgramRestoreSkipEntity { programUuid (unique), ownerAccountId, serverChangeSeq }`
- `ProgramSyncNoticeEntity { programUuid (unique), kind ('deleted_elsewhere'|'kept_both'), programName, createdAtMs }`
- `class ObjectBoxProgramOutbox { void enqueueInTransaction(String programUuid); List<ProgramSyncOperation> nextBatch(int limit); void markAttempted(String op, int nowMs); void ack(String op, int revision, int changeSeq); void markConflict(String op); void markRejected(String op, String code); int pendingCount(); int backfillPrograms(); }` where `enqueueInTransaction` must be called inside the caller's write transaction and builds the payload with Task 3 (or a delete when the program is archived).
- Coalescing: a newer enqueue replaces a `pending` entry for the same program that was never attempted; an `attempted` entry stays and is sent first with its own UUID; at most one `pending` plus one `attempted` per program.
- `backfillPrograms()` enqueues every live program with no remote state and no outbox entry (runs once per app session, like the workout backfill).
- Size check: `enqueueInTransaction` throws `ProgramTooLargeToBackUp` when the payload is over 512 KiB, which rolls back the caller's whole write.

- [ ] **Step 1: Write failing tests**: every content write (`importProgram`, `createProgram`, `setDayPlan`, `addWorkout`, `updateDetails`, `setFirstWeekday`, program-owned `savePlan`, `archiveProgram`) leaves exactly one pending entry with the new snapshot; `setActive` leaves none; a throw after the write (debug hook) leaves neither the change nor an entry; `newer snapshot supersedes a never-sent pending entry`; `attempted entry is resent with its own operation UUID before the newer one`; archive enqueues `delete`; oversize save throws `ProgramTooLargeToBackUp` and changes nothing; backfill enqueues existing programs once; a stage-1 database opens and its programs backfill.
- [ ] **Step 2: Run** the new test files. Expected: FAIL.
- [ ] **Step 3: Implement**; UI save paths (Create program, Your program, editor) map `ProgramTooLargeToBackUp` to "This program is too big to back up. Remove some notes or exercises.".
- [ ] **Step 4: Run** the new files plus `test/programs/` and `test/train/`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(programs): program outbox written with every program change`.

### Task 5: Upload lane

**Files:**
- Create: `apps/mobile/lib/features/programs/data/program_upload_transport.dart` (`ProgramUploadTransport`, `SupabaseProgramUploadTransport` calling `sync_program` with the same session check as `SupabaseWorkoutUploadTransport`)
- Modify: `apps/mobile/lib/features/sync/workout_upload_coordinator.dart` (optional `programOutbox` + `programTransport`, drained after the workout batch and before pulls, same identity/disposal checks before every write)
- Test: `apps/mobile/test/sync/program_upload_test.dart`

- [ ] **Step 1: Write failing tests** with a fake transport: applied ack persists revision and change seq then dequeues; network error keeps the entry `attempted` and retries with the same operation UUID; replay ack is treated as applied; `conflict` marks the entry `conflict` and hands it to Task 6's resolver; `conflict` with `reason: 'deleted'` on an upsert drops the entry and archives locally with a `deleted_elsewhere` notice; a delete that conflicts is retried against the server revision from `get_program_for_resolution`; validation error marks `rejected` with a stable code and never blocks other programs; account switch or dispose mid-RPC writes nothing.
- [ ] **Step 2: Run**. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the new file and `test/sync/`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(sync): upload programs after workouts`.

### Task 6: Restore, tombstones and edit conflicts

**Files:**
- Create: `apps/mobile/lib/features/programs/data/program_restore_transport.dart`, `.../data/objectbox_program_restore_importer.dart`
- Modify: `apps/mobile/lib/features/sync/workout_upload_coordinator.dart` (program pull after the workout pull)
- Modify: `apps/mobile/lib/features/train/my_program_page.dart`, `programs_page.dart` (notices)
- Test: `apps/mobile/test/programs/program_restore_test.dart`, widget tests in `test/train/programs_pages_test.dart`

Rules (from the spec):
- Import in one transaction per page of changes, with the cursor. A new program arrives **inactive**, its workouts are program-owned, and each exercise snapshot reuses the local exercise with that id or creates one from the snapshot (built-in and catalogue ids keep their ids; custom exercises are created as custom).
- An update for a program with a `pending`/`attempted` local entry is skipped (`ProgramRestoreSkipEntity`) and re-fetched with `get_program_for_resolution` after the local upload resolves.
- A tombstone archives the local program (and its workouts), drops any pending entry for it, records remote state `deleted`, and writes a `deleted_elsewhere` notice. If it was active, no program is active afterwards.
- Edit conflict (Task 5 hands over): fetch the cloud version; in one transaction create a copy of the local version as a new program named "<name> (this phone)" (unique-name rule; the copy arrives inactive and the original keeps its active flag), enqueue the copy, replace the original with the cloud version under its UUID, record remote state, write a `kept_both` notice.
- Cursor reset follows `get_workout_changes` rules: reconcile pending entries before replaying from zero, never delete them.

Copy:
- Programs page, once per notice, then cleared on tap of "OK": "<name> was deleted on another device." and "<name> changed on another device. We kept both versions."
- Your program for an archived-by-tombstone program: "This program was deleted on another device." with a "Back to programs" button.

- [ ] **Step 1: Write failing tests** for each rule above, plus `incoming change for a program with a pending upload is skipped and retried after upload`, idempotent re-import of the same change, a restored program never becomes active, and the two notices and the Your program message.
- [ ] **Step 2: Run**. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the new files, `test/sync/`, `test/programs/`, `test/train/`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(sync): restore programs, tombstones and kept-both conflicts`.

### Task 7: Export and Account & sync

**Files:**
- Modify: `apps/mobile/lib/features/account/workout_history_export.dart` (reader also selects `program_records` for the owner, non-deleted, and the file gets a top-level `programs` array of payloads)
- Modify: `apps/mobile/lib/features/account/account_sync_page.dart` (a "Programs" row: "All programs backed up" or "<n> program changes waiting to back up"; deletion copy mentions programs are in the cloud export)
- Test: `apps/mobile/test/account/` export and sync page tests

- [ ] **Step 1: Write failing tests**: export contains `programs` with each backed-up payload and no tombstones; sync page shows both program copies; the export size ceiling still applies to the whole file.
- [ ] **Step 2: Run**. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `test/account/`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(account): programs in the export and the sync page`.

### Task 8: Docs and full gate

**Files:**
- Modify: `docs/ROADMAP.md`, `docs/RELEASE.md` (device checks: create on phone A, appears inactive on phone B; edit on both offline gives kept-both; delete on A archives on B; export contains programs; DB job must deploy the migration before the TestFlight build), `CLAUDE.md` (one bullet: implemented in source, not deployed, not device-verified), `docs/CODEMAGIC.md` or the Supabase job doc if it lists migrations.

- [ ] **Step 1:** Update the docs.
- [ ] **Step 2:** Run the full gate (Global Constraints). Expected: all pass; pgTAP "not run" if no CLI here.
- [ ] **Step 3: Commit** `docs: programs stage 2 backup status and device checks`.
