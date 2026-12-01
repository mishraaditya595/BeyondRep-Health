# Workout rating and note Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a finished workout carry an optional 1-10 "How did it feel?" (strength) and an optional note (all), set at Finish, editable in history, backed up, restored and exported (#126).

**Architecture:** Two local fields on `WorkoutSessionEntity` flow into the v1 `sync_workout` payload as optional `feel` and `note`, validated by a new Supabase migration. Finish writes them in the existing finish transaction; a new repository operation edits them as a new revision with its outbox entry. Activities keep their `effort` (editable the same way) and gain only the note.

**Tech Stack:** Flutter 3.47.7, Riverpod, ObjectBox, Supabase Postgres (plpgsql, pgTAP).

**Spec:** `docs/superpowers/specs/2026-12-01-workout-rating-design.md`

## Global Constraints

- Commands from `apps/mobile/` unless stated. Before each commit: `dart format --output=none --set-exit-if-changed lib test` and `flutter analyze` clean.
- `feel`: integer 1..10, local 0 = none; never set on an activity (activities use `activity.effort`, 1..10). `note`: trimmed, 1..500 characters, local `''` = none. Payload keys appear only when set.
- `schema_version` stays 1; `origin` unchanged. Server rejects bad values with SQLSTATE 22023.
- Not in energy, training load, scores, Apple Health / Health Connect, watches, `contracts/`, telemetry or logs.
- Kit only (`lib/core/design/`); calm rules; no all-caps words of 4+ letters. Copy: "How did it feel?", "Note", "Felt 7/10", "Add how it felt", "This workout changed. Check and save again.", "Resolve the backup conflict first".
- ObjectBox: new properties with fresh UIDs via `dart run build_runner build --delete-conflicting-outputs`; commit `lib/objectbox.g.dart` and `lib/objectbox-model.json`; old-database test with a frozen fixture (pattern: `test/workouts/fixtures/objectbox_pre_favourites.g.dart` + `objectbox_favourites_migration_test.dart`).
- Durable write contract: local change and outbox entry in one ObjectBox transaction; "saved" only after commit; expected-revision compare-and-set.
- Deploy order: the migration ships before any build that uploads `feel` or `note`.
- Synthetic test data only.

## Review Focus

1. Editing a workout that already uploaded produces an upload at the next revision that the server applies, and its replay is idempotent (Task 3 test `edit uploads as revision 2`).
2. Restoring an edited workout onto a phone that already has the older revision updates `feel` and `note` (Task 3 test `restore applies an edit to an existing workout`).
3. Deleting a workout clears `feel` and `note` locally, in acknowledged outbox payloads and on a restored tombstone (Task 3 test `delete clears feel and note`).
4. Skipping both at Finish writes exactly what Finish writes today (Task 4 test `finish without rating is unchanged`).
5. A note-only conflict between two phones is visible in conflict review (Task 6 test `review shows a note difference`).

---

### Task 1: Local fields and records

**Files:**
- Modify: `lib/features/workouts/data/workout_entities.dart` (`WorkoutSessionEntity`), `lib/features/workouts/domain/workout_models.dart` (`WorkoutSessionRecord`), the entity↔record mapper, generated ObjectBox files
- Create: `test/workouts/fixtures/objectbox_pre_rating.g.dart`, `test/workouts/objectbox_rating_migration_test.dart`
- Test: existing repository tests for record round-trip

**Interfaces:**
- Produces: `WorkoutSessionEntity.feel: int` (default 0), `.note: String` (default `''`); `WorkoutSessionRecord.feel: int?` (null when 0), `.note: String?` (null when empty); `String? normalizeWorkoutNote(String? raw)` → trimmed, null when empty, throws `ArgumentError` over 500 characters; `int? checkFeel(int? v)` → null or 1..10 else `ArgumentError`. Both in `lib/features/workouts/domain/workout_reflection.dart`.

- [ ] **Step 1: Failing tests:** `feel and note round-trip through the record`, `old database opens with no feel or note`, `normalizeWorkoutNote trims, empties to null, accepts 500, rejects 501`, `checkFeel accepts null/1/10, rejects 0/11`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** (fixture captured from the current `objectbox.g.dart` before codegen).
- [ ] **Step 4: Run** focused tests and `flutter test test/workouts/` → PASS.
- [ ] **Step 5: Commit** `Workout rating: local fields`.

### Task 2: Server validation

**Files:**
- Create: `supabase/migrations/20261201100000_workout_feel_note.sql`, `supabase/tests/workout_feel_note.test.sql`
- Reference: `supabase/migrations/20261129120000_workout_activity.sql` and its test

**Interfaces:**
- Produces: `northstar_private.validate_workout_v1` accepts optional top-level `feel` (JSON number, integer 1..10, or null) and `note` (JSON string, 1..500 characters after trim, or null); rejects `feel` when `activity` is present; everything else unchanged.

- [ ] **Step 1: Write the pgTAP test:** accept absent, null, `feel` 1 and 10, a 500-character note; reject 0, 11, 7.5, `"7"`, an empty/whitespace note, a 501-character note, a numeric note, `feel` with `activity` (each `throws_ok` 22023); an upsert at revision 2 that only changes `note` applies; the progress RPC result is unchanged.
- [ ] **Step 2: Run** against local PostgreSQL 16 (as done for ADR-0017/0018: replay all migrations into a scratch database, then `pg_prove` or `psql -f` the test) → new cases FAIL.
- [ ] **Step 3: Write the migration** (`create or replace` of the validator, same style as the activity migration; never edit an existing migration).
- [ ] **Step 4: Run** the new test and `workout_activity.test.sql` → PASS. Run `python3 -m unittest discover -s tool -p 'test_*.py'` from the repository root → PASS.
- [ ] **Step 5: Commit** `Workout rating: server validation`.

### Task 3: Payload, restore, delete and edit uploads

**Files:**
- Modify: `lib/features/workouts/data/objectbox_workout_outbox.dart` (payload; delete clearing next to `clearActivityValues`), `lib/features/sync/workout_restore_feed.dart` (allowed keys, parsing), `lib/features/sync/objectbox_workout_restore_importer.dart` (store; tombstone clears), `lib/features/workouts/data/activity_entity_mapper.dart` or a new `clearReflectionValues(WorkoutSessionEntity)` beside it
- Test: `test/workouts/objectbox_workout_outbox_test.dart`, `test/sync/` restore tests, upload coordinator tests

**Interfaces:**
- Consumes: Task 1 fields.
- Produces: payload keys `feel`/`note` only when set (never `feel` on an activity); restore accepts them, rejects wrong types/ranges as it does other bad keys; `void clearReflectionValues(WorkoutSessionEntity e)`.

- [ ] **Step 1: Failing tests:** `payload has no feel or note when unset` (byte-identical to today); `payload carries feel and note`; `activity payload never carries feel`; `restore stores feel and note`; `restore rejects feel 11`; `restore applies an edit to an existing workout` (local rev 1, remote rev 2 with a note → local note updated); `edit uploads as revision 2` (fake server: acknowledged rev 1, then an enqueued rev 2 upsert is sent with expected revision 1 and applied; replay of the same operation id is a no-op); `delete clears feel and note` (local entity, acknowledged outbox payload, restored tombstone).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test test/workouts/ test/sync/` → PASS.
- [ ] **Step 5: Commit** `Workout rating: backup, restore and delete`.

### Task 4: Finish

**Files:**
- Modify: `lib/features/workouts/domain/live_workout_engine.dart` and `lib/features/workouts/data/objectbox_live_workout_engine.dart` (`finishWorkout` gains `int? feel, String? note`; `finishActivity` gains `String? note`), `lib/features/train/active_workout_state.dart`, `lib/features/train/active_workout_page.dart` (`_confirmEnd`), `lib/features/train/finish_swaps_sheet.dart` if the swap prompt shares the sheet, `lib/features/train/activity_session_body.dart` (`ActivityFinish` gains `String? note`)
- Create: `lib/features/train/finish_reflection_fields.dart` — a widget with the 1-10 control (same control style as the activity effort picker) and the note input (kit multiline, 500 max, counter), reused by Task 5
- Test: engine tests, `test/train/` finish widget tests

**Interfaces:**
- Produces: `finishWorkout(uuid, {required expectedRevision, required finishedAtUtc, int? feel, String? note})`; `finishActivity(..., int? effort, String? note)`; `FinishReflectionFields({int? feel, String note, bool showFeel, ValueChanged<int?> onFeel, ValueChanged<String> onNote})`.

- [ ] **Step 1: Failing tests:** `finish without rating is unchanged` (entity and outbox payload equal to today); `finish stores feel and note in the same transaction as the outbox entry`; `finishWorkout rejects feel 11 and a 501-character note`; `finishActivity stores the note and never feel`; widget: strength Finish shows "How did it feel?" and "Note", skipping both finishes, a choice is saved; with swaps the "Just today / Update" choice still shows and both work; activity finish sheet shows Note; light/dark and 200% text without overflow.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test test/workouts/ test/train/` and the guards → PASS.
- [ ] **Step 5: Commit** `Workout rating: ask at Finish`.

### Task 5: Show and edit in history

**Files:**
- Modify: `lib/features/workouts/domain/workout_repository.dart`, `lib/features/workouts/data/objectbox_workout_repository.dart`, `lib/features/progress/workout_history_detail_page.dart`
- Create: `lib/features/progress/edit_reflection_sheet.dart`
- Test: repository tests, `test/progress/workout_history_detail_*` tests

**Interfaces:**
- Consumes: `FinishReflectionFields` (Task 4), `normalizeWorkoutNote`/`checkFeel` (Task 1).
- Produces: `WorkoutSessionRecord updateWorkoutReflection({required String sessionUuid, required int expectedRevision, int? feel, int? effort, String? note})` — completed, non-deleted workouts only (`StateError` otherwise); `feel` only for strength, `effort` only for activities (`ArgumentError` otherwise); one transaction: fields, revision + 1, `enqueueCompletedInTransaction`; stale revision → `WorkoutRevisionConflict`; no change → returns without a write. A provider/flag that says whether Edit is allowed: false while the workout waits on conflict review, false for a workout with no outbox row and no remote state.

- [ ] **Step 1: Failing tests:** repository: `update writes fields, bumps revision and enqueues`, `same values write nothing`, `stale revision throws`, `deleted workout throws`, `effort edit on an activity`, `feel on an activity throws`, `Apple Watch workout can be edited`. Widget: `detail shows Felt 7/10 and the note`, `empty shows Add how it felt`, `edit saves and shows the new values`, `conflict shows This workout changed. Check and save again.`, `edit disabled during conflict review` (shows "Resolve the backup conflict first"), `edit disabled for an untracked workout`, light/dark and 200% text.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test test/workouts/ test/progress/` and the guards → PASS.
- [ ] **Step 5: Commit** `Workout rating: show and edit in history`.

### Task 6: Conflict review shows feel and note

**Files:**
- Modify: `lib/features/sync/workout_conflict_review_page.dart` (and the choices model if it lists differences)
- Test: existing conflict review tests

- [ ] **Step 1: Failing tests:** `review shows a note difference` (two versions differing only in note: both notes visible, labelled per version); `review shows feel per version`; `no feel or note shows nothing extra`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** `flutter test test/sync/` → PASS.
- [ ] **Step 5: Commit** `Workout rating: conflict review`.

### Task 7: ADR, docs and full verification

**Files:**
- Create: `docs/adr/0020-workout-rating-and-note.md` (Status: Accepted by the owner 2026-12-01; implemented in source, not deployed, released or device-verified). Decision: optional `feel` and `note` in the v1 payload, activities keep `effort`, editable as new revisions, cleared on delete, not in scores/Health/watches/telemetry, export lag until upload, older builds reject unknown keys on restore, deploy order.
- Modify: `AGENTS.md` data ownership Supabase bullet (add the rating and note; ADR-0020), `docs/CLOUD_SYNC.md`, `docs/SYNC_PROTOCOL.md` (keys and deploy order), `docs/PRIVACY_POLICY_INPUTS.md` (note is user-typed free text in the backup and export), `docs/ROADMAP.md`, `docs/RELEASE.md` (new section "Workout rating (#126, device checks, none run)": run `supabase-database` first; rate and note at Finish; skip; activity note; edit in history; edit on two phones → conflict review shows notes; restore on a second phone; export contains them; delete removes them; light/dark, 200% text), `docs/OBJECTBOX.md`.

- [ ] **Step 1:** Write the ADR and docs.
- [ ] **Step 2: Run** `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`; from the repository root `python3 -m unittest discover -s tool -p 'test_*.py'`; all pgTAP tests on local PostgreSQL 16 → all pass.
- [ ] **Step 3: Commit** `Docs: workout rating ADR and release checks`.
