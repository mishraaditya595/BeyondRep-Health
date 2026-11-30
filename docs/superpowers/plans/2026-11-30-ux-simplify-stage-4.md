# UX simplify stage 4: routines in the app, the builder and the catalogue

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (one implementer for the whole plan, strict superpowers:test-driven-development), then superpowers:requesting-code-review. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make a program an ordered routine everywhere on the phone. "Next" is the workout after the last one finished from that program. Programs are built on one screen, and the catalogue ships programs as ordered lists.

**Architecture:** This stage ships as two pull requests from the same branch, one after the other.

- **Part A (PR 4a)** changes the model from the bottom up:
  - pure routine rules
  - catalogue parser
  - payload v2 codec
  - ObjectBox routine migration at store open
  - repository
  - sync (outbox, restore, the pause)
  - Next and start
  - every screen that showed weekdays
  - watch snapshot
- After Part A, a build is complete. Programs are edited on a small ordered list page (the old My program page with weekdays removed).
- **Part B (PR 4b)**, opened after 4a merges:
  - the one-screen builder, which replaces the My program and Create program pages
  - catalogue schema 2 content with release 5

**Tech Stack:**
- Flutter 3.47.7 (`~/sdk/flutter/bin`), Riverpod, go_router, ObjectBox 5.3.2.
- Python 3 for the catalogue tools.
- Swift and Kotlin label changes only. Those compile on CI only.

**Spec:** `docs/superpowers/specs/2026-11-30-ux-simplify-design.md` (sections 3, 4 and 6). Read it together with `docs/adr/0019-programs-as-ordered-routines.md` ("Requirements for stage 4" (a) to (d)) and `contracts/program_backup/v2/README.md`.

## Global Constraints

**Routine rules**
- A program is an ordered list of 0 to 30 **unique** workouts. There are no weekdays, rest days, start day, or done/missed marks.
- **Next** is the workout after the last completed, non-deleted session from this program on this phone, wrapping around at the end. It is the first workout when there is no such session, or when that session's workout is no longer in the routine. With no workouts there is no Next.
- The routine position is never backed up (ADR-0019).

**Payload and conversion**
- The phone encodes program payload **v2** only.
  - `order` holds **lowercase** ids, while `workouts[].workout_id` keeps its stored case.
  - `order` lists every workout in `workouts`, exactly once.
- Conversion from v1 follows `contracts/program_backup/v2/conversion/*.json` exactly: non-rest days in day order, repeats dropped (first kept, compared case-insensitively), and unused workouts appended in `workouts` order.

**ObjectBox and outbox**
- Follow `docs/OBJECTBOX.md`:
  - stable UIDs
  - commit `objectbox.g.dart` together with `objectbox-model.json`
  - an old-database reopen test with a frozen fixture
  - never regenerate or hand-edit the existing frozen fixtures
  - **remove no entity or property** (the frozen fixtures compile against the live classes)
- An outbox entry already stored as v1 is never re-encoded (ADR-0019 (a)).

**Wording and design**
- User-visible text never says "plan" (`test/plan_wording_guard_test.dart`).
- Follow the calm rules in `test/calm_ui_guard_test.dart`: no eyebrows, no all-caps words, lime only for the one primary action and the **Next** marker.
- No "Day N", "Rest day", weekday names, "Missed", "Start for …" or "Change start day" in program UI.
- Use the kit only (`test/design_kit_guard_test.dart`). New widgets go into `lib/core/design/` first and are listed in `docs/DESIGN_SYSTEM.md`.

**Repository and commits**
- Synthetic data only. This is a public repo: never commit keys, `.env`, `supabase.local.json` or hosted refs.
- Commit trailers come from the session, and no model name may appear in commits or PRs.

## Review Focus

1. **Upgrade with an unsent change.** A phone has an `attempted` v1 program entry and a `pending` v1 entry when it upgrades. Both go out unchanged under their own operation UUIDs. The server converts them with the same rule, so nothing conflicts.
   - Test: `program_routine_migration_test.dart` "leaves v1 outbox entries untouched" (Task A4) and `program_upload_test.dart` "sends a stored v1 payload unchanged" (Task A6).
2. **Next after the routine changed.** The last finished workout was removed from the routine, or the routine became empty. Next falls back to the first workout, or to nothing with an "Add a workout" prompt and no Start, and the watch gets no `today`.
   - Tests: Tasks A1, A7, A9.
3. **Migration is safe to repeat.** A crash before commit leaves the store untouched. A second open changes nothing. A, rest, B, rest, A becomes A, B with no duplicate rows. All-rest becomes an empty routine. An archived program is migrated too.
   - Test: Task A4.
4. **Restored case mismatch.** A v2 program whose `order` is lowercase while `workouts` holds uppercase ids is restored with the workouts in that order, keeping each plan's stored UUID. A program the phone uploads back sends lowercase `order`.
   - Tests: Tasks A3 and A6.
5. **Builder leaves or saves stale.** Back with unsaved changes asks once ("Discard changes?"). Saving after a restore changed the program in the meantime shows "This program changed on another phone. Reopen it to edit." and writes nothing.
   - Tests: Tasks B1 and B3.

---

# Part A: the routine model (PR 4a)

During Part A, `flutter analyze` reports errors in screens that later tasks rewrite. Each task names the test files that must pass at its end, and those import only the layers already changed. Task A11 ends with analyze clean and the full suite green.

### Task A1: Routine rules (pure Dart)

**Files:**
- Create: `apps/mobile/lib/features/programs/domain/program_routine.dart`
- Test: `apps/mobile/test/programs/program_routine_test.dart`

**Interfaces:**
- Produces:
  - `List<String> routineFromWeek(List<String?> week, List<String> workoutIds)`: non-null entries of `week` in order, with repeats dropped. Comparison is case-insensitive and the first spelling is kept. Then every `workoutIds` entry not already present (case-insensitively) is appended in order.
  - `String? nextRoutinePlan(List<String> routine, String? lastPlanUuid)`: null for an empty routine. For a null or unknown `lastPlanUuid` it returns `routine.first`, otherwise the entry after it, wrapping around. Matching is case-insensitive.
  - `String localDateKey(DateTime localDate)`: moved here unchanged from `program_schedule.dart`. Re-export it from there until Task A11 deletes that file.

- [ ] **Step 1: Write the failing tests.**
  - `"matches every v1→v2 golden case"`: for each file in `../../contracts/program_backup/v2/conversion/`, build `week` from `v1.days` sorted by `day_index`, and `workoutIds` from `v1.workouts[].workout_id`. `routineFromWeek(...)` lowercased must equal `v2.order`.
  - `"A, B, A keeps first spelling"`: `routineFromWeek(['A1', null, 'b', 'a1'], [])` → `['A1', 'b']`.
  - `"next wraps"`: with routine `['a','b','c']`:
    - `nextRoutinePlan(r, 'c')` → `'a'`
    - `nextRoutinePlan(r, 'B')` → `'c'`
    - `nextRoutinePlan(r, null)` → `'a'`
    - `nextRoutinePlan(r, 'gone')` → `'a'`
    - `nextRoutinePlan([], 'a')` → `null`
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/programs/program_routine_test.dart`. Expected: FAIL, because the functions are undefined.
- [ ] **Step 3: Implement the three functions.**
- [ ] **Step 4: Run the tests again.** The same command should PASS.
- [ ] **Step 5: Commit.** Message: `feat(programs): routine conversion and Next rules`

### Task A2: Catalogue parser reads ordered programs

**Files:**
- Modify:
  - `lib/features/catalog/domain/catalog_models.dart` (`CatalogProgram`)
  - `lib/features/catalog/domain/catalog_parser.dart` (`supportedCatalogSchema`, `_program`)
  - `lib/features/catalog/domain/catalog_programs.dart`
- Test:
  - `test/catalog/catalog_parser_test.dart`
  - `test/catalog/catalog_programs_test.dart`
  - `test/catalog/catalog_fixtures.dart`

**Interfaces:**
- Produces:
  - `CatalogProgram.workouts` is a `List<String>` (ordered, unique template ids). It replaces `week`, and every user of `week` reads `workouts`.
  - `supportedCatalogSchema = 2`.
  - `daysPerWeek` stays as advice (0 to 7).

- [ ] **Step 1: Write the failing tests.**
  - `"parses a schema-2 program with workouts"`: a program with `"workouts": ["tpl.a","tpl.b"]` and `daysPerWeek: 3` parses to `workouts == ['tpl.a','tpl.b']`.
  - `"still parses a release-4 week"`: `week ['tpl.a',null,'tpl.b',null,'tpl.a',null,null]` → `['tpl.a','tpl.b']` (via `routineFromWeek(week, const [])`).
  - Rejections: duplicate ids in `workouts`, more than 30, an unknown template, both `week` and `workouts`, neither key. An empty `workouts` is rejected because a catalogue program needs at least one workout.
  - The existing `minAppCatalogSchema: 2` tests now use `3`.
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/catalog/catalog_parser_test.dart test/catalog/catalog_programs_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - `_program` accepts either shape.
  - For `week` it keeps today's checks: 7 entries, and `daysPerWeek` equals the number of non-null days.
  - `catalog_programs.dart` checks that every `workouts` template is loggable.
- [ ] **Step 4: Run the tests again.** The same command should PASS. Then run `flutter test test/catalog`. Expected: PASS, except for importer callers fixed in Task A5.
- [ ] **Step 5: Commit.** Message: `feat(catalog): parse ordered programs, read release-4 weeks`

### Task A3: Program payload v2 codec

**Files:**
- Modify:
  - `lib/features/programs/domain/program_payload.dart`
  - `lib/features/programs/domain/program_remote_models.dart`
- Test:
  - `test/programs/program_payload_test.dart`
  - `test/programs/program_remote_models_test.dart` (create it if it doesn't exist)

**Interfaces:**
- Produces:
  - `programPayloadSchemaVersion = 2`.
  - `ProgramSnapshot` drops `firstDayWeekday` and `week` and gains `final List<String> order`. Each entry is the **exact `workout_id` spelling from `workouts`**, so callers can match plan UUIDs directly.
  - `encodeProgramPayload(ProgramSnapshot)` writes v2. `order` is lowercased, and the keys are exactly the v2 set in `contracts/program_backup/v2/README.md`.
  - `decodeProgramPayload(Object?)` accepts v2 (strict, same rules as the server) and v1. A v1 payload is validated as today, then converted with `routineFromWeek(week, workoutIds)`.
  - `ProgramPayloadNewerSchema` (or the existing `newer_schema` path) fires only for `schema_version > 2`.
  - Leave the feed page and lookup envelope `schema_version` checks as they are, unless `20261130100000_program_routine_v2.sql` changed the envelope. Check it.

- [ ] **Step 1: Write the failing tests.**
  - Every `contracts/program_backup/v2/fixtures/valid/*.json` decodes and re-encodes to an equal map. Every `invalid/*.json` throws, except `schema_version_1.json` and `uppercase_order_id.json` (see below).
  - Every `contracts/program_backup/v1/fixtures/valid/*.json` decodes, and its `order` matches the conversion rule.
  - `"order matches workouts case-insensitively"`: `workouts` holds `'00000000-0000-4000-8000-10000000000A'` and `order` its lowercase form. The decoded `order` is `['00000000-0000-4000-8000-10000000000A']`, and encoding gives a lowercase `order`.
  - `uppercase_order_id.json` is invalid for the **server**. The phone decoder tolerates it (ADR-0019 (b)), and the test says so in its name.
  - `"schema 3 is newer"`: a payload with `schema_version: 3` raises `newer_schema`.
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/programs/program_payload_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** The same command, plus the remote models test, should PASS.
- [ ] **Step 5: Commit.** Message: `feat(programs): payload v2 codec, v1 decode for old data`

### Task A4: ObjectBox routine migration at store open

**Files:**
- Create:
  - `apps/mobile/test/programs/fixtures/objectbox_pre_routine.g.dart`: copy the current `lib/objectbox.g.dart` **before** codegen. The header says "frozen before the routine migration, do not regenerate", like the other fixtures.
  - `lib/features/programs/data/program_routine_migration.dart`
  - `test/programs/program_routine_migration_test.dart`
- Modify:
  - `lib/features/workouts/data/workout_entities.dart`: `TrainingProgramEntity` gains `int routineVersion = 0`.
  - `lib/objectbox-model.json`, `lib/objectbox.g.dart`: from `dart run build_runner build --delete-conflicting-outputs`.
  - `lib/core/storage/account_store.dart` (`openBoundAccountStore`)
  - `docs/OBJECTBOX.md` (program section)

**Interfaces:**
- Produces:
  - `int migrateProgramsToRoutines(Store store)`. It runs in one write transaction and returns the number of programs changed. For every program with `routineVersion == 0`, archived ones included:
    1. Build `week` from its `ProgramDayEntity` rows sorted by `dayIndex`.
    2. Compute `routine = routineFromWeek(week, const [])`. Nothing is appended: the phone's v1 backups listed only the workouts a day used, so this matches what the server converted.
    3. Rewrite the program's day rows so there is exactly one row per routine entry, with `dayIndex` = position and a non-null `planUuid`. Keep the existing row UUID of each first occurrence, and delete the rest.
    4. For a non-archived program, archive every non-archived plan it owns (`programUuid`) that is not in the routine.
    5. Set `routineVersion = 1`. Do not change `updatedAtMs`. Write no outbox entry.
  - Rows from now on: a `ProgramDayEntity` is one routine slot, with `dayIndex` = position (0 to 29) and `planUuid` always set. `firstDayWeekday` and `activatedLocalDate` stay in the entity, unread.
  - Every program written from now on (create, import, restore, kept-both copy) sets `routineVersion = 1`. That is done in Tasks A5 and A6.
  - `openBoundAccountStore` calls `migrateProgramsToRoutines(store)` right after opening and before returning the store.

- [ ] **Step 1: Freeze the fixture.** Copy `lib/objectbox.g.dart` to `test/programs/fixtures/objectbox_pre_routine.g.dart` and fix its header comment.
- [ ] **Step 2: Write the failing test.** `program_routine_migration_test.dart` opens `Store(legacy.getObjectBoxModel())` from the fixture and seeds it through the real `ObjectBoxProgramRepository` at the pre-change commit (as `objectbox_program_sync_migration_test.dart` does):
  - program P1: week A, rest, B, rest, A, rest, rest
  - P2: all rest
  - P3: archived, week C, D
  - P4: owns a live plan E that no day uses
  - one `attempted` and one `pending` v1 outbox entry for P1

  It closes the store, reopens it with the current model, calls `migrateProgramsToRoutines`, and asserts:
  - P1 rows are `[A, B]`, with dayIndex 0 and 1 and the original first row UUIDs
  - P2 has 0 rows
  - P3 rows are `[C, D]`
  - plan E is archived
  - every program has `routineVersion == 1`
  - `updatedAtMs` is unchanged
  - both outbox entries are byte-equal and in the same state
  - the return value is 4
  - a second call returns 0 and changes nothing
- [ ] **Step 3: Run it and see it fail.** Run `flutter test test/programs/program_routine_migration_test.dart`. Expected: FAIL.
- [ ] **Step 4: Implement.** Add the entity field, run codegen and check `git diff lib/objectbox-model.json`: it should add one property and change no existing UID. Then add the migration function and call it at store open. Add the routine section to `docs/OBJECTBOX.md`.
- [ ] **Step 5: Run the tests.** Run `flutter test test/programs/program_routine_migration_test.dart test/programs/objectbox_program_sync_migration_test.dart test/workouts/objectbox_program_migration_test.dart`. Expected: PASS. The older migration tests now also run the routine migration if they open through `openBoundAccountStore`; update only their assertions about day rows.
- [ ] **Step 6: Commit.** Message: `feat(programs): migrate weekly programs to routines on store open`

### Task A5: Program repository as a routine

**Files:**
- Modify:
  - `lib/features/programs/domain/program_models.dart`
  - `lib/features/programs/domain/program_repository.dart`
  - `lib/features/programs/data/objectbox_program_repository.dart`
- Test:
  - `test/programs/objectbox_program_repository_test.dart`
  - `test/train/program_test_support.dart`
  - `test/today/today_program_test_support.dart`

**Interfaces:**
- Produces:
  - `TrainingProgramRecord` drops `firstDayWeekday`, `days` and `activatedLocalDate`, and gains `final List<String> routine` (plan UUIDs in order). `ProgramDayRecord` is deleted.
  - `importProgram({requestUuid, program, templateRows, templateNames, templateDescriptions, release, required bool makeActive, required DateTime localToday})`:
    - no `firstDayWeekday`
    - one plan per template in `program.workouts`, in order
  - `createProgram({requestUuid, name, description, required List<ProgramWorkoutSource> workouts, required bool makeActive, required DateTime localToday})`:
    - the routine is `workouts` in order
    - an empty list is allowed
    - more than 30 throws `ProgramWorkoutLimit`
  - `String addWorkout(String programUuid, ProgramWorkoutSource source, {required String requestUuid})` appends at the end. At 30 it throws `ProgramWorkoutLimit`.
  - `void replaceWorkout(String programUuid, int position, String planUuid)` replaces the routine slot with a plan the program owns and archives the plan it replaced. A plan already in the routine throws `ArgumentError`. (This replaces `setDayPlan`.)
  - `void moveWorkout(String programUuid, int from, int to)`.
  - `void removeWorkout(String programUuid, String planUuid)` removes the slot and archives the plan.
  - `setFirstWeekday` and `setDayPlan` are removed.
  - Every content change writes its outbox entry in the same transaction, as today.
  - `setActive` keeps its signature. It may still write `activatedLocalDate`, but nothing reads it.

- [ ] **Step 1: Rewrite the failing tests.** Replace the repository tests about weekdays and days with:
  - import keeps catalogue order and has no duplicate plans
  - create with 0 workouts
  - addWorkout appends, and the 31st throws
  - move 2→0 reorders and queues one outbox entry
  - remove archives the plan and queues one entry
  - replace archives the old plan
  - replacing with a plan already in the routine throws
  - a repeated `requestUuid` changes nothing
  - a new program has `routineVersion == 1`
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/programs/objectbox_program_repository_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Update the two test support files to the new API.
- [ ] **Step 4: Run the tests again.** The same command should PASS.
- [ ] **Step 5: Commit.** Message: `feat(programs): repository stores ordered routines`

### Task A6: Sync, restore and the paused restore (ADR-0019 a to d)

**Files:**
- Modify:
  - `lib/features/programs/data/objectbox_program_outbox.dart` (`_snapshotOf`)
  - `lib/features/programs/data/objectbox_program_restore_importer.dart`
  - `lib/features/programs/data/program_notice_repository.dart` (or the importer)
  - `lib/features/sync/workout_upload_coordinator.dart` (once-per-session block next to `backfillPrograms`)
- Test:
  - `test/programs/objectbox_program_outbox_test.dart`
  - `test/programs/program_restore_test.dart`
  - `test/sync/program_upload_test.dart`

**Interfaces:**
- Produces:
  - `_snapshotOf` builds a v2 snapshot: `order` is the routine, and `workouts` lists **every** routine plan.
  - Enqueue never touches an `attempted` or `conflict` entry. That is today's behaviour; it is now pinned by a test.
  - The restore importer writes routine rows from `snapshot.order`. It matches plans by exact id, because the decoder already returned stored spellings. It keeps archiving owned plans that are not in `snapshot.workouts`. New and kept-both programs get `routineVersion = 1`, and kept-both copies copy the routine.
  - A new importer method `bool clearNewerSchemaBlock()` clears `blockedCode` and `blockedAtMs` only on cursors whose `blockedCode == 'newer_schema'`, and returns whether it cleared any. The coordinator calls it once per app session, before the first program pull, guarded like `_programBackfillChecked`. `invalid_change` stays blocked.

- [ ] **Step 1: Write the failing tests.**
  - Outbox: `"queues a v2 payload whose order is the routine"`, and `"leaves an attempted v1 entry byte-equal when a new edit is queued"`.
  - Upload: `"sends a stored v1 payload unchanged"`. The transport receives `jsonDecode` of the stored v1 string under the stored operation UUID.
  - Restore:
    - `"restores order from v2"`
    - `"restores a v1 page entry as a routine"`
    - `"matches uppercase workout ids"`
    - `"kept-both copy keeps the order"`
  - Coordinator: `"clears a newer_schema pause once per session and pulls"`, and `"keeps an invalid_change pause"`.
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/programs/objectbox_program_outbox_test.dart test/programs/program_restore_test.dart test/sync/program_upload_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** The same command, plus `test/programs`, should PASS.
- [ ] **Step 5: Commit.** Message: `feat(programs): back up and restore routines as payload v2`

### Task A7: Next and starting a program workout

**Files:**
- Modify:
  - `lib/features/programs/application/program_providers.dart`
  - `lib/features/programs/presentation/start_program_day.dart` (rename the file to `start_program_workout.dart`)
  - `lib/features/train/active_workout_state.dart` (`startProgramDay`)
  - `lib/features/workouts/data/objectbox_workout_repository.dart` (`listProgramSessions`)
  - `lib/features/train/train_library_state.dart` (`planFitProvider`)
- Delete:
  - `lib/features/programs/domain/program_status.dart`
  - `lib/features/programs/domain/program_schedule.dart`

  Move `localDateKey` users to `program_routine.dart`.
- Test:
  - Create `test/programs/program_routine_provider_test.dart`.
  - Rewrite `test/programs/start_program_day_test.dart` as `start_program_workout_test.dart`.
  - Delete `program_status_test.dart`, `program_schedule_test.dart` and `program_week_provider_test.dart`.
  - Adapt `program_week_refresh_test.dart` to the new provider.

**Interfaces:**
- Produces:
  - `listProgramSessions` returns completed, non-deleted sessions with `programUuid != null`, most recently completed first. The `programDayLocalDate` filter is dropped.
  - `class ProgramRoutineView { TrainingProgramRecord program; List<WorkoutPlanRecord> plans /* routine order */; String? nextPlanUuid; }`
  - `programRoutineProvider` (replaces `programWeekProvider`) is a Riverpod provider of `ProgramRoutineView?` for the active program. Its `nextPlanUuid` is `nextRoutinePlan(program.routine, <planUuid of the newest session with this programUuid>)`. It keeps the same invalidation points as `programWeekProvider`.
  - `activeProgramCardProvider` exposes the Next plan.
  - `ActiveWorkoutController.startProgramWorkout({required String programUuid, required String planUuid, DateTime? now})`:
    - It fails with `ProgramWorkoutChanged` when the plan is not in the program's routine (this replaces `ProgramDayChanged` and the missed path).
    - It passes `programDay: (programUuid, localDateKey(now))` to the engine, which is unchanged. `programDayLocalDate` stays as the start date for history and watch echoes.
  - `startProgramWorkoutFlow(BuildContext, WidgetRef, {required String programUuid, required String planUuid})` replaces the day helper.
  - `planFitProvider` ranks `programRoutineProvider.plans`, with no weekday gating.

- [ ] **Step 1: Write the failing tests.**
  - Provider:
    - no sessions → Next is first
    - last finished B of A, B, C → C
    - last finished C → A
    - last finished a removed plan → A
    - empty routine → null
    - a deleted or discarded session is ignored
    - a watch-imported session (`programUuid` set by `_recordProgramDay`) counts
  - Start:
    - starting any routine workout works and writes `programUuid` plus today's key
    - a plan outside the routine → `ProgramWorkoutChanged`
    - a double tap starts once (keep the existing guard test)
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/programs/program_routine_provider_test.dart test/programs/start_program_workout_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** The same command should PASS.
- [ ] **Step 5: Commit.** Message: `feat(programs): Next workout replaces today's day`

### Task A8: Screens without weekdays

**Files:**
- Modify:
  - `lib/features/today/today_program_card.dart` and `today_page.dart`. `TodayMissedLine` and `_confirmMissed` are removed.
  - `lib/features/train/train_page.dart` (program start card).
  - `my_program_page.dart` and `create_program_page.dart`.
  - `program_detail_page.dart` and `programs_page.dart` (subtitles).
  - `plan_editor_page.dart`: `programDay` becomes `bool addToProgram`.
  - `workout_source_sheet.dart`: drop `RestChoice` and the Rest option.
  - `lib/app/beyondrep_app.dart`: route `?day=` becomes `?add=1`.
- Delete:
  - `lib/features/train/different_workout_sheet.dart`
  - `lib/features/train/program_weekday_sheet.dart`
  - their tests
- Create: `test/routine_wording_guard_test.dart`
- Test:
  - `test/today/today_program_card_test.dart` and `today_missed_real_store_test.dart` (delete the latter)
  - `test/train/programs_pages_test.dart`, `create_program_page_test.dart`, `train_start_card_test.dart` and `workout_source_sheet_test.dart`
  - `test/accessibility/training_library_a11y_test.dart` and `test/restart/training_library_restart_test.dart`

**Interfaces:**
- Consumes: `programRoutineProvider`, `startProgramWorkoutFlow`, and the repository API from Task A5.
- Produces the following copy, exactly:
  - **Today hero:**
    - title `Next: <workout>`, primary **Start**, subtitle `<program>`
    - an empty routine shows `Add a workout to <program>`, with an **Add a workout** action that opens My program
    - no rest, done, missed or weekday states
  - **Train start card:** the same Next and Start. "Do a different workout" is removed.
  - **My program page** (an interim editor until Part B):
    - the program name, then one row per routine workout in order, with a **Next** tag (lime) on the Next row
    - tapping a row opens the workout editor
    - the row ⋯ offers `Start`, `Move up`, `Move down` and `Remove from program` (asks first)
    - **Add a workout** appends through the source sheet, without Rest
    - **Make active** when inactive
    - no "This week", weekday, "Day N" or "Change start day"
  - **Create program page:** name plus an ordered list of chosen workouts (add, remove, move), with no weekdays. Save calls `createProgram`, with `makeActive` true when no program is active.
  - **Program detail (catalogue):**
    - rows read `1  <workout>`, `2  <workout>`, …
    - the line under the title is `<n> workouts · about <daysPerWeek> days a week`
    - **Add program** adds without a sheet, making it active when no program is active
    - the snackbar reads `Added <name>` or, when another program is active, `Added <name>. Make it active from Programs.`
  - **`routine_wording_guard_test.dart`** fails if any `.dart` file under `lib/features/{train,today,programs}` contains the string literals `Rest day`, `Missed`, `Start for`, `Change start day`, `Day 1 falls on`, or `'Day $`.

- [ ] **Step 1: Write the failing tests.**
  - Add the wording guard.
  - Rewrite the widget tests above to the new copy. Each screen needs a test for the empty routine, and a test that Next is lime and the only filled button.
  - Accessibility: the Next row's semantics label is `Next, <workout>`.
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/routine_wording_guard_test.dart test/today test/train/programs_pages_test.dart test/train/create_program_page_test.dart test/train/train_start_card_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** The same command, plus the a11y and restart tests and `test/plan_wording_guard_test.dart` and `test/calm_ui_guard_test.dart`, should PASS.
- [ ] **Step 5: Commit.** Message: `feat(train): programs show Next instead of weekdays`

### Task A9: Watch snapshot sends Next

**Files:**
- Modify:
  - `lib/features/watch/application/watch_snapshots.dart` (`buildPlansSnapshot`)
  - `watch_sync_controller.dart`: listen to `programRoutineProvider`.
  - `apps/watch_os/Sources/Features/Train/TrainPage.swift` and `apps/watch_os/Sources/Features/Root/RootView.swift`: label and comments.
  - `apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/TrainScreen.kt`, `WatchViewModel.kt` and `workout/WorkoutActions.kt`: label, content description and comments.
- Test:
  - `test/watch/watch_snapshots_test.dart`
  - `test/watch/watch_sync_controller_test.dart`

**Interfaces:**
- Produces:
  - The `today` object is `{plan_id: Next, program_id, local_date: localDateKey(now), label: Next name}`. It is absent when there is no Next.
  - The other workouts are listed in routine order, then non-program plans as before.
  - There is no wire or contract change. `program_day` echoes are imported as today.
  - Native labels change from `Today` to `Next`, and the Wear OS description from `"Today, …"` to `"Next, …"`.

- [ ] **Step 1: Write the failing tests.**
  - `"today is the Next workout with today's date"`
  - `"no today for an empty routine"`
  - `"workouts follow routine order"`
  - `"after finishing Next the snapshot moves on"`: the controller re-sends after `programRoutineProvider` changes.
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/watch/watch_snapshots_test.dart test/watch/watch_sync_controller_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Make the Dart change and the native label edits. Swift and Kotlin builds run on CI only; say so in the PR.
- [ ] **Step 4: Run the tests again.** The same command, plus `test/watch`, should PASS.
- [ ] **Step 5: Commit.** Message: `feat(watch): send the Next program workout as today`

### Task A10: Remaining callers

**Files:**
- Modify the remaining compile errors and failing tests that `flutter analyze` and `flutter test` report:
  - `program_swaps.dart`
  - `test/train/swap_test_support.dart`
  - `training_library_harness.dart`
  - `support/workout_export_fakes.dart`
  - `catalog_retire_test.dart`
  - `train_plan_fit_test.dart`
  - `plan_builder_widget_test.dart`
  - `objectbox_watch_workout_importer_test.dart`
  - and any others the tools report
- Change no behaviour beyond the routine model.

- [ ] **Step 1: Run analyze.** From `apps/mobile`, run `flutter analyze`. Expected: no issues.
- [ ] **Step 2: Run the full suite.** Run `flutter test`. Expected: all pass. A failure caused by weekday semantics is fixed in the test only when the spec makes the old assertion wrong.
- [ ] **Step 3: Commit.** Message: `test: move remaining program tests to routines`

### Task A11: Docs and the full gate for 4a

**Files:**
- `CLAUDE.md`: add a stage 4a line.
- `docs/ROADMAP.md`.
- `docs/RELEASE.md`: add "UX simplify stage 4a" device checks:
  - an upgrade from a weekly build keeps the programs, in order, without repeats
  - Next moves after Finish, on the phone and on the watch
  - a paused program restore resumes after the upgrade
  - two phones restore the same order
  - **run `supabase-database` before uploading this build**
- `docs/SYNC_PROTOCOL.md`: the phone now sends v2.
- `docs/adr/0019-programs-as-ordered-routines.md`: under "Requirements for stage 4", note where (a) to (d) are implemented.
- `docs/DESIGN_SYSTEM.md`: the Next tag.

- [ ] **Step 1: Write the docs.**
- [ ] **Step 2: Run the gate.**
  - From `apps/mobile`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`.
  - From the repo root: `python3 -m unittest discover -s tool -p 'test_*.py'`.
  - Expected: all clean. Record the counts.
- [ ] **Step 3: Commit.** Message: `docs: stage 4a routine model`

---

# Part B: the builder and catalogue release 5 (PR 4b, after 4a merges)

### Task B1: Atomic routine save

**Files:**
- Modify:
  - `program_repository.dart` and `objectbox_program_repository.dart`
  - `program_models.dart` (draft types)
- Test: `test/programs/objectbox_program_repository_test.dart` (group `saveRoutine`)

**Interfaces:**
- Produces:
  - `class RoutineWorkoutDraft { final String planUuid; final String name; final String description; final List<PlanExerciseRecord> rows; }`
  - `class ProgramChanged implements Exception {}`
  - `TrainingProgramRecord saveRoutine({required String programUuid, required bool isNew, required String name, required String description, required List<RoutineWorkoutDraft> workouts, int? expectedUpdatedAtMs, required DateTime localToday})`
- Behaviour:
  1. In one ObjectBox transaction it creates the program when `isNew` (sourceId `custom`). A repeated `programUuid` with `isNew` returns the existing program.
  2. It upserts every draft as a program-owned plan with its rows (rows validated with `PlanExerciseRecord.validate`) and archives owned plans that are not in `workouts`.
  3. It writes routine rows in draft order and queues one outbox entry.
  4. It makes the program active when `isNew` and no program is active.
  5. It throws `ProgramChanged`, writing nothing, when `expectedUpdatedAtMs` differs from the stored value.
  6. It throws `ProgramWorkoutLimit` for more than 30 drafts and `ArgumentError` for duplicate `planUuid` or an empty name.
  7. Exercise UUIDs must exist locally; the builder materializes templates first (Task B3).

- [ ] **Step 1: Write the failing tests.**
  - `"creates program, workouts, order and one outbox entry"`
  - `"edit reorders, renames and archives a removed workout"`
  - `"stale expectedUpdatedAtMs throws ProgramChanged and writes nothing"`
  - `"new program becomes active only when none is active"`
  - `"31 workouts throws"`
  - `"crash inside the transaction leaves nothing"`: inject a failing row.
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/programs/objectbox_program_repository_test.dart --plain-name saveRoutine`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** The same command should PASS.
- [ ] **Step 5: Commit.** Message: `feat(programs): save a whole routine atomically`

### Task B2: Kit additions

**Files:**
- Modify:
  - `lib/core/design/inputs.dart`
  - `lib/features/train/exercise_picker_sheet.dart`
  - `docs/DESIGN_SYSTEM.md`
- Test:
  - `test/design/ns_stepper_test.dart`
  - `test/train/exercise_picker_sheet_test.dart`

**Interfaces:**
- Produces:
  - `NsStepper({required String label, required int value, required int min, required int max, int step = 1, String Function(int)? format, required ValueChanged<int> onChanged})`:
    - − and + buttons of at least 48 dp
    - disabled at the bounds
    - semantics `<label> <formatted value>` with increase and decrease actions
  - `Future<List<ExerciseRecord>> showExercisesPicker(BuildContext, WidgetRef, {required String title})`:
    - the existing picker with ticks and the same search and filters
    - an `Add <n>` primary button, disabled at 0
    - returns them in tick order, or an empty list on dismiss

- [ ] **Step 1: Write the failing tests.**
  - The stepper clamps at min and max and is announced.
  - The picker returns two ticked exercises in tick order, and "Add 2" reflects the count.
- [ ] **Step 2: Run them and see them fail, then implement, then run them again.** Run `flutter test test/design/ns_stepper_test.dart test/train/exercise_picker_sheet_test.dart`. Expected: FAIL, then PASS.
- [ ] **Step 3: Commit.** Message: `feat(design): stepper and multi-select exercise picker`

### Task B3: One-screen program builder

**Files:**
- Create:
  - `lib/features/train/program_builder_state.dart`
  - `lib/features/train/program_builder_page.dart`
  - `lib/features/train/row_targets_sheet.dart`
- Delete:
  - `my_program_page.dart` and `create_program_page.dart`, with their tests (move the cases that still apply)
- Modify:
  - `lib/app/beyondrep_app.dart`: routes `/train/programs/new` and `/train/programs/:uuid/edit` go to the builder. The old `/train/programs/:uuid` program route redirects to edit.
  - `train_page.dart` and `programs_page.dart`: Edit and Create program route there.
  - `today_program_card.dart`: "Add a workout" opens the builder.
- Test:
  - `test/train/program_builder_state_test.dart`
  - `test/train/program_builder_page_test.dart`
  - the a11y test (builder at 2× text) and the tablet test (840 dp)

**Interfaces:**
- Consumes: `saveRoutine`, `RoutineWorkoutDraft`, `ProgramChanged`, `NsStepper`, `showExercisesPicker`, the swap sheet (`swap_exercise_sheet.dart`), `showNsActionSheet` and `NsDialog`.
- Produces:
  - `ProgramBuilderDraft` (pure, immutable), with operations:
    - `rename`
    - `addWorkout(name)`
    - `duplicateWorkout(i)`, which copies the rows with new UUIDs and names the copy `<name> copy`
    - `removeWorkout(i)`
    - `moveWorkout(from, to)`
    - `addExercises(i, List<ExerciseRecord>)`, with defaults of 3 sets × 8–12 and rest 90 s, or for duration exercises 3 × 30 s and rest 90 s (the plan editor's defaults)
    - `setTargets(i, rowUuid, …)`, `setNote`, `removeExercise`, `swapExercise`, `moveExercise`
    - `isDirty`
  - The page follows spec section 4. Copy:
    - `New program` or `Edit program`
    - **Save**, the only lime button
    - `Name`
    - workout header `<n>  <name>` with ✎ (rename) and ⋯ (`Rename`, `Duplicate`, `Remove`)
    - an exercise row of `name`, then `3 × 8–12 · rest 1:30`
    - an exercise row ⋯ with `Sets and reps`, `Note`, `Swap`, `Remove`
    - `Add exercises`, `Add workout` and `Use a ready-made workout`. The last opens the existing source sheet with "Workout templates" and "My saved workouts"; a template's exercises are materialized with the same helper the repository uses for `TemplateWorkoutSource`, exposed if private.
    - the top ⋯ holds `Add description`, `Make active` (inactive programs only) and `Delete program` (asks first, then archives)
  - Workouts reorder by long-press drag (Flutter `ReorderableListView` with the kit's card style). Each row also has `Move up` and `Move down` semantics actions.
  - Leaving with unsaved changes: `Discard changes?` with `Discard` and `Keep editing`, asked once.
  - On `ProgramChanged` the page shows `This program changed on another phone. Reopen it to edit.` and keeps the draft.
  - An empty name blocks Save with `Give the program a name`. 30 workouts disables Add workout with `Up to 30 workouts`.

- [ ] **Step 1: Write the failing state tests.** Cover each operation, `isDirty`, and duplicate giving new row UUIDs.
- [ ] **Step 2: Write the failing page tests.**
  - New → name → Add workout → Add exercises (2) → Save → `saveRoutine` called with the expected drafts, and the program is active.
  - Edit reorders by drag.
  - Back with changes asks once.
  - `ProgramChanged` shows the message.
  - Targets sheet steppers change `3 × 8–12` to `4 × 6–8`.
  - Swap replaces the exercise.
  - The plan, calm and routine wording guards still pass.
- [ ] **Step 3: Run them and see them fail.** Run `flutter test test/train/program_builder_state_test.dart test/train/program_builder_page_test.dart`. Expected: FAIL.
- [ ] **Step 4: Implement.** Then run `flutter test test/train test/today test/accessibility`. Expected: PASS.
- [ ] **Step 5: Commit.** Message: `feat(train): one-screen program builder`

### Task B4: Catalogue schema 2 and release 5

**Files:**
- Modify:
  - `catalog/schema/catalog.schema.json`: the program has `workouts`, an array of 1 to 30 unique template-id strings, instead of `week`. The root `schemaVersion` and `minAppCatalogSchema` may be 2.
  - `scripts/catalog_validate.py`: `workouts` is unique, has 1 to 30 entries and uses known, non-retired templates. `daysPerWeek` is 1 to 7, with no equality check.
  - `scripts/catalog_build.py`: `publish` gains `--schema-version` and `--min-app-schema`, both defaulting to the previous lock entry's values.
  - `catalog/programs/programs.json`: mechanical `week` → `workouts` conversion with the stage-3 rule. The 8 repeating programs lose the repeat. Their descriptions are rewritten to describe alternation, for example "Alternate A and B, about 3 days a week", instead of per-week placement.
  - `tool/test_catalog_content.py`: remove `rest_spacing_errors` and the twice/once rule. Add "no duplicate workouts" and "descriptions name no weekday". Keep the minutes and orphan checks over `workouts`.
  - `tool/test_catalog_validate.py` and `tool/test_catalog_build.py`
  - `docs/CATALOG.md` and `catalog/README.md`
- Generate: `supabase/migrations/20261130110000_catalog_release_5.sql`, `catalog/releases.lock.json` and `catalog/CHANGELOG.md`, via `python3 scripts/catalog_build.py publish --timestamp 20261130110000 --published-at 2026-11-30T11:00:00Z --schema-version 2 --min-app-schema 2`.

The expected `workouts` of the 8 changed programs:
- `full-body-3-day`: a, b
- `dumbbell-home-3-day`: full-body-dumbbell, dumbbell-full-body-b
- `push-pull-legs-6-day`: push-day, pull-day-supported, legs-day
- `strength-5x5`: a, b
- `low-volume-3-day`: a, b
- `kettlebell-3-day`: kettlebell-full-body, kettlebell-full-body-b
- `bodyweight-3-day`: bodyweight-full-body, bodyweight-full-body-b
- `band-3-day`: band-full-body, band-full-body-b

The other 9 keep their non-rest days in order.

- [ ] **Step 1: Update the Python tests first.**
  - The validator rejects `week`, duplicates and 31 entries.
  - The build test checks that publish writes `schemaVersion 2` and `minAppCatalogSchema 2`.
  - The content tests above.
  Then run `python3 -m unittest tool.test_catalog_validate tool.test_catalog_build tool.test_catalog_content`. Expected: FAIL.
- [ ] **Step 2: Implement.** Update the schema, validator, build flags and content, then publish release 5.
- [ ] **Step 3: Run the tests again.** Run `python3 -m unittest discover -s tool -p 'test_*.py'`. Expected: PASS. Also run the Dart parser test against the new `catalog/programs/programs.json` assembled snapshot; if none exists, add one to `test/catalog/catalog_parser_test.dart` that reads the release-5 JSON from the migration.
- [ ] **Step 4: Commit.** Message: `feat(catalog): ordered programs, schema 2, release 5`

### Task B5: Docs and the full gate for 4b

**Files:**
- `CLAUDE.md`
- `docs/ROADMAP.md`
- `docs/RELEASE.md`: stage 4b device checks:
  - build a program
  - drag to reorder
  - inline steppers at 2× text
  - VoiceOver on drag
  - tablet
  - catalogue release 5 shows 17 programs and the old build shows "update"
- `docs/DESIGN_SYSTEM.md`

- [ ] **Step 1: Write the docs.**
- [ ] **Step 2: Run the gate.** Run the same commands as Task A11. Expected: all clean. Record the counts.
- [ ] **Step 3: Commit.** Message: `docs: stage 4b builder and catalogue release 5`

## Deployment note (for the PR text)

Adi runs the `supabase-database` Codemagic job **right before uploading the first stage 4 build**, and not earlier. That one run applies both the stage 3 routine migration and the catalogue release 5 migration. Pre-stage-4 builds then keep their cached release-4 catalogue and show "update the app" for the library, and their program restore pauses after their next program change (ADR-0019).
