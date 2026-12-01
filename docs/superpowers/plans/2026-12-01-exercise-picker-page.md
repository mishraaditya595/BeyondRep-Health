# Exercise picker page Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the "Add exercises" bottom sheet with a full-screen multi-select page that shows about 5 to 6 exercises while the keyboard is up.

**Architecture:** `showExercisesPicker` / `showExercisePicker` keep their signatures but push a full-screen pageless route on the root navigator (new kit helper). The page uses a slim kit row and a single filter row where equipment is a menu chip. The live workout switches to the multi picker through a new `WorkoutActions.addExercises`.

**Tech Stack:** Flutter 3.47.7, Riverpod, ObjectBox, flutter_test.

**Spec:** `docs/superpowers/specs/2026-12-01-exercise-picker-page-design.md`

## Global Constraints

- All commands run from `apps/mobile/`. Before each commit: `dart format lib test`, `flutter analyze` clean.
- Use the component kit; features never call raw `TextField`, `DropdownButton`, `AlertDialog`, `showDialog`, `showModalBottomSheet`, `ChoiceChip`/`FilterChip`, `SnackBar` (`test/design_kit_guard_test.dart`). New kit widgets live in `lib/core/design/`.
- Copy is exact: top-bar button "Add" (disabled, nothing ticked) / "Add N" (N ticked); equipment chip "Equipment" or the chosen name; action sheet first row "All equipment"; muscle chips All, Chest, Back, Legs, Shoulders, Arms, Core; titles "Add exercises" (workout page and live workout), "Pick any exercise" (swap). No user-visible "plan", weekday-program or "readiness" wording (guard tests).
- No change to search matching, materialising (`_materialize`), stored data, sync or catalogue.
- Light and dark, text scale 2.0, safe areas, tablets (content max width 640 dp, centred).
- Strict TDD: every behaviour change starts with a failing test. Fix code, not guard tests.

## Review Focus

1. Text scale 2.0 with the keyboard up on a 390x844 phone: no overflow, list still scrolls (Task 3 test).
2. Back with ticks: returns nothing and copies nothing (Task 3 test).
3. Ticks survive search and filter changes, including ticking an exercise, filtering it out, then pressing Add (Task 3 test).
4. Live workout: adding 3 at once gives distinct, increasing positions after existing exercises (Task 4 test).
5. Equipment chosen, then the list changes so that equipment no longer exists: chip falls back to "Equipment" and filter to all (Task 2 test).

---

### Task 1: Kit pieces: full page route, slim row, menu chip

**Files:**
- Modify: `lib/core/design/dialogs.dart` (add `pushNsFullPage`)
- Modify: `lib/core/design/page_header.dart` (add `NsListRow` after `NsListCard`)
- Modify: `lib/core/design/inputs.dart` (add `NsMenuChip` after `NsChip`)
- Test: `test/core/design/ns_full_page_test.dart`, `test/core/design/ns_list_row_test.dart`, `test/core/design/ns_menu_chip_test.dart`

**Interfaces:**
- Produces:
  - `Future<T?> pushNsFullPage<T>(BuildContext context, {required WidgetBuilder builder})`: `Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<T>(fullscreenDialog: true, builder: builder))`.
  - `NsListRow({required IconData icon, required String title, required String subtitle, Widget? trailing, VoidCallback? onTap, Key? key})`: InkWell row, 32x32 rounded (10) forest-soft glyph box with 18 icon, title `titleSmall` w800, subtitle `bodySmall` muted (omitted when empty), trailing, `minHeight` 56 via `ConstrainedBox`, padding h16 v8, bottom divider in `colorScheme.outline` at 0.5 alpha. No fixed height.
  - `NsMenuChip({required String label, required bool active, required VoidCallback onPressed, Key? key})`: theme-styled `ActionChip`-like pill showing `label` and a trailing `Icons.expand_more` (16); `active` uses the selected chip colours so a chosen equipment looks like a selected chip. Semantics: button, label = `label`.

- [ ] **Step 1: Write failing tests**
  - `pushNsFullPage covers the tab shell and returns the popped value`: inside a nested `Navigator` under a root `MaterialApp`, push a page that pops `'x'`; expect result `'x'` and that the pushed page's route `isFirst == false` on the root navigator (`Navigator.of(ctx, rootNavigator: true)` contains it).
  - `NsListRow shows title, subtitle and trailing, taps, and is at least 56 tall`: `tester.getSize(find.byType(NsListRow)).height >= 56`; tap calls `onTap`.
  - `NsListRow grows with text scale 2 without overflow` (light and dark): long title, width 320, `tester.takeException()` is null.
  - `NsMenuChip shows label with an expand icon and calls onPressed`; `active` true vs false render different background colours.
- [ ] **Step 2: Run** `flutter test test/core/design/ns_full_page_test.dart test/core/design/ns_list_row_test.dart test/core/design/ns_menu_chip_test.dart` → FAIL (undefined names).
- [ ] **Step 3: Implement** the three kit pieces with the signatures above.
- [ ] **Step 4: Run** the same tests plus `flutter test test/design_kit_guard_test.dart test/calm_ui_guard_test.dart` → PASS.
- [ ] **Step 5: Commit** `feat(design): full page route, slim list row and menu chip`.

### Task 2: One filter row with an equipment menu chip

**Files:**
- Modify: `lib/features/train/exercise_filter_bar.dart`
- Test: `test/train/exercise_filter_bar_test.dart` (new); update `test/train/exercise_catalog_page_test.dart:306` and `test/train/exercise_picker_sheet_test.dart:401` (they tap `NsDropdown<String>`; tap `find.widgetWithText(NsMenuChip, 'Equipment')` then the name in the action sheet).

**Interfaces:**
- Consumes: `NsMenuChip` (Task 1), `showNsActionSheet` / `NsAction` (existing, `core/design/dialogs.dart`).
- Produces: `ExerciseFilterBar` keeps its constructor. Layout is now a single horizontal `SingleChildScrollView` row: `NsMenuChip` first, then `NsChip` All and `exerciseGroups`. The chip label is `equipment` when `equipmentChoices.contains(equipment)`, else `'Equipment'`; `active` is the same condition. Tapping opens `showNsActionSheet<String>` with `NsAction(value: '', label: 'All equipment')` then one per choice; a non-null result calls `onEquipment(value.isEmpty ? null : value)`.

- [ ] **Step 1: Write failing tests** in `exercise_filter_bar_test.dart`:
  - `equipment is a chip in the muscle row`: no `NsDropdown` found; `NsMenuChip` and `NsChip 'Chest'` have the same `getCenter().dy`.
  - `choosing equipment from the sheet reports it, All equipment clears it`: tap chip, tap `'Dumbbell'` → `onEquipment('Dumbbell')`; rebuild with it, chip reads `'Dumbbell'`; tap chip, `'All equipment'` → `onEquipment(null)`.
  - `an equipment no longer offered shows as Equipment`: `equipment: 'Kettlebell'`, `equipmentChoices: ['Dumbbell']` → chip label `'Equipment'`.
  - `dismissing the sheet changes nothing`: tap chip, tap outside → `onEquipment` not called.
- [ ] **Step 2: Run** `flutter test test/train/exercise_filter_bar_test.dart` → FAIL.
- [ ] **Step 3: Implement** the new layout in `ExerciseFilterBar`.
- [ ] **Step 4: Run** `flutter test test/train/exercise_filter_bar_test.dart test/train/exercise_catalog_page_test.dart test/train/exercise_picker_sheet_test.dart test/train/training_library_wide_test.dart` after updating the two dropdown taps → PASS.
- [ ] **Step 5: Commit** `feat(train): equipment filter becomes a chip in the muscle row`.

### Task 3: Full-screen picker page

**Files:**
- Modify: `lib/features/train/exercise_picker_sheet.dart` (body becomes a page; keep the file name and both public functions)
- Test: `test/train/exercise_picker_sheet_test.dart`

**Interfaces:**
- Consumes: `pushNsFullPage`, `NsListRow`, `NsBackButton` (existing), `ExerciseFilterBar` (Task 2).
- Produces: unchanged `showExercisePicker(context, ref, {required String title}) -> Future<ExerciseRecord?>` and `showExercisesPicker(...) -> Future<List<ExerciseRecord>>` (empty on back).

Page structure: `Scaffold` with `AppBar(leading: NsBackButton(), leadingWidth: 64, title: Text(title))`; multi mode adds an `actions` `FilledButton` ("Add" disabled / "Add N", pops `List.of(selected)`) with 16 right padding. Body: `SafeArea(top: false)` → `Center` → `ConstrainedBox(maxWidth: 640)` → `Column`: search `NsTextField` (padding 16,4,16,4), `ExerciseFilterBar` (padding 16,4,16,4; the filter bar's own horizontal scroll), `Expanded` `ListView.builder` of `NsListRow` with `keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag`. Trailing: multi `Icons.check_circle` / `Icons.radio_button_unchecked` (selected uses `colorScheme.primary`), single `Icons.add_circle_outline`. Remove the bottom Add bar. Keep notes (catalogue unavailable + Retry, "No matching exercises.") and loading/error states. `Scaffold.resizeToAvoidBottomInset` stays true.

- [ ] **Step 1: Update and add failing tests** (helper `open` unchanged; replace dismiss by `tapAt(10,10)` with `tester.tap(find.byType(NsBackButton))`):
  - existing `multi-select returns the ticked exercises in tick order`: the Add button is now in the app bar; add `expect(find.descendant(of: find.byType(AppBar), matching: find.widgetWithText(FilledButton, 'Add 2')), findsOneWidget)`.
  - `the picker is a full page over the tabs`: `find.byType(BottomSheet)` findsNothing; `find.byType(NsListRow)` findsWidgets; `find.byType(NsListCard)` findsNothing.
  - `shows at least 5 exercises with the keyboard up` (Review Focus 1 baseline): size 390x844, `tester.view.viewInsets = const FakeViewPadding(bottom: 336)`, `many()` catalogue; count `NsListRow`s whose rect lies fully inside the visible area above `844 - 336` → `>= 5`.
  - `text scale 2 with the keyboard up has no overflow and scrolls` (light, dark): as above with `textScale: 2`; no exception; drag `listScrollable` by -400; no exception.
  - `back with ticks returns nothing and copies nothing` (multi).
  - `a ticked exercise stays ticked when filtered out and is still added`: tick 'Hip thrust', search 'squat', tick 'Back squat', tap 'Add 2' → both returned in tick order.
  - `single mode has no Add button and a tap returns the exercise`: `find.widgetWithText(FilledButton, 'Add')` findsNothing.
  - `content is at most 640 wide on a tablet`: size 1280x900, `tester.getSize(find.byType(NsTextField)).width <= 640`.
- [ ] **Step 2: Run** `flutter test test/train/exercise_picker_sheet_test.dart` → new tests FAIL.
- [ ] **Step 3: Implement** the page as described; `showExercisePicker` / `showExercisesPicker` call `pushNsFullPage` instead of `showNsSheet`.
- [ ] **Step 4: Run** `flutter test test/train/exercise_picker_sheet_test.dart test/train/workout_edit_page_test.dart test/train/program_edit_page_test.dart test/train/swap_exercise_sheet_test.dart test/train/active_workout_swap_test.dart` → PASS (fix callers' tests only where they dismissed by tapping outside).
- [ ] **Step 5: Commit** `feat(train): exercise picker becomes a full page with slim rows`.

### Task 4: Live workout adds several exercises at once, and release notes

**Files:**
- Modify: `lib/features/train/active_workout_state.dart` (`WorkoutActions.addExercises`; `addExercise` delegates to it)
- Modify: `lib/features/train/active_workout_page.dart:251-270` (`_chooseExercise` uses `showExercisesPicker(title: 'Add exercises')` and `a.addExercises(workout, picked)`; empty list returns)
- Modify: `docs/RELEASE.md` (device checks), `docs/ROADMAP.md` (one line under the training UX section, "implemented in source")
- Test: `test/train/add_exercises_actions_test.dart` (new, set up like `test/train/swap_actions_test.dart`), `test/train/active_workout_widget_test.dart`, `test/train/active_workout_layout_test.dart`

**Interfaces:**
- Produces: `void addExercises(WorkoutSessionRecord session, List<ExerciseRecord> definitions)` on `WorkoutActions`. Validates every definition (not archived, still in the library) and the session status before writing anything; then calls `repository.addExercise` per definition with `position = base + i`, where `base` is max existing position + 1 (0 when empty). Throws `StateError` like `addExercise`. Test fakes that `implements WorkoutActions` (`test/train/readiness_start_note_test.dart`, `test/train/train_plan_fit_test.dart`, `test/today/today_page_test.dart`, `test/today/today_program_test_support.dart`, `test/today/today_program_card_test.dart`) get the new method only if they lack `noSuchMethod`.

- [ ] **Step 1: Write failing tests**
  - Actions: `addExercises gives distinct increasing positions after existing ones` (session with positions 0 and 3 → new 4, 5, 6 in the given order).
  - Actions: `addExercises writes nothing when one exercise is archived`.
  - Widget (update the 7 `active_workout_widget_test.dart` flows and `active_workout_layout_test.dart:403`): after tapping 'Add exercise', tap the row, then tap `find.widgetWithText(FilledButton, 'Add 1')`. New: `live workout adds two exercises in tick order` → two `WorkoutExerciseEntity` rows, names in tick order.
- [ ] **Step 2: Run** `flutter test test/train/active_workout_widget_test.dart test/train/active_workout_layout_test.dart` and the actions test → FAIL.
- [ ] **Step 3: Implement** `addExercises` and the page change. The page's entry button keeps its text "Add exercise".
- [ ] **Step 4: Run** the same tests → PASS. Then the full gate: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`, and from the repo root `python3 -m unittest discover -s tool -p 'test_*.py'`.
- [ ] **Step 5: Docs**: `docs/RELEASE.md` section "Exercise picker page" with device checks: iPhone, keyboard up, at least 5 exercises visible; tick 3, Add 3 adds in order (workout page and live workout); back discards; equipment chip; Swap "Pick any exercise" single tap; Android back gesture leaves without adding; tablet width; dark mode.
- [ ] **Step 6: Commit** `feat(train): live workout adds several exercises at once`.
