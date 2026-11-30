# Exercise Swap Implementation Plan (issue #122)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Swap one exercise for a close catalogue alternative in the live workout and the workout editor, and at Finish ask whether program-workout swaps were just for today or should update the program.

**Architecture:** A pure ranking function in `features/catalog/domain/`; one new atomic ObjectBox operation `swapExercise` on `WorkoutRepository`; two local-only fields on `WorkoutExerciseEntity` plus a one-row `TrainingPreferenceEntity` for "My equipment"; a self-contained swap sheet with a small `SwapExerciseButton` entry widget so the parallel UX-simplification work can move it freely; the Finish flow gains a sheet when program swaps exist, applied after the finish commit through `savePlan`.

**Tech Stack:** Flutter 3.47.7, Riverpod, ObjectBox (codegen via build_runner), flutter_test.

**Spec:** `docs/superpowers/specs/2026-11-30-exercise-swap-design.md` (read it first; its "Clarifications" section is binding).

## Global Constraints

- All commands run from `apps/mobile/`. Flutter SDK may be at `/tmp/claude-0/sdk/flutter` (needs `git config --global --add safe.directory '*'`).
- UI uses only the kit in `lib/core/design/` (`showNsSheet`, `showNsConfirm`, `NsChip`, `NsTag`, snackbars from the kit). `test/design_kit_guard_test.dart` must stay green.
- No user-visible word "plan" (`test/plan_wording_guard_test.dart`). Say "workout" / "program".
- New ObjectBox properties get fresh UIDs from codegen; commit `lib/objectbox.g.dart` and `lib/objectbox-model.json`. Never edit existing UIDs.
- `swappedFromDefinitionUuid`, `planExerciseUuid` and `TrainingPreferenceEntity` are **local only**: never in the outbox payload, cloud export, restore or watch messages.
- No Supabase, `contracts/`, catalogue or watch-app change.
- Candidate list page size: 5; "Show more" adds 5.
- Swap is offered only on strength sessions (`session.activity == null`), in progress or paused.
- Before each commit: `dart format --output=none --set-exit-if-changed lib test` and `flutter analyze` clean.

## Review Focus

1. **Process death mid-swap / after swap:** reopening the store shows the swapped exercise with both fields and its sets intact — pinned in Task 4 (reopen test).
2. **Swapping an exercise whose rest timer is running or which is the selected exercise:** rest deadline is kept and the checkpoint points at the new exercise — pinned in Task 4.
3. **Saved workout edited or the program deleted between start and Finish:** "Update" silently skips missing/changed rows, workout stays finished, snackbar "Your workout is saved. The program was not changed." when nothing could be applied — pinned in Task 7.
4. **Watch following a phone workout sends a command for a set that a swap removed or moved:** moved set still accepted; removed set ends up in `rejectedCommands` — pinned in Task 5.
5. **Large text / narrow phone:** swap sheet and Finish sheet at text scale 2.0 have no overflow — pinned in Tasks 6 and 7.

---

### Task 1: Candidate ranking (pure)

**Files:**
- Create: `lib/features/catalog/domain/exercise_swap.dart`
- Test: `test/catalog/exercise_swap_test.dart` (build `CatalogExercise` values inline or via `test/catalog/catalog_fixtures.dart`)

**Interfaces:**
- Produces:
  ```dart
  class SwapSubject {
    const SwapSubject({required this.mode, this.category, this.primaryMuscles = const [], this.secondaryMuscles = const [], required this.muscleGroup});
    final String mode; final String? category; final List<String> primaryMuscles; final List<String> secondaryMuscles; final String muscleGroup;
  }
  /// Null when the exercise cannot be swapped (no definition, or a custom exercise with an empty muscle group).
  SwapSubject? swapSubjectFor({required String? definitionUuid, required List<ExerciseRecord> local, CatalogSnapshot? catalog});
  List<CatalogExercise> swapCandidates(SwapSubject current, List<CatalogExercise> catalogue, Set<String> equipment, Set<String> excludeIds);
  ```
- `swapSubjectFor`: catalogue entry with id == `definitionUuid` wins (category, mode, muscles, group); else the local `ExerciseRecord` with that uuid (category = null, mode = `inputMode`, primaries/secondaries from the record, group = `muscleGroup`); else null. Return null when group is empty and there are no primaries.

- [ ] **Step 1: Write failing tests** — names and assertions:
  - `tier 1 beats tier 2 beats tier 3`: subject `push_horizontal`/`chest`; candidates A (`push_horizontal`, primary `chest`), B (`isolation`, primary `chest`), C (`push_vertical`, primary `front_delts`, group same as subject) → `[A, B, C]`.
  - `drops retired, other mode, excluded and needs-missing-equipment`: each excluded; `equipment = {'dumbbell'}` keeps a `['dumbbell']` and a `['bodyweight']` exercise, drops `['barbell']` and `['dumbbell','bench']`.
  - `empty equipment means everything`.
  - `ranks by overlap within a tier`: shared primary = 2, primary↔secondary = 1, shared secondary = 0.5; ties sorted by name.
  - `custom subject starts at tier 3` (category null, no primaries → only same-group matches).
  - `subject is never its own candidate`.
  - `swapSubjectFor prefers catalogue, falls back to local, null when unknown or groupless`.
- [ ] **Step 2: Run** `flutter test test/catalog/exercise_swap_test.dart` → FAIL (undefined).
- [ ] **Step 3: Implement** both functions. Catalogue equipment ids are lowercase ids (`bodyweight` always available, as `catalog_filter.dart`'s `_alwaysAvailable`). Retired = `CatalogExercise.retired`.
- [ ] **Step 4: Run** the test → PASS.
- [ ] **Step 5: Commit** `feat(train): rank close exercise swaps (#122)`.

### Task 2: Model fields, preference entity, migration

**Files:**
- Modify: `lib/features/workouts/data/workout_entities.dart` (`WorkoutExerciseEntity`: `String? swappedFromDefinitionUuid; String? planExerciseUuid;` both doc-commented "Local only: never part of the cloud payload, export or restore.")
- Create: `lib/features/train/data/training_preference_entities.dart` — `@Entity() class TrainingPreferenceEntity { @Id() int id = 0; List<String> equipment; }` (one row)
- Modify: `lib/features/workouts/domain/workout_models.dart` (`WorkoutExerciseRecord` gains the two nullable fields) and the record↔entity mapping in `lib/features/workouts/data/objectbox_workout_repository.dart`
- Modify: `lib/features/workouts/data/objectbox_live_workout_engine.dart:211-226` — `startWorkout` from a plan sets `planExerciseUuid: row.uuid`; `startTemplateWorkout` leaves it null.
- Create fixture first: copy the current `lib/objectbox.g.dart` to `test/workouts/fixtures/objectbox_pre_swap.g.dart` (same way the other `objectbox_pre_*.g.dart` fixtures were made) **before** regenerating.
- Regenerate: `dart run build_runner build --delete-conflicting-outputs`
- Test: `test/workouts/objectbox_swap_migration_test.dart`, additions to `test/workouts/objectbox_live_workout_engine_test.dart` and `test/workouts/objectbox_workout_outbox_test.dart`

**Interfaces:**
- Produces: `WorkoutExerciseRecord.swappedFromDefinitionUuid`, `WorkoutExerciseRecord.planExerciseUuid` (both `String?`), `TrainingPreferenceEntity`.

- [ ] **Step 1: Failing tests:**
  - `pre-swap database upgrades with null swap fields` (pattern of `objectbox_exercise_rest_migration_test.dart`): old row reads both fields null; writing them round-trips; `TrainingPreferenceEntity` box is empty and writable.
  - `program day start records plan row uuids`: after `startWorkout` with a plan of two rows, each session exercise's `planExerciseUuid` equals its row's uuid; template start → null.
  - `outbox payload ignores swap fields`: a completed session whose exercise has both fields set produces a payload byte-identical to the same session without them (compare JSON maps; assert no key contains `swap` or `plan_exercise`).
- [ ] **Step 2: Run** those three files → FAIL.
- [ ] **Step 3: Implement** fields, mapping, engine change, regenerate codegen.
- [ ] **Step 4: Run** them, then `flutter test test/workouts` → PASS.
- [ ] **Step 5: Commit** `feat(workouts): local swap fields and training preference store (#122)` including `objectbox.g.dart`, `objectbox-model.json`, the fixture.

### Task 3: "My equipment" preference repository

**Files:**
- Create: `lib/features/train/data/training_preferences.dart`
- Test: `test/train/training_preferences_test.dart`

**Interfaces:**
- Produces:
  ```dart
  abstract interface class TrainingPreferences { Set<String> equipment(); void setEquipment(Set<String> ids); }
  class ObjectBoxTrainingPreferences implements TrainingPreferences { ObjectBoxTrainingPreferences(Store store); }
  final trainingPreferencesProvider = Provider<TrainingPreferences>(...); // from the account-bound store provider used by trainLibraryProvider
  ```
- Ids are stored sorted and de-duplicated; `bodyweight` is never stored.

- [ ] **Step 1: Failing tests:** `empty by default`, `set then read`, `survives store reopen`, `bodyweight is dropped`, `two account stores do not share equipment` (two temp dirs).
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** (single row, `put` replaces). **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(train): remember my equipment per account (#122)`.

### Task 4: Atomic `swapExercise` repository operation

**Files:**
- Modify: `lib/features/workouts/domain/workout_repository.dart`, `lib/features/workouts/data/objectbox_workout_repository.dart`
- Test: `test/workouts/objectbox_workout_repository_test.dart` (new `group('swapExercise')`)

**Interfaces:**
- Produces:
  ```dart
  /// Replaces [oldExerciseUuid] with [replacement] in one transaction (see spec §4 and Clarifications).
  /// The repository sets the replacement's swappedFromDefinitionUuid (old.swappedFrom ?? old.definitionUuid,
  /// or null when that equals replacement.definitionUuid) and planExerciseUuid (copied from old);
  /// values the caller passes in those two fields are ignored.
  void swapExercise({required String sessionUuid, required String oldExerciseUuid,
      required WorkoutExerciseRecord replacement, required int expectedRevision});
  ```
- Behaviour: no completed set on old → old exercise deleted, replacement takes old position and all old sets (uuids kept, `exerciseUuid` changed). Some completed → replacement at old position + 1, later exercises +1, non-completed sets move to replacement renumbered from 0 in their order, old keeps completed sets renumbered from 0. `restSeconds` copied from old when replacement's is null. Session revision +1; checkpoint `selectedExerciseUuid` → replacement when it was old; `selectedSetUuid` kept when that set moved, else null; rest deadline untouched. Exact retry (replacement uuid already exists in this session with same `definitionUuid`) → return, no write. Stale revision otherwise → `WorkoutRevisionConflict`. Not in progress/paused, unknown old exercise, or replacement uuid used elsewhere → `StateError`.

- [ ] **Step 1: Failing tests:** `replaces an exercise with no completed sets`, `inserts after when sets are completed and moves planned sets`, `shifts later positions and keeps them contiguous`, `chain keeps the original and swap-back clears it`, `copies planExerciseUuid and rest`, `exact retry does not write` (revision unchanged), `stale revision throws`, `finished session throws`, `keeps the rest deadline and repoints the selected exercise`, `swap survives store reopen` (close and reopen the store from the same dir).
- [ ] **Step 2: Run** `flutter test test/workouts/objectbox_workout_repository_test.dart --plain-name swapExercise` → FAIL.
- [ ] **Step 3: Implement** in one `runInTransaction(TxMode.write, ...)`, following `addExercise`/`saveSet` validation style.
- [ ] **Step 4: Run** → PASS; then `flutter test test/workouts` → PASS.
- [ ] **Step 5: Commit** `feat(workouts): atomic exercise swap in a live workout (#122)`.

### Task 5: Actions and program-swap domain

**Files:**
- Modify: `lib/features/train/active_workout_state.dart` (`WorkoutActions` + `RepositoryWorkoutActions`)
- Create: `lib/features/train/program_swaps.dart`
- Test: `test/train/program_swaps_test.dart`, `test/train/swap_actions_test.dart`, `test/watch/phone_live_session_swap_test.dart` (copy the harness of the closest existing `test/watch/phone_live_session*_test.dart`)

**Interfaces:**
- Consumes: Task 1 `swapSubjectFor`, Task 4 `swapExercise`.
- Produces:
  ```dart
  // WorkoutActions
  void swapExercise(WorkoutSessionRecord session, WorkoutExerciseRecord current, CatalogExercise choice, int release);
  // program_swaps.dart
  class ProgramSwap { final String planExerciseUuid; final String fromName; final String toName; final String toDefinitionUuid; }
  /// Swaps that can still update [plan]: for each planExerciseUuid, the highest-position exercise carrying it,
  /// with swappedFromDefinitionUuid != null, whose row still exists in plan.exercises and still uses swappedFromDefinitionUuid.
  List<ProgramSwap> programSwapsFor(WorkoutSessionRecord session, WorkoutPlanRecord? plan);
  /// Returns the number of rows changed; 0 when nothing applied. Goes through library.savePlan with expectedUpdatedAtMs = plan.updatedAtMs.
  int applyProgramSwaps(WorkoutLibraryRepository library, WorkoutPlanRecord plan, List<ProgramSwap> swaps);
  ```
- `swapExercise` action: throws `StateError` unless the session is a strength session in progress/paused and `choice.mode` equals the current subject's mode; materializes the choice (`materializeCatalogExercise`, as `startTemplate` does), then calls the repository with a new uuid and the definition's snapshots.
- `programSwapsFor` returns empty when `plan == null`, `plan.programUuid == null` or `plan.archivedAtMs != null`.

- [ ] **Step 1: Failing tests:** `programSwapsFor`: none for template/quick session; lists one swap; latest in chain wins ("A → C"); row gone or row changed → skipped; archived workout → empty. `applyProgramSwaps`: changes only the row's `exerciseUuid`, keeps sets/reps/duration/rest/notes and row uuid, enqueues the program outbox (assert via the library repo test harness used in `objectbox_workout_library_repository_test.dart`); stale `updatedAtMs` → returns 0, nothing changed. Actions: mode mismatch throws; activity session throws. Watch: phone-owned session followed by a fake link; after a swap that moves a planned set, a `log_set` command for that set is applied; after a replace that removes nothing, then a command for a set uuid that no longer exists → `rejectedCommands` contains it; next `session_state` lists the new exercise in position order.
- [ ] **Step 2: Run** the three files → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(train): swap actions and program swap updates (#122)`.

### Task 6: Swap sheet

**Files:**
- Create: `lib/features/train/swap_exercise_sheet.dart`
- Test: `test/train/swap_exercise_sheet_test.dart`

**Interfaces:**
- Consumes: Tasks 1 and 3.
- Produces:
  ```dart
  /// Shows the sheet; returns the chosen catalogue exercise or null.
  Future<CatalogExercise?> showSwapExerciseSheet(BuildContext context, WidgetRef ref,
      {required String exerciseName, required SwapSubject subject, required Set<String> excludeIds});
  /// Small entry widget: an IconButton (Icons.swap_horiz, tooltip 'Swap <name>') that is hidden when [subject] is null.
  class SwapExerciseButton extends StatelessWidget { const SwapExerciseButton({required this.exerciseName, required this.subject, required this.onPressed}); }
  ```
- Copy: title `Swap <exerciseName>`; chip group label `Equipment I have`, note `Bodyweight always counts.`; button `Show more`; empty state `No close match with this equipment.` with `Pick any exercise` (opens the existing `showExercisePicker` and returns its choice only if it is a catalogue exercise with the same mode; otherwise shows `Pick an exercise logged the same way.`).
- Chips: equipment ids from `equipmentFilterOptions` over the catalogue; changing a chip re-ranks immediately and calls `TrainingPreferences.setEquipment`.

- [ ] **Step 1: Failing widget tests:** `shows 5 then 10 after Show more`, `chip change re-ranks and is remembered` (reopen sheet → chip still selected), `empty state offers Pick any exercise`, `returns the tapped candidate`, `button hidden when subject is null`, `no overflow at text scale 2.0 on a 320x640 window`, light and dark render.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement** with kit widgets only. **Step 4: Run** → PASS, plus `flutter test test/design_kit_guard_test.dart test/plan_wording_guard_test.dart`.
- [ ] **Step 5: Commit** `feat(train): swap exercise sheet (#122)`.

### Task 7: Live workout entry point and Finish sheet

**Files:**
- Modify: `lib/features/train/active_workout_page.dart` (`_ExerciseCard` header row next to the `NsTag`; `_confirmEnd`)
- Create: `lib/features/train/finish_swaps_sheet.dart`
- Test: `test/train/active_workout_swap_test.dart`

**Interfaces:**
- Consumes: Tasks 5 and 6.
- Produces: `Future<bool?> showFinishWithSwapsSheet(BuildContext context, {required String workoutName, required List<ProgramSwap> swaps})` → null = keep training, false = just today, true = update.
- Flow: `_confirmEnd` (finish, not discard): compute `programSwapsFor(workout, library.getPlan(workout.planUuid))`. Empty → existing `showNsConfirm`, unchanged. Non-empty → the sheet (copy: title `Finish workout?`, line `You swapped <n> exercise(s):`, rows `<from> → <to>`, choices `Just today` (default) and `Update <workoutName>`, buttons `Finish workout` / `Keep training`). Finish commits exactly as now; only after a successful commit and choice == true call `applyProgramSwaps`; if it returns 0 or throws, show kit snackbar `Your workout is saved. The program was not changed.`; then leave as now.
- Swap button on each strength exercise card when the session is editable; `excludeIds` = all `definitionUuid`s in the session.

- [ ] **Step 1: Failing widget tests:** `swap replaces an untouched exercise`, `swap after a logged set adds the new exercise after it`, `no swap button on an activity`, `finish without swaps shows the usual confirm`, `finish with swaps defaults to Just today and leaves the program unchanged`, `Update changes the program workout`, `update failure keeps the workout and shows the snackbar` (save the program workout again after the sheet opens so `expectedUpdatedAtMs` is stale, or use a library fake whose `savePlan` throws), `finish sheet fits at text scale 2.0`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS and `flutter test test/train/active_workout_widget_test.dart`.
- [ ] **Step 5: Commit** `feat(train): swap in the live workout and keep swaps at Finish (#122)`.

### Task 8: Workout editor entry point

**Files:**
- Modify: `lib/features/train/plan_editor_page.dart` (row action `Wrap` near `Targets`/`Remove`, lines ~617-645)
- Test: `test/train/plan_builder_widget_test.dart` (new group `swap`)

**Interfaces:**
- Consumes: Task 6 (`SwapExerciseButton`, `showSwapExerciseSheet`), Task 1 (`swapSubjectFor`), `materializeCatalogExercise`.
- Picking replaces `items[i].exerciseUuid` with the materialized definition uuid and keeps `uuid`, `targetSets`, reps, duration, rest and notes. `excludeIds` = the draft's `exerciseUuid`s.

- [ ] **Step 1: Failing tests:** `swap keeps targets and row position`, `swapped row saves through savePlan`, `excludes exercises already in the workout`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat(train): swap an exercise in the workout editor (#122)`.

### Task 9: Docs and full verification

**Files:**
- Modify: `docs/ROADMAP.md`, `docs/RELEASE.md` (device checks: swap live, swap with watch following, Finish update, process death mid-workout), `CLAUDE.md` project-state bullet ("Exercise swap (#122): implemented in source, not released or device-verified"), `docs/OBJECTBOX.md` if it lists entities.

- [ ] **Step 1:** Write the doc changes.
- [ ] **Step 2: Run** `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`, and from repo root `python3 -m unittest discover -s tool -p 'test_*.py'` → all PASS. Record counts.
- [ ] **Step 3: Commit** `docs: exercise swap status and device checks (#122)`.
