# Edit program redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the one-screen program builder with a short program page (one row per workout) and a page per workout, with one exercise sheet instead of a ⋯ on every row.

**Architecture:** UI only. Both pages reuse the immutable `ProgramBuilderDraft` (`program_builder_state.dart`) and write through the existing `ProgramRepository.saveRoutine` (one ObjectBox transaction plus one program outbox entry per save). The program page saves each change straight away; the workout page edits a draft of the whole program and saves it with Save.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router, ObjectBox (tests use a temp `Store`), the kit in `lib/core/design/`.

**Spec:** `docs/superpowers/specs/2026-12-01-edit-program-redesign-design.md`

## Global Constraints

- All commands run from `apps/mobile/`. Each task ends green on: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, and the task's tests. Run the whole `flutter test` once in the last task.
- No change to ObjectBox entities, `objectbox-model.json`, `saveRoutine`, the program outbox, payloads, `supabase/`, `contracts/` or watch code.
- Kit only: no raw `TextField`, `AlertDialog`, `showDialog`, `showModalBottomSheet`, `SnackBar` in features (`test/design_kit_guard_test.dart`). Use `NsTextField`, `NsDialog`/`showNsDialog`, `showNsSheet`, `showNsActionSheet`, `showNsConfirm`, `showNsMessage`, `NsMoreButton`, `NsStepper`, `NsBackButton`.
- Calm rules (`test/calm_ui_guard_test.dart`): neutral text buttons, lime/filled only for the one primary action (Save on the workout page, Create on the new-program page, Done in the sheet). No uppercase eyebrows.
- No user-visible "plan" (`test/plan_wording_guard_test.dart`) and the routine wording rules (`test/routine_wording_guard_test.dart`).
- Copy (exact): "Add workout", "Empty workout", "Use a ready-made workout", "Up to 30 workouts", "Add exercises", "Add the workouts you want to do, in order.", "Discard changes?", "What you changed has not been saved.", "Keep editing", "Discard", "Rename", "Description", "Make active", "Delete program", "Duplicate", "Remove workout", "Swap", "Remove", "Done", "Note", "New program", "Create", "This workout isn't available.", "This program isn't available.", and the existing save error messages from `program_builder_page.dart` (`_changedText`, `_limitText`, `programTooBigMessage`, "Could not save this program. Nothing was saved.").
- Every page supports 2x text, light and dark, and a tablet width (content max width 900, centred).
- Commit after each task with a conventional message ending with the session's attribution lines.

## Review Focus

1. A workout page opened for a workout that is no longer in the program (removed on another phone, stale Train card) shows "This workout isn't available." and a back button, and writes nothing. (Task 3 test.)
2. A save that hits `ProgramChanged` on the workout page shows the "changed on another phone" message and keeps the draft; on the program page it shows the message and reloads from the store. (Tasks 3 and 4 tests.)
3. A new, untouched workout (no exercises, default name) leaves without asking and creates nothing. (Task 3 test.)
4. Back after a successful Save, Duplicate or Remove never shows "Discard changes?". (Task 3 test.)
5. Both pages and the sheet at 2x text on a 390 dp wide screen raise no overflow errors. (Tasks 2, 3, 4 tests.)

---

### Task 1: Set wording and tab bar clearance

**Files:**
- Modify: `lib/features/train/row_targets_sheet.dart` (`rowTargetsLabel`)
- Modify: `lib/core/design/layout.dart`
- Modify: `lib/features/train/train_page.dart`, `programs_page.dart`, `workout_templates_page.dart`, `program_detail_page.dart`, `template_detail_page.dart` (replace `28 + MediaQuery.paddingOf(context).bottom` with the helper)
- Test: `test/train/row_targets_label_test.dart` (new), `test/core/design/layout_test.dart` (create or extend the existing layout test file if one exists)

**Interfaces:**
- Produces: `String rowTargetsLabel(PlanExerciseRecord row)` (same signature, new wording); `double navClearedBottomPadding(BuildContext context)` in `layout.dart`.

- [ ] **Step 1: Write failing tests**

```dart
// row_targets_label_test.dart
expect(rowTargetsLabel(row(sets: 1)), '1 set');
expect(rowTargetsLabel(row(sets: 1, rest: 120)), '1 set · rest 2:00');
expect(rowTargetsLabel(row(sets: 3, min: 8, max: 12, rest: 100)), '3 sets × 8–12 reps · rest 1:40');
expect(rowTargetsLabel(row(sets: 3, min: 10, max: 10)), '3 sets × 10 reps');
expect(rowTargetsLabel(row(sets: 1, min: 1, max: 1)), '1 set × 1 rep');
expect(rowTargetsLabel(row(sets: 4, min: 8)), '4 sets × 8 reps');
expect(rowTargetsLabel(row(sets: 3, seconds: 30)), '3 sets × 30 s');
```

```dart
// layout_test.dart: pump a widget that records navClearedBottomPadding(context)
// width 390, view padding bottom 34  -> 130   (max(34, 12) + 96)
// width 390, view padding bottom 0   -> 108   (max(0, 12) + 96)
// width 700 (rail layout), bottom 20 -> 48    (28 + 20)
```

- [ ] **Step 2: Run** `flutter test test/train/row_targets_label_test.dart test/core/design/layout_test.dart` — expect FAIL (old wording, helper missing).

- [ ] **Step 3: Implement**
  - `rowTargetsLabel`: "set"/"sets" by count; "rep"/"reps" by the larger rep bound; timed stays "× N s"; rest suffix unchanged.
  - `navClearedBottomPadding`: width from `MediaQuery.sizeOf(context).width`; below 600 (the shell's rail breakpoint in `beyondrep_app.dart`) return `math.max(bottomInset, 12) + 96`, otherwise `28 + bottomInset`, where `bottomInset = MediaQuery.paddingOf(context).bottom`. Doc comment: clears the floating tab bar (`app/floating_nav_bar.dart`: 12 min bottom, 4 top, 6+6 padding, 55 item, border) plus breathing room.
  - Replace the bottom padding in the five Train pages listed above with `navClearedBottomPadding(context)`.

- [ ] **Step 4: Run** the two tests, then `flutter test test/train test/design` and fix any expectation that used the old wording ("3 × 8–12 · rest 1:30" in `program_builder_page_test.dart` and others found with `grep -rn "× 8–12" test`). Only rewrite strings that come from `rowTargetsLabel`; leave history and logger strings alone. Expected: PASS.

- [ ] **Step 5: Commit** `fix(train): say "1 set" and keep the last rows clear of the tab bar`

---

### Task 2: Exercise sheet

**Files:**
- Create: `lib/features/train/exercise_sheet.dart`
- Modify: `lib/features/train/row_targets_sheet.dart` (move the stepper body into the new sheet; keep `rowTargetsLabel`, `restClock` and the `RowTargets` record type here; delete `showRowTargetsSheet` and `_RowTargetsBody`)
- Move/rename test: `test/train/row_targets_sheet_test.dart` → `test/train/exercise_sheet_test.dart` (keep its four cases, now through `showExerciseSheet`)

**Interfaces:**
- Consumes: `RowTargets` record `({int sets, int? repsMin, int? repsMax, int? durationSeconds, int? restSeconds})`.
- Produces:

```dart
sealed class ExerciseSheetResult {}
final class ExerciseEdited extends ExerciseSheetResult {
  ExerciseEdited(this.targets, this.note);
  final RowTargets targets;
  final String note; // trimmed
}
final class ExerciseSwapRequested extends ExerciseSheetResult {}
final class ExerciseRemoveRequested extends ExerciseSheetResult {}

Future<ExerciseSheetResult?> showExerciseSheet(
  BuildContext context, {
  required String exerciseName,
  required PlanExerciseRecord row,
  required bool timed,
  required bool canSwap,
});
```

- [ ] **Step 1: Write failing tests** in `exercise_sheet_test.dart` (port the existing four `row_targets_sheet_test.dart` cases, tapping "Done" instead of "Apply"), plus:
  - `Done returns edited targets and the trimmed note`: change Sets to 4, type " Slow eccentric " in the field labelled "Note", tap Done → `ExerciseEdited` with `targets.sets == 4`, `note == 'Slow eccentric'`.
  - `Swap and Remove close the sheet with that request`: tap "Swap" → `ExerciseSwapRequested`; reopen, tap "Remove" → `ExerciseRemoveRequested`.
  - `Swap is hidden when the exercise cannot be swapped`: `canSwap: false` → `find.text('Swap')` finds nothing.
  - `dismissing returns null`.
  - `fits at 2x text on a 390 wide screen` (no exceptions; Done reachable by `scrollUntilVisible`).

- [ ] **Step 2: Run** `flutter test test/train/exercise_sheet_test.dart` — FAIL (file missing).

- [ ] **Step 3: Implement `showExerciseSheet`** with `showNsSheet(heightFactor: 0.85)`: title (exercise name), the same steppers and clamping as the old body, an `NsTextField` labelled "Note" (max 1000, 1–3 lines, initial `row.notes`), a row of two `OutlinedButton`s "Swap" (only when `canSwap`) and "Remove" (destructive colour from the theme's red token), then a full-width `FilledButton` "Done". Bottom padding includes `MediaQuery.paddingOf(context).bottom` and the keyboard inset (`MediaQuery.viewInsetsOf`). Dispose the note controller in the body's `dispose`.

- [ ] **Step 4: Run** the sheet tests and `flutter analyze`. `program_builder_page.dart` still calls `showRowTargetsSheet`: switch its `_editTargets` to `showExerciseSheet` applying only `ExerciseEdited` (temporary; the page is deleted in Task 4). Run `flutter test test/train/program_builder_page_test.dart`, updating "Apply" → "Done". Expected: PASS.

- [ ] **Step 5: Commit** `feat(train): one exercise sheet for targets, note, swap and remove`

---

### Task 3: Workout page

**Files:**
- Create: `lib/features/train/program_edit_support.dart`
- Create: `lib/features/train/workout_edit_page.dart`
- Modify: `lib/app/beyondrep_app.dart` (two routes inside the ShellRoute, `new` before `:planUuid`)
- Test: `test/train/workout_edit_page_test.dart` (copy the store/router/pump harness from `test/train/program_builder_page_test.dart`)

**Interfaces:**
- Consumes: `ProgramBuilderDraft`, `BuilderWorkout` (`program_builder_state.dart`); `showExerciseSheet` (Task 2); `showExercisesPicker` (`exercise_picker_sheet.dart`); `showSwapExerciseSheet`, `swapSubjectFor`; `ProgramRepository.saveRoutine`; `invalidatePrograms`.
- Produces (in `program_edit_support.dart`):

```dart
/// The stored program as a clean draft, or null when it is missing or archived.
({TrainingProgramRecord program, ProgramBuilderDraft draft})? loadProgramDraft(
  WidgetRef ref, String programUuid, UuidFactory ids);

/// Saves the whole draft with saveRoutine (isNew: false, expectedUpdatedAtMs)
/// and calls invalidatePrograms. Returns null on success, else the message to
/// show: _changedText for ProgramChanged, _limitText for ProgramWorkoutLimit,
/// programTooBigMessage for ProgramTooLargeToBackUp, and
/// 'Could not save this program. Nothing was saved.' for anything else.
String? saveProgramDraft(WidgetRef ref, {
  required String programUuid,
  required ProgramBuilderDraft draft,
  required int expectedUpdatedAtMs,
});

/// Exercise definitions by uuid, archived included.
Map<String, ExerciseRecord> loadExerciseDefinitions(WidgetRef ref);
```
  (Move `_changedText`, `_limitText` here as public consts `programChangedText`, `programLimitText`.)
- Produces: `WorkoutEditPage({required String programUuid, String? planUuid})` (null `planUuid` = new workout); routes `/train/programs/:uuid/workouts/new` and `/train/programs/:uuid/workouts/:planUuid`.

**Behaviour** (from the spec):
- Top bar: `NsBackButton`, title = workout name, `NsMoreButton(tooltip: 'Workout options')` → action sheet Rename, Duplicate (disabled at `maxProgramWorkouts`), Remove workout (destructive), then a `FilledButton` "Save" (disabled while saving).
- Body (`ListView`, max width 900, bottom padding `navClearedBottomPadding`): a card of numbered exercise rows (index circle, name, `rowTargetsLabel`), no trailing widgets; tap → `showExerciseSheet`; `ExerciseEdited` → `setTargets` + `setNote`; `ExerciseSwapRequested` → the swap flow moved from `program_builder_page.dart` `_swap`; `ExerciseRemoveRequested` → `removeExercise`. Rows reorder with `ReorderableListView` long press (`moveExercise`) and expose "Move up"/"Move down" `CustomSemanticsAction`s. Below: an `OutlinedButton.icon` "Add exercises" → picker → `addExercises`.
- New workout: draft = loaded draft + `addWorkout('Workout ${n + 1}')`; it is the last index.
- Save: workout with no rows → `showNsMessage('Add an exercise to <name>, or remove it')`; else `saveProgramDraft`; success → pop; error → message, keep draft.
- Leaving: asks "Discard changes?" only when `draft.isDirty`, except a new workout with no rows and its default name leaves silently. `PopScope` handles system back like `program_builder_page.dart`.
- Duplicate: rows empty → message 'Add an exercise first'; else `saveProgramDraft(draft.duplicateWorkout(i))`, then pop.
- Remove workout: `showNsConfirm(title: 'Remove <name>?', message: 'It leaves <program>. Past workouts stay in your history.', confirmLabel: 'Remove')`; new workout → just pop; else `saveProgramDraft(draft.removeWorkout(i))`, then pop.
- Rename: `NsDialog` with `NsTextField` (max 100), draft only (saved with Save).
- Missing program or a `planUuid` not in it: Scaffold with back button and "This workout isn't available."

- [ ] **Step 1: Write failing tests** (seed a program "Push Pull" with workouts Pull and Legs, as the builder test does):
  - `opens the workout it was given`: pump `/train/programs/<id>/workouts/<Legs id>` → title "Legs", the Legs row label `'3 sets × 8–12 reps · rest 1:30'`, and no "Pull".
  - `rows have no options button`: `find.byType(NsMoreButton)` finds exactly one (the top bar).
  - `the sheet edits sets and Save writes them`: tap the row, Sets + once, Done, Save → stored row `targetSets == 4`; back on the opener.
  - `swap from the sheet replaces the exercise` (as the builder's swap test).
  - `remove from the sheet, then Save` → stored workout has the remaining rows.
  - `add exercises appends them in order`.
  - `long-press drag reorders exercises and Save keeps the order`.
  - `Move up and Move down are offered to a screen reader` on rows.
  - `a new workout saves at the end of the routine`: open `.../workouts/new`, add Lat pulldown, Save → `programPlans` names `['Pull', 'Legs', 'Workout 3']`.
  - `an untouched new workout leaves without asking and saves nothing` (Review Focus 3).
  - `a new workout without exercises cannot be saved` (message shown, nothing stored).
  - `back with changes asks once; Keep editing stays; Discard leaves without saving`.
  - `back after Save does not ask` (Review Focus 4).
  - `duplicate saves a copy after it and returns` → names `['Pull', 'Legs', 'Legs (copy)']` or whatever `duplicateWorkout` names it (assert against `ProgramBuilderDraft.duplicateWorkout` output).
  - `remove workout asks, then removes it from the program`.
  - `a changed program shows the message and keeps the draft` (use the `_StaleProgramRepository` override; Review Focus 2).
  - `a workout not in the program is not available` (Review Focus 1).
  - `works at 2x text and on a tablet width` (Review Focus 5).

- [ ] **Step 2: Run** `flutter test test/train/workout_edit_page_test.dart` — FAIL (page missing).

- [ ] **Step 3: Implement** `program_edit_support.dart`, `WorkoutEditPage` and the routes.

- [ ] **Step 4: Run** the new test file, `test/train/program_builder_page_test.dart`, the guard tests (`test/design_kit_guard_test.dart test/calm_ui_guard_test.dart test/plan_wording_guard_test.dart test/routine_wording_guard_test.dart`) and `flutter analyze`. Expected: PASS.

- [ ] **Step 5: Commit** `feat(train): a page to edit one workout of a program`

---

### Task 4: Program page and new program

**Files:**
- Create: `lib/features/train/program_edit_page.dart`
- Delete: `lib/features/train/program_builder_page.dart`, `test/train/program_builder_page_test.dart` (port the cases listed below first)
- Modify: `lib/app/beyondrep_app.dart` (`/train/programs/new` and `/train/programs/:uuid/edit` build `ProgramEditPage`)
- Modify: `test/train/training_library_wide_test.dart`, `test/train/training_library_harness.dart`, `test/train/program_test_support.dart` (references to `ProgramBuilderPage`)
- Test: `test/train/program_edit_page_test.dart`

**Interfaces:**
- Consumes: Task 3's `loadProgramDraft`, `saveProgramDraft`, `programChangedText`, `programLimitText`; `programRoutineProvider` (for `nextPlanUuid` when the program is active); `showReadyMadeSheet` (`workout_source_sheet.dart`); `programDeletedElsewhereProvider`.
- Produces: `ProgramEditPage({String? programUuid})`.

**Behaviour:**
- `programUuid == null` (New program): AppBar "New program", an `NsTextField` "Name" (hint "e.g. Push Pull Legs", max 100, words capitalisation) and a full-width `FilledButton` "Create". Empty name → `showNsMessage('Give the program a name')`. Create → `saveRoutine(isNew: true, workouts: [])` with a new uuid, `invalidatePrograms`, then `context.pushReplacement('/train/programs/<uuid>/edit')`. Leaving never asks.
- Existing program: AppBar title = program name, one `NsMoreButton(tooltip: 'Program options')` → Rename, Add/Edit description, Make active (only when inactive), Delete program (destructive). No Save button.
- Body (max width 900, bottom padding `navClearedBottomPadding`): empty → muted "Add the workouts you want to do, in order."; else one `Card` with a `ListTile`-style row per workout: name, a "Next" tag when `routine.program.uuid == programUuid && routine.nextPlanUuid == planUuid`, `routineCountLabel(rows.length)` (from `routine_cards.dart`), chevron icon. Tap → `context.push('/train/programs/<id>/workouts/<planUuid>')`, then reload the draft from the store on return. Long-press drag reorders; Move up/Move down `CustomSemanticsAction`s.
- Below: `OutlinedButton.icon` "Add workout" (label "Up to 30 workouts" and disabled when full) → action sheet "Empty workout" (push `.../workouts/new`, reload on return) and "Use a ready-made workout" (the template/saved-workout flow moved from `program_builder_page.dart` `_addReadyMade` and `_timedFixed`, then `saveProgramDraft`).
- Every change (reorder, ready-made, rename, description) is `saveProgramDraft` with the current `program.updatedAtMs`, then reload. Error → `showNsMessage`, then reload. Make active and Delete program keep their current repository calls and messages.
- Missing or archived program: the current unavailable / deleted-elsewhere screen.

- [ ] **Step 1: Write failing tests** in `program_edit_page_test.dart`:
  - `new program: name, Create, lands on the empty program` → stored program "Push Pull Legs", active, zero workouts, empty-state text shown, no "Save".
  - `an empty name blocks Create`.
  - `lists each workout with its exercise count and Next` → "Pull", "Legs", "1 exercise", "Next" once.
  - `no exercise rows or per-workout buttons`: one `NsMoreButton` on the page, no "Lat pulldown" text, no `Icons.edit_outlined`.
  - `tapping a workout opens its page` → `WorkoutEditPage` with title "Legs"; editing there and saving shows the new count back on the program page.
  - `long-press drag reorders and saves straight away` → `programPlans` order changed without any Save tap.
  - `Move up and Move down are offered to a screen reader` (port).
  - `Add workout > Empty workout opens a new workout page`.
  - `a ready-made template becomes a workout and is saved` (port).
  - `Add workout is disabled at 30 workouts` (port).
  - `rename saves straight away and changes the title`.
  - `Make active shows for an inactive program only` (port), `Delete program asks first, then archives` (port).
  - `a changed program shows the message and reloads` (stale repo override on reorder; Review Focus 2).
  - `a program too big to back up says so` (port, on ready-made add).
  - `back never asks`.
  - `works at 2x text and on a tablet width` (port; Review Focus 5), `a missing program is not available` (port).

- [ ] **Step 2: Run** `flutter test test/train/program_edit_page_test.dart` — FAIL.

- [ ] **Step 3: Implement** `ProgramEditPage`, switch the routes, delete `program_builder_page.dart` and its test, fix the other test references.

- [ ] **Step 4: Run** `flutter test test/train` plus the four guard tests and `flutter analyze`. Expected: PASS.

- [ ] **Step 5: Commit** `feat(train): program page lists workouts; each opens its own page`

---

### Task 5: Train opens the workout, docs, full check

**Files:**
- Modify: `lib/features/train/train_page.dart` (`_workoutCard`: `edit()` pushes `/train/programs/<program>/workouts/<card.planUuid>`; the header ⋯ "Edit program" and the empty-routine card stay on the program page)
- Modify: `test/train/train_routine_list_test.dart`
- Modify: `docs/ROADMAP.md`, `docs/RELEASE.md`, `CLAUDE.md` (the stage 4b line names `program_builder_page.dart`: point it at `program_edit_page.dart` and `workout_edit_page.dart`, and add one short "Edit program redesign" status line: implemented in source, not released or device-verified, UI only)

- [ ] **Step 1: Write failing tests** in `train_routine_list_test.dart`: `tapping a workout card opens that workout` and `the card's Edit opens that workout` (router location ends with `/workouts/<planUuid>`); `Edit program opens the program page` (location ends with `/edit`).
- [ ] **Step 2: Run** them — FAIL on the first two.
- [ ] **Step 3: Implement** the route change; add the RELEASE.md device checks: open a workout from Train, edit sets in the sheet and Save, reorder workouts on the program page, add a ready-made workout, new program flow, last row visible above the tab bar on Train and the two new pages, 2x text, dark mode.
- [ ] **Step 4: Run** the full gate: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`. Expected: all pass. Record the counts.
- [ ] **Step 5: Commit** `feat(train): workout cards open their own page; docs`
