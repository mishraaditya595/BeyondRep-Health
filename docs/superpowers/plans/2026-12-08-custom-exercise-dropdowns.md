# Custom exercise dropdowns Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the free-text "Muscle group" and "Equipment" fields of the New/Edit exercise sheet with Primary muscles (required, 1 to 3), Secondary muscles (optional, 0 to 3) and Equipment dropdowns, and store specific muscles on custom exercises.

**Architecture:** A new kit widget `NsMultiSelectField<T>` (field that opens a checklist sheet), the existing `NsDropdown` for equipment, new parameters on `WorkoutLibraryRepository.saveCustomExercise`, and a pure function deriving the coarse group from the first primary muscle. Phone only; no server, watch, ObjectBox model or catalogue change.

**Tech Stack:** Flutter 3.47.7, Riverpod, ObjectBox (existing `ExerciseDefinitionEntity.primaryMuscles`/`secondaryMuscles`).

**Spec:** `docs/superpowers/specs/2026-12-08-custom-exercise-muscles-design.md` (PR 1 only).

## Global Constraints

- Muscles come only from `muscleVocabulary` in `apps/mobile/lib/features/workouts/domain/muscles.dart`, shown with `muscleDisplayName`, in that set's order. Do not add muscles here (PR 2 does).
- Equipment options: the catalogue equipment keys and labels already in `apps/mobile/lib/features/catalog/domain/exercise_choices.dart`; store the label text in `equipment` (same field as today). Plus a first option "None" stored as empty string.
- Group derivation (exact): chest→Chest; lats, traps, lowerBack→Back; quads, hamstrings, glutes, calves→Legs; shoulders→Shoulders; biceps, triceps, forearms→Arms; abs, obliques→Core. (PR 2 adds neck→Back, adductors and hipFlexors→Legs.)
- Kit rule: features never call raw `showModalBottomSheet`, `FilterChip`, etc.; the new widget lives in `apps/mobile/lib/core/design/inputs.dart` (or a new file in `core/design/` exported the same way) and is theme-first. `design_kit_guard_test.dart` and `calm_ui_guard_test.dart` must pass unchanged.
- Light and dark, text scaling to 2.0, screen reader labels ("Primary muscles, 2 selected: Quads, Glutes"), phone and tablet, reduced motion.
- Old custom exercises (free-text group, no muscles) keep working and keep their stored text until edited; editing requires choosing a primary muscle.
- No user-visible "plan"/"readiness" wording (wording guard tests).

## Review Focus

1. **Editing an old custom exercise** with typed group "legs day" and equipment "Smith": sheet opens without crashing, muscles empty, equipment "None" unless the text equals a known label; Save blocked until a primary muscle is chosen. Test in Task 3.
2. **Secondary contains a primary** after the user changes primaries: the overlapping secondary is removed automatically. Test in Task 3.
3. **A fourth selection**: checklist disables unchecked rows at 3. Test in Task 1.
4. **Recovery map** uses the custom exercise's specific muscles for a workout started after saving. Test in Task 2 (snapshot copied on start).
5. **Large text / small phone**: the sheet with keyboard open still shows Save (scrolls). Test in Task 3 at textScaler 2.0.

---

### Task 1: Kit `NsMultiSelectField<T>`

**Files:** Modify `apps/mobile/lib/core/design/inputs.dart`; Test `apps/mobile/test/core/design/ns_multi_select_field_test.dart`

**Interfaces — Produces:**
`NsMultiSelectField<T>({required String label, required List<NsOption<T>> options, required List<T> selected, required ValueChanged<List<T>> onChanged, int maxSelected = 3, Set<T> disabled = const {}, String? errorText})`. Looks like `NsDropdown` (same decoration, `Icons.expand_more`), shows the selected labels comma-joined (or nothing), opens a checklist sheet through the kit's existing sheet helper (or a new kit helper if none fits), with a Done button; returns selections in option order.

- [ ] Step 1: failing widget tests: opens on tap; toggling rows updates `onChanged` in option order; at `maxSelected` unchecked rows are disabled; `disabled` rows can't be chosen; semantics label "<label>, N selected: A, B"; renders in light and dark and at textScaler 2.0 without overflow.
- [ ] Step 2: run, see FAIL. Step 3: implement. Step 4: run the tests plus `test/design_kit_guard_test.dart` and `test/calm_ui_guard_test.dart`, PASS. Step 5: commit `feat(design): multi-select field`.

### Task 2: Repository and group derivation

**Files:** Modify `apps/mobile/lib/features/workouts/domain/workout_library_repository.dart`, `.../data/objectbox_workout_library_repository.dart`, any in-memory/fake implementation of the interface in `lib/` and `test/`; Create `apps/mobile/lib/features/workouts/domain/muscle_groups.dart`; Tests in `apps/mobile/test/workouts/`.

**Interfaces — Produces:**
- `String muscleGroupForMuscle(String muscle)` in `muscle_groups.dart` (table above; throws `ArgumentError` for an unknown name).
- `saveCustomExercise({required String uuid, required String name, required List<String> primaryMuscles, List<String> secondaryMuscles = const [], required String equipment, int? expectedUpdatedAtMs})`. `muscleGroup` is no longer a parameter: it is `muscleGroupForMuscle(primaryMuscles.first)`. Rejects (ArgumentError) empty primary, more than 3 in either list, unknown names, duplicates, overlap (use `validMuscles`). Writes both lists to the entity.

- [ ] Step 1: failing tests: derivation table (every vocabulary muscle), save stores lists and derived group, each rejection case, update keeps optimistic-concurrency behaviour, and starting a workout with the custom exercise snapshots its muscles (find the existing start-workout test helper and assert `primaryMusclesSnapshot`).
- [ ] Step 2: FAIL. Step 3: implement; update all callers. Step 4: `flutter test test/workouts/` PASS. Step 5: commit `feat(workouts): custom exercises store specific muscles`.

### Task 3: The sheet

**Files:** Modify `apps/mobile/lib/features/train/exercise_catalog_page.dart` (`_edit`); Test `apps/mobile/test/train/custom_exercise_sheet_test.dart` (or the existing exercise catalog page test file if one covers `_edit`).

- [ ] Step 1: failing widget tests: fields "Exercise name *", "Primary muscles *", "Secondary muscles", "Equipment"; Save with no primary shows "Pick at least one primary muscle" and does not save; primaries appear disabled in the secondary list; removing overlap automatically; equipment dropdown lists "None" then the catalogue labels; save passes lists and equipment label to the repository; edit of a built exercise preselects stored muscles and equipment; edit of an old free-text exercise (Review Focus 1); textScaler 2.0 with keyboard (Review Focus 5); dark theme renders.
- [ ] Step 2: FAIL. Step 3: implement with `NsMultiSelectField` and `NsDropdown`. Step 4: run the new tests, then the whole suite `flutter test`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`. Step 5: commit `feat(train): muscle and equipment dropdowns for custom exercises`.

### Task 4: Docs and evidence

**Files:** `docs/RELEASE.md` (row "Custom exercise dropdowns": create with muscles, see it on the recovery map after a workout, edit an old custom exercise, light/dark, large text), `docs/ROADMAP.md` one line; screenshots (phone light/dark, tablet) of the sheet saved to `/mnt/project-files/custom-exercise-muscles/` via a golden-style test or the existing screenshot approach used in earlier PRs.

- [ ] Commit `docs: custom exercise dropdowns`; push.
