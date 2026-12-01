# Text input sheet Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace every text-input pop-up with one calm bottom sheet that rides on the keyboard, and hide the character counter until it matters.

**Architecture:** Extend the kit (`inputs.dart`, `dialogs.dart`) first with `NsTextField` counter/clear behaviour, `NsInputSheet`, `showNsInputSheet` and `showNsTextInput`; then move the four feature call sites onto them; then document.

**Tech Stack:** Flutter 3.47.7, flutter_test. Run everything from `apps/mobile/`.

**Spec:** `docs/superpowers/specs/2026-12-01-input-sheet-design.md`

## Global Constraints

- Counter hidden until `maxLength - length <= 20`; then the stock `n/max` counter.
- Icon buttons 48 dp minimum, with tooltips `Clear` and `Close`.
- No raw `showModalBottomSheet`/`TextField` in `lib/features` (`test/design_kit_guard_test.dart`).
- Copy is exact: titles `Start an empty workout`, `Rename workout`, `Rename program`, `Description`, `New exercise`/`Edit exercise`; confirms `Start workout`, `Rename`, `Save`.
- `dart format`, `flutter analyze` clean; calm/wording guard tests stay green.

## Review Focus

- Keyboard open: the sheet's bottom edge sits at the keyboard top, not behind it (test with `MediaQuery` `viewInsets.bottom = 300`).
- Whitespace-only text: confirm disabled (unless `allowEmpty`), and result trimmed.
- Large text scale (2.0) on a small phone (320x568) with keyboard: sheet scrolls instead of overflowing.
- Closing the sheet mid-animation must not throw "used after being disposed" (sheet owns and disposes its controller in `State.dispose`).
- `initialValue` path of `NsTextField` (no controller) also hides the counter.

---

### Task 1: NsTextField counter rule and clear button

**Files:**
- Modify: `apps/mobile/lib/core/design/inputs.dart`
- Test: `apps/mobile/test/core/design/ns_text_field_test.dart` (create)

**Interfaces:**
- Produces: `NsTextField({..., bool clearable = false})`. `clearable` asserts `controller != null`. Counter rule applies to both the `TextField` and `TextFormField` paths via `buildCounter`.

- [ ] **Step 1: Failing tests**
  - `counter hidden while far from the limit`: maxLength 100, text `Push` → `find.text('4/100')` findsNothing.
  - `counter shows within 20 of the limit`: maxLength 100, 85 chars → `find.text('85/100')` findsOneWidget. 79 chars → findsNothing.
  - `initialValue field hides the counter too`: initialValue `Push`, maxLength 100 → no `4/100`.
  - `clear button empties the field`: clearable with controller text `Push` → `find.byTooltip('Clear')` found; tap → `controller.text == ''` and the button is gone.
  - `no clear button when empty`.
- [ ] **Step 2:** `flutter test test/core/design/ns_text_field_test.dart` → FAIL.
- [ ] **Step 3:** Implement. Counter: `buildCounter: (context, {required currentLength, required isFocused, maxLength}) => maxLength == null || maxLength - currentLength > 20 ? null : Text('$currentLength/$maxLength', style: theme.inputDecorationTheme.counterStyle ?? bodySmall muted)` (one private helper used by both paths). Clear: wrap in `ListenableBuilder(listenable: controller)` and set `suffixIcon` to an `IconButton(tooltip: 'Clear', icon: Icon(Icons.cancel), constraints 48x48, onPressed: controller.clear)` only when text is non-empty.
- [ ] **Step 4:** Run the file → PASS. Also `flutter test test/train test/health` → PASS (counter change is app-wide).
- [ ] **Step 5:** Commit `feat(design): quiet NsTextField counter and clear button`.

### Task 2: Input sheet in the kit

**Files:**
- Modify: `apps/mobile/lib/core/design/dialogs.dart`
- Test: `apps/mobile/test/core/design/input_sheet_test.dart` (create)

**Interfaces:**
- Consumes: `NsTextField(clearable:)` from Task 1.
- Produces:
  - `class NsInputSheet extends StatelessWidget { const NsInputSheet({required String title, required List<Widget> children, required String confirmLabel, required VoidCallback? onConfirm, String? error}); }`
  - `Future<T?> showNsInputSheet<T>(BuildContext context, {required WidgetBuilder builder})`
  - `Future<String?> showNsTextInput(BuildContext context, {required String title, required String confirmLabel, String initial = '', String? hint, int? maxLength, bool multiline = false, TextCapitalization capitalization = TextCapitalization.sentences, bool allowEmpty = false})`

- [ ] **Step 1: Failing tests** (harness like `action_sheet_test.dart`: a button that awaits `showNsTextInput` and stores the result + `resolved`).
  - `returns the trimmed text`: initial `Push`, enterText `  Legs  `, tap `Rename` → `'Legs'`.
  - `confirm is disabled for blank text`: enterText `   ` → the `FilledButton` with `Rename` has `onPressed == null`.
  - `allowEmpty lets blank text through`: allowEmpty true, enterText `''`, tap `Save` → `''`.
  - `close returns null`: tap tooltip `Close` → resolved, result null.
  - `done key confirms a single-line field`: `tester.testTextInput.receiveAction(TextInputAction.done)` → result `Push`.
  - `field autofocuses and has no floating label`: `FocusManager.instance.primaryFocus` is the field's focus node (or `tester.testTextInput.isVisible`), and the `TextField` decoration `labelText` is null, `hintText == hint`.
  - `sits on top of the keyboard`: pump with `MediaQuery(data: MediaQueryData(size: Size(390, 844), viewInsets: EdgeInsets.only(bottom: 300)))`; `tester.getBottomLeft(find.widgetWithText(FilledButton, 'Rename')).dy <= 844 - 300`.
  - `large text on a small phone does not overflow`: size 320x568, textScaler 2.0, viewInsets bottom 260 → `tester.takeException()` is null.
  - `NsInputSheet shows its error line`: `error: 'Could not save.'` → text found.
- [ ] **Step 2:** `flutter test test/core/design/input_sheet_test.dart` → FAIL.
- [ ] **Step 3:** Implement.
  - `showNsInputSheet`: `showModalBottomSheet<T>(context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: false, builder: (c) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom), child: builder(c)))`.
  - `NsInputSheet`: `SafeArea(top: false)` → `SingleChildScrollView(padding: EdgeInsets.fromLTRB(20, 16, 20, 16))` → `Column(min, stretch)`: header `Row(Expanded(Text(title, titleLarge w800, letterSpacing -0.5)), IconButton(tooltip: 'Close', Icons.close, 48x48, pops null))`, gap 12, children, optional error text in `colorScheme.error`, gap 16, `FilledButton(onPressed: onConfirm, minimumSize Size.fromHeight(52), child: Text(confirmLabel))`.
  - `showNsTextInput`: `showNsInputSheet<String>` with a private `_TextInputSheet` StatefulWidget that owns a `TextEditingController(text: initial)` (disposed in `dispose`), listens to rebuild the button, and renders `NsInputSheet` with one `NsTextField(controller, hint: hint, autofocus: true, clearable: true, maxLength, minLines/maxLines 3 when multiline else 1, textCapitalization, onSubmitted: multiline ? null : (_) => confirm())`. `confirm()` pops `controller.text.trim()` when allowed.
- [ ] **Step 4:** Run the file → PASS.
- [ ] **Step 5:** Commit `feat(design): input sheet that rides on the keyboard`.

### Task 3: Move the pop-ups onto the sheet

**Files:**
- Modify: `apps/mobile/lib/features/train/quick_workout.dart:13-49`, `workout_edit_page.dart` `_rename`, `program_edit_page.dart` `_askText` and its two callers, `exercise_catalog_page.dart` `_edit`
- Test: `apps/mobile/test/train/program_edit_page_test.dart`, `train_routine_list_test.dart`, `test/today/today_page_test.dart`, plus new cases where noted

**Interfaces:**
- Consumes: `showNsTextInput`, `showNsInputSheet`, `NsInputSheet` from Task 2.

- [ ] **Step 1: Failing tests** (add to the existing test files next to the current cases):
  - program_edit_page_test `rename opens the input sheet`: after Rename, `find.byType(NsInputSheet)` findsOneWidget and `find.byType(AlertDialog)` findsNothing; the existing rename test still saves `Upper Lower`.
  - program_edit_page_test `description can be cleared`: seed a description, open Description, clear via tooltip `Clear`, tap `Save` → repository description `''`.
  - train_routine_list_test `Quick workout asks in the input sheet`: `find.byType(NsInputSheet)` found, field text `Quick workout`, tap `Start workout` starts a workout named `Quick workout` (assert as the existing start tests do).
  - A workout page rename test (in the workout_edit page test file): Rename → NsInputSheet → `Legs` saved after Save.
  - An exercise catalog test: New exercise opens `NsInputSheet` with fields `Exercise name *`, `Muscle group`, `Equipment`; Save with a name adds it; the save-failure path still shows `Could not save. Check the name, duplicates or an older edit.`
- [ ] **Step 2:** Run those files → FAIL.
- [ ] **Step 3:** Implement.
  - quick_workout: `showNsTextInput(context, title: 'Start an empty workout', confirmLabel: 'Start workout', initial: 'Quick workout', hint: 'Workout name', maxLength: 160)`; drop the empty-name message branch.
  - workout_edit `_rename`: `showNsTextInput(title 'Rename workout', confirm 'Rename', initial _workout.name, hint 'Name', maxLength 100)`; no controller or `disposeAfterDialog`.
  - program_edit: delete `_askText`; Rename → `showNsTextInput(title 'Rename program', confirm 'Rename', hint 'Name', maxLength 100, capitalization words)`; Description → `showNsTextInput(title 'Description', confirm 'Save', hint 'Description', maxLength 1000, multiline true, allowEmpty true)`.
  - exercise_catalog `_edit`: `showNsInputSheet<void>` with `StatefulBuilder` → `NsInputSheet(title, children: three NsTextField as today (first autofocus), error: error, confirmLabel: 'Save', onConfirm: same save logic)`. Keep `disposeAfterDialog`.
  - Remove imports that become unused.
- [ ] **Step 4:** Run those files, then `flutter test test/design_kit_guard_test.dart test/calm_ui_guard_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat(train): text pop-ups use the input sheet`.

### Task 4: Docs and full check

**Files:**
- Modify: `docs/DESIGN_SYSTEM.md` (kit table: add `Text input pop-up (one field) | showNsTextInput | dialogs.dart` and `Text input pop-up (several fields) | showNsInputSheet + NsInputSheet | dialogs.dart`; change `Form dialog` row to `Form dialog without text input (e.g. conflict review)`; note the counter rule on the `NsTextField` row), `docs/RELEASE.md` (device checks: "Input sheet": sheet sits on the keyboard on iPhone and Android, light/dark, tablet width, large text).

- [ ] **Step 1:** Edit docs.
- [ ] **Step 2:** `dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test` → all pass. `python3 -m unittest discover -s tool -p 'test_*.py'` → pass.
- [ ] **Step 3:** Commit `docs: input sheet in the design system and release checks`.
