# Edit program redesign: a program list and a page per workout

Date: 2026-12-01. Owner decision: Adi picked direction A from the mockups.

## Why

The one-screen program builder (`program_builder_page.dart`, UX simplify stage 4b) shows every workout fully
expanded, with a pencil and a ⋯ on each workout and a ⋯ on every exercise row. A four-workout program is a long
wall of icons. Adi mostly opens it to **tweak one workout**, yet tapping a workout card on Train opens the whole
program at the top. Smaller problems: "1 sets", Save beside another ⋯, and the floating tab bar covers the last rows.

## Goals

- Tapping a workout (on Train or in the program) opens just that workout.
- No ⋯ on exercise rows; one ⋯ per page.
- Correct set wording; nothing hidden under the tab bar.

## Non-goals and anti-goals

- No change to ObjectBox, the program outbox, `saveRoutine`, the backup payload, the catalogue or the watch.
- No new features (no supersets, no per-set targets, no exercise thumbnails).
- Anti-goal: an edit that looks saved but is not. Every save is still one `saveRoutine` transaction.

## Approaches considered

- **A. Program list + workout page (chosen).** Program page lists workouts as short rows; each opens a workout
  page. Fits "tweak one workout", one job per page, one ⋯ per page. More screens and routes to build.
- **B. One calmer screen (accordion).** Smaller change, one Save, but still long once a workout is open and still
  needs a ⋯ per workout header. Not chosen.

## Design

**Program page** (`/train/programs/:uuid/edit`, same route as today)
- Top bar: back, the program name as title, one ⋯ (Rename, Edit or Add description, Make active when inactive,
  Delete program). No Save button.
- One card with a row per workout: name, "Next" tag on the active program's next workout, "n exercises", chevron.
  Tap opens the workout page. Long-press drag reorders (plus Move up / Move down screen-reader actions).
- "Add workout" button below: a sheet with "Empty workout" and "Use a ready-made workout". Up to 30 workouts.
- Reorder, ready-made add, rename, description, make active and delete **save straight away** (each one
  `saveRoutine` or the existing repository call). Nothing on this page is a draft, so leaving never asks.
- Empty state text: "Add the workouts you want to do, in order."

**New program** ("Create program" / "Build your own", `/train/programs/new`)
- A name dialog (NsDialog + NsTextField, "e.g. Push Pull Legs"), then the empty program is created with
  `saveRoutine` (zero workouts is valid) and the program page opens in its place. Cancel creates nothing.

**Workout page** (new route `/train/programs/:uuid/workouts/:planUuid`; `.../workouts/new` for an empty one)
- Top bar: back, workout name as title, one ⋯ (Rename, Duplicate, Remove workout), and Save.
- Numbered exercise rows: name and targets. No trailing icons. Tap opens the exercise sheet. Long-press drag
  reorders (plus Move up / Move down screen-reader actions).
- "Add exercises" opens the existing multi-select picker.
- Save writes the whole routine with this workout replaced (or appended when new) in one `saveRoutine`, using the
  program's `updatedAtMs` from when the page opened (`ProgramChanged` shows the existing "changed on another
  phone" message). A workout needs at least one exercise to save. Leaving with changes asks "Discard changes?".
- Duplicate and Remove save straight away (Remove asks first) and return to the program page.

**Exercise sheet** (replaces the per-row ⋯ menu, the Sets and reps sheet and the Note dialog)
- Exercise name, steppers for Sets, reps (or Seconds for timed) and Rest (the current `row_targets_sheet` body),
  a Note field, then Swap (when a swap subject exists) and Remove, then Done. Changes go to the workout page's draft.

**Wording** (`rowTargetsLabel`): "1 set", "3 sets × 8–12 reps", "3 sets × 10 reps", "3 sets × 30 s",
then " · rest 1:40" when rest is set.

**Train**: tapping a workout card and its ⋯ Edit open that workout's page. The program header ⋯ "Edit program"
opens the program page.

**Tab bar clearance**: a kit helper in `core/design/layout.dart` gives the bottom padding that clears the
floating nav on compact widths; used by the program and workout pages and the other Train pages that pad only
`28 + safe area` today (`train_page`, `programs_page`, `workout_templates_page`, `program_detail_page`,
`template_detail_page`).

## Left to the builder

- Which parts of `program_builder_page.dart` / `program_builder_state.dart` to reuse or delete.
- Widget structure, kit additions (if any, theme-first and in `core/design/`), test layout.
- Update `docs/ROADMAP.md`, `docs/RELEASE.md` (device checks for the two pages) and CLAUDE.md status line.

## Tests

Widget tests for both pages and the sheet (open from Train lands on the workout, save, discard prompt, reorder,
add ready-made, new program dialog, conflict message), the label wording, nav clearance, and the existing guards
(`design_kit_guard_test`, `calm_ui_guard_test`, `plan_wording_guard_test`, `routine_wording_guard_test`).
