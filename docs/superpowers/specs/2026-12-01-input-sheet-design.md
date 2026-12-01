# Text input sheet (design)

Date: 2026-12-01. Owner decision: option A, "Sheet on the keyboard" (mockups: https://claude.ai/artifact/MMa4sthsz7K8jZczFEvyrL).

## Why

Adi finds the text input pop-ups cheap: a Material `AlertDialog` floating mid-screen, an outlined field with a floating label, a `5/100` counter, and a small text Cancel next to a lime pill. The rest of the app moved to calm bottom sheets in the UX simplify and Edit program redesign work, so these dialogs are now the odd ones out.

## Goals

- One shared, polished pattern for every pop-up where the user types text.
- It rides on top of the keyboard so the field and the button sit under the thumb.
- Quieter fields: no counter until it matters.

## Non-goals

- No change to inline fields on pages (logger set fields, search, Log weight sheet layout) beyond the counter rule.
- No change to yes/no confirms (`showNsConfirm`) or the sync conflict review dialog (no text input).
- No new behaviour in what gets saved.

## Anti-goals

- A sheet hidden behind the keyboard, or one that jumps.
- Losing the screen reader name of a field.

## Approaches

- **A. Sheet on the keyboard (chosen by Adi).** Bottom sheet with title, close button, a big filled field with a clear button, and one full-width lime button. Matches the existing sheets.
- B. Refined centred dialog. Smaller change, but still floats away from the thumb.

## Design

Kit (`apps/mobile/lib/core/design/`):

1. `NsTextField` counter: when `maxLength` is set, the counter is hidden until 20 or fewer characters remain, then shows `n/max` as today. Applies app-wide.
2. `NsTextField.clearable` (needs a `controller`): a 48 dp clear icon button (tooltip `Clear`) inside the field while it has text.
3. `NsInputSheet`: the sheet body. Title (bold, left) with a 48 dp close icon button (tooltip `Close`, pops `null`) on the right; the fields; an optional error line; one full-width `FilledButton` with the confirm label (disabled when `onConfirm` is null). No drag handle. Padding 20 sides, 16 top, safe area at the bottom.
4. `showNsInputSheet<T>(context, builder:)`: opens a modal bottom sheet (`isScrollControlled`, `useSafeArea`, no drag handle) padded by the keyboard inset, so it sits directly on top of the keyboard and scrolls if space runs out. Tap outside or swipe down closes it (returns `null`).
5. `showNsTextInput(context, {title, confirmLabel, initial, hint, maxLength, multiline, capitalization, allowEmpty})` returns the trimmed text or `null`. The field autofocuses, is clearable, has no floating label (the `hint` doubles as its accessible name when empty; the title names it). The confirm button is disabled while the trimmed text is empty unless `allowEmpty`. On a single-line field the keyboard's done key confirms. The sheet owns its controller, so callers no longer need `disposeAfterDialog`.

Callers:

- `quick_workout.dart` Start an empty workout: `showNsTextInput` (initial `Quick workout`, confirm `Start workout`, max 160). The "Enter a workout name first." message becomes unreachable and goes.
- `workout_edit_page.dart` Rename workout and `program_edit_page.dart` Rename program: `showNsTextInput`, confirm `Rename`, max 100.
- `program_edit_page.dart` Description: `showNsTextInput`, multiline (3 lines), max 1000, `allowEmpty: true`, confirm `Save`.
- `exercise_catalog_page.dart` New/Edit exercise: `showNsInputSheet` + `NsInputSheet` with the three labelled fields (labels kept, three fields need names) and the existing error line.

`NsDialog`/`showNsDialog` stay for non-text forms (conflict review). `docs/DESIGN_SYSTEM.md` gains rows for `showNsTextInput` and `NsInputSheet` and says text input pop-ups use them.

Testing: kit widget tests for counter rule, clear, empty-disabled, trim, done-key confirm, close returns null, sheet bottom sits at the keyboard top. Existing feature tests keep passing (titles unchanged). Light, dark and tablet screenshots in the PR.

## Data ownership, privacy, sync

None touched. UI only.

## Left to the builder

Exact spacing and type tokens within the theme; test file names.
