# Favourite exercises (#124) and a shaded training calendar (#125)

Status: design, 2026-12-01. Owner: Adi. Phone only (Flutter, `apps/mobile`).

## Why

- **#124:** the catalogue has 240 exercises. People reuse a handful, and the
  picker makes them search every time. A star and a "Favourites" filter make
  those few one tap away.
- **#125:** Progress should show consistency at a glance. Progress already has
  a month calendar, but it only fills a day in or leaves it empty, and only
  for BeyondRep workouts. Adi wants it to show how much was done and to count
  workouts saved by other apps too, with a small mark for those.

Ideas taken from workout-cool (favourites, session heatmap); no code or text
is copied.

## Decisions by Adi (2026-12-01)

- #123 (build a workout) is dropped; the issue is closed as not planned.
- The heatmap counts workouts other apps saved to Apple Health / Health
  Connect.
- **Approach A:** the existing Progress month calendar becomes the heatmap.
  No second grid.
- Progress includes workouts from other apps, with a tiny mark showing they
  did not come from BeyondRep. This reverses the 2026-11-26 choice that
  Progress counts stay BeyondRep only (for the calendar, sessions, streak and
  workout time; see 2.3).

## Approaches considered (#125)

- **A. Shade the existing calendar (chosen).** One view of training days,
  nothing added to the page, the month arrows already exist. Shows one month
  at a time.
- B. A separate GitHub-style 3-month grid. More days at once, but two views
  of the same days on one page.

#124 has one sensible way (below); no alternatives were worth presenting.

## Goals

- Star and unstar any exercise (catalogue or custom) from the exercise page,
  the Exercises page rows and the exercise picker page rows.
- A "Favourites" chip in the shared filter row; favourites first in the
  picker when the search box is empty.
- Each calendar day shaded by minutes trained, from BeyondRep sessions and
  workouts from other apps; a dot on days with a workout from another app;
  tapping a day opens what was done.
- Sessions, week streak and this week's workout time include workouts from
  other apps.

## Non-goals

- No Supabase, contract, export, restore or watch change. Favourites are
  local only (issue #124 "Data").
- Volume stays BeyondRep only (other apps have no sets or loads).
- No change to the muscle map or recovery (outside workouts have no muscle
  data, decided 2026-11-26).
- No favourites on the watches.
- No year view or longer grid.

## Anti-goals

- A workout from another app must never be counted twice: one merged into a
  BeyondRep session (the existing 50% overlap rule) counts only as that
  session.
- Shading must not rely on colour alone.
- No health value is stored. Outside workouts stay read fresh, as today.

## Design

### 1. Favourites (#124)

**Storage.** New field `List<String> favouriteExerciseIds` on the existing
local-only `TrainingPreferenceEntity` (added by #122, one row per account
store). IDs are `ExerciseChoice.id`: the catalogue id for catalogue exercises
(equal to the materialized definition uuid) and the definition uuid for custom
ones. Model change: new property with a fresh UID, generated code and
`objectbox-model.json` committed, old-database test. Never in the outbox,
export or restore; deleted with the account's store.

**Repository.** Saving equipment must keep favourites and the reverse (today
`setEquipment` writes a fresh row; pin with a test). `TrainingPreferences` gains `favourites()` and
`setFavourite(id, bool)`. A Riverpod provider exposes the set; widgets never
touch ObjectBox.

**UI** (kit only):
- Star toggle (outline / filled, tooltip "Add to favourites" / "Remove from
  favourites") in the exercise page app bar and at the end of each `NsListRow`
  on the Exercises page and the picker page. In the picker the row's trailing
  slot already holds the add/tick icon and the whole row selects, so the kit
  `NsListRow` gains an optional second action shown before `trailing`, a
  separate button with its own label and 48 dp target (Claude's call; small
  kit change, done first).
- `ExerciseFilterBar` gets a "Favourites" chip first in the row, before the
  equipment chip. It combines with the muscle and equipment filters.
- `ExerciseFilter` gains `favouritesOnly` and a favourite id set; sorting puts
  favourites first in the picker when the search text is empty, keeping the
  existing order within each part (a stable partition; search order is
  unchanged while typing). The Exercises page gets the chip and stars but no
  re-sort (Claude's call; the issue asks for it in the picker).
- Empty state with the chip on and no favourites: "No favourites yet. Tap the
  star on an exercise to add it."
- A favourite id whose exercise is gone (retired, deleted custom) is ignored,
  not shown.

### 2. Shaded training calendar (#125)

#### 2.1 Pure aggregation

`trainingCalendar(sessions, outsideStandalone, month)` in
`features/progress/domain/` returns, per day of the month: total minutes,
BeyondRep session count, outside workout count.

- BeyondRep: completed sessions, day from `originalLocalDay`, minutes from
  the same start-to-complete duration the Workout time tile uses.
- Outside: `WorkoutMerge.standalone` only (merged ones already belong to a
  session), day from the local start date, minutes from `OutsideWorkout`.
- A workout crossing midnight counts on the day it ended, the same rule
  `originalLocalDay` already uses for history, the week tiles and the streak
  (Claude's call, so the calendar and the streak never disagree). Outside
  workouts use the local date of their end time for the same reason.

Levels (fixed so they mean the same every month): 0 = nothing, 1 = under 30
min, 2 = 30 to 59 min, 3 = 60 min or more. A day with a workout always gets
at least level 1, even if it lasted under a minute.

#### 2.2 Calendar widget (kit)

`NsMonthCalendar` (in `core/design/stats.dart`) is extended, not replaced:
- `levels: Map<int, int>` (day → 1..3) replaces the filled/empty
  `highlighted` set; three tints of the primary colour, readable in light and
  dark.
- `marked: Set<int>`: a small dot under the day number for days with a
  workout from another app.
- `onDay: ValueChanged<int>?`: days with a level are tappable; others are not.
- Levels differ in lightness, not hue, so they read for colour-blind users;
  with the legend and the labels below this meets the anti-goal (Claude's
  call, no extra glyph in the cell, to keep the calendar calm).
- Each day's semantics label, for example "3 December, 45 minutes, 2
  workouts, 1 from another app"; untrained days read "3 December, no
  workout".
- A one-line legend under the grid: "Less" ▢ ▢ ▢ ▢ "More", plus "• from
  another app" when the month has any marked day.

Other users of `NsMonthCalendar` (if any) keep working through a default.

#### 2.3 Progress page

- The calendar gets levels and marks for the month shown.
- **Tap a day:** one workout opens its existing detail page (BeyondRep
  history detail or outside workout detail; in the tablet detail pane on wide
  screens). Several open a kit sheet titled with the date, listing the same
  row cards the history list uses (BeyondRep and outside, by start time); a
  row opens its page.
- **Total sessions** and **week streak** add standalone outside workouts.
- **Workout time** (this week and last week, and its trend) adds standalone
  outside minutes. **Volume** is unchanged.
- **Total sessions** stays "all time", so it mixes all BeyondRep history with
  the outside workouts Health still returns (90 days, Health Connect 30).
  Every kind and length counts, as Adi asked (Claude's call not to filter
  short walks).
- When the Health read finishes after Progress has drawn, the numbers and
  shading update in place, as the history list already does (Claude's call;
  no holding back).
- Without Health connected, or while the Health read is loading or failed,
  everything shows BeyondRep only, exactly as today; no error on Progress.
- Outside workouts only go back 90 days (Health Connect: 30), so older months
  show BeyondRep only. The existing note "Workouts from other apps go back 90
  days." covers this; no extra copy on the calendar.

## Tests (TDD)

- Domain: favourite filter and favourites-first sort (empty search only,
  combined with muscle/equipment, unknown ids ignored); calendar aggregation
  (levels and boundaries 29/30/59/60 min, merged outside workout not counted,
  local-day and DST edges, midnight crossing, month edges); sessions, streak
  and workout time with outside workouts.
- Storage: favourite set/unset persists across a store reopen, account
  separation, old-database migration.
- Widget: star toggles on the three surfaces, Favourites chip and empty
  state; calendar levels, dot, legend, semantics labels, tap one vs several,
  no Health connected; light/dark and 200% text; tablet pane.
- Guards: `design_kit_guard_test`, `calm_ui_guard_test` and the wording
  guards pass.

## Left to the builder

File and provider names, the star icon, exact tints, the order of chips after
"Favourites", and how the day sheet is laid out, as long as the tests above
hold and the kit rules are kept.
