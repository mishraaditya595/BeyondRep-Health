# Favourite exercises and shaded training calendar Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let users star exercises and filter by favourites (#124), and turn the Progress month calendar into a minutes-shaded heatmap that also counts workouts from other apps (#125).

**Architecture:** Favourites are a new local-only list on `TrainingPreferenceEntity`, exposed through `TrainingPreferences` and a Riverpod notifier, read by the shared filter row, picker, Exercises page and exercise page. The calendar is a pure per-day aggregation of completed BeyondRep sessions plus `WorkoutMerge.standalone`, drawn by an extended kit `NsMonthCalendar`; the week tiles, streak and total sessions take the same outside list.

**Tech Stack:** Flutter 3.47.7, Riverpod, ObjectBox (codegen), flutter_test.

**Spec:** `docs/superpowers/specs/2026-12-01-favourites-and-training-calendar-design.md`

## Global Constraints

- All commands run from `apps/mobile/`. Before each commit: `dart format --output=none --set-exit-if-changed lib test` and `flutter analyze` clean.
- Kit only: no raw `TextField`, `showDialog`, `showModalBottomSheet`, `ChoiceChip`/`FilterChip`, `SnackBar` in features (`test/design_kit_guard_test.dart`). Sheets use `showNsSheet` (`lib/core/design/dialogs.dart`).
- Calm rules (`test/calm_ui_guard_test.dart`): no all-caps words of 4+ letters in visible strings, no "eyebrow"; sentence case.
- Favourites never reach the outbox, export, restore, Supabase or the watches. No health value is stored.
- ObjectBox: new property with a fresh UID via `dart run build_runner build --delete-conflicting-outputs`; commit `lib/objectbox.g.dart` and `lib/objectbox-model.json`; old-database test.
- Exact copy: tooltips "Add to favourites" / "Remove from favourites"; chip "Favourites"; empty state "No favourites yet. Tap the star on an exercise to add it."; legend "Less", "More", "from another app"; day labels "3 December, 45 minutes, 2 workouts, 1 from another app" and "3 December, no workout".
- Levels: 0 none, 1 under 30 min, 2 30–59 min, 3 60 min or more; any workout gives at least 1.
- Synthetic test data only.

## Review Focus

1. A workout from another app merged into a BeyondRep session must not shade, count or mark twice (Task 5 test `merged outside workout counts once`).
2. Saving swap equipment must not wipe favourites, and starring must not wipe equipment (Task 1 test `equipment and favourites keep each other`).
3. Health not connected, loading or failed: Progress shows exactly today's BeyondRep-only numbers, no error (Task 7 test `progress without health is unchanged`).
4. A favourite whose exercise is gone (retired or deleted custom) is not shown and does not break the Favourites filter (Task 2 test `unknown favourite ids are ignored`).
5. Tapping a day with a workout from another app on a tablet opens it in the detail pane, not a pushed page (Task 7 test `tablet day tap opens the pane`).

---

### Task 1: Favourite storage

**Files:**
- Modify: `lib/features/train/data/training_preference_entities.dart`, `lib/features/train/data/training_preferences.dart`, `lib/objectbox.g.dart`, `lib/objectbox-model.json` (generated)
- Create: `test/workouts/fixtures/objectbox_pre_favourites.g.dart` (copy of the current `objectbox.g.dart` before codegen, following `objectbox_pre_swap.g.dart`), `test/workouts/objectbox_favourites_migration_test.dart`
- Test: `test/train/training_preferences_test.dart`

**Interfaces:**
- Produces: `TrainingPreferenceEntity.favouriteExerciseIds: List<String>` (default `const []`); on `TrainingPreferences`: `Set<String> favouriteExercises()` and `void setFavourite(String exerciseId, bool favourite)`; `final favouriteExercisesProvider = NotifierProvider<FavouriteExercises, Set<String>>(...)` with `void toggle(String exerciseId)` (reads/writes through `trainingPreferencesProvider`).

- [ ] **Step 1: Write failing tests** in `training_preferences_test.dart`: `setFavourite adds and removes`, `favourites survive a store reopen`, `equipment and favourites keep each other` (set equipment, star, set equipment again → favourite still there; star, set equipment → equipment kept), `accounts are separate` (two stores). In the migration test: open a store written with the pre-favourites model, then read `favouriteExercises()` → empty and `equipment()` unchanged.
- [ ] **Step 2: Run** `flutter test test/train/training_preferences_test.dart test/workouts/objectbox_favourites_migration_test.dart` → FAIL (members missing).
- [ ] **Step 3: Implement.** Add the field, run codegen. `setEquipment` and `setFavourite` read the existing row and update one field (never `put` a fresh entity). Stored ids sorted and distinct. Add the notifier.
- [ ] **Step 4: Run** the same tests → PASS. Run `flutter test test/workouts/` → PASS.
- [ ] **Step 5: Commit** `Favourite exercises: local storage`.

### Task 2: Favourite filter and order (domain)

**Files:**
- Modify: `lib/features/catalog/domain/exercise_filter.dart`
- Test: `test/catalog/exercise_filter_test.dart` (create if missing)

**Interfaces:**
- Produces: `ExerciseFilter({String? group, String? equipment, bool favouritesOnly = false, Set<String> favourites = const {}})`; `List<ExerciseChoice> favouritesFirst(List<ExerciseChoice> choices, Set<String> favourites)` (stable partition, existing order kept within each part).

- [ ] **Step 1: Write failing tests:** `favouritesOnly keeps starred choices only`, `favouritesOnly combines with group and equipment`, `favouritesOnly false ignores favourites`, `unknown favourite ids are ignored` (ids not in the list change nothing), `favouritesFirst is a stable partition` (input `[a, b, c, d]`, favourites `{c, a}` → `[a, c, b, d]`).
- [ ] **Step 2: Run** `flutter test test/catalog/exercise_filter_test.dart` → FAIL.
- [ ] **Step 3: Implement** in `exercise_filter.dart`.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `Favourite exercises: filter and order`.

### Task 3: Kit — row action and favourite chip

**Files:**
- Modify: `lib/core/design/page_header.dart` (`NsListRow`), `lib/features/train/exercise_filter_bar.dart`
- Test: `test/core/design/ns_list_row_test.dart` (create, or the existing kit test file for `NsListRow`), `test/train/exercise_filter_bar_test.dart` (create if missing)

**Interfaces:**
- Produces: `NsListRow({..., Widget? action})` — shown before `trailing`, outside the row's tap target, with its own semantics; `ExerciseFilterBar({..., required bool favouritesOnly, required ValueChanged<bool> onFavourites})` with an `NsChip(label: 'Favourites')` first, before the equipment chip.

- [ ] **Step 1: Write failing tests:** `action tap does not trigger onTap` (tap the action's icon → action callback once, row `onTap` zero), `action has a 48 dp target`, `row without action is unchanged` (existing finder/size); `Favourites chip toggles` (tap → `onFavourites(true)`, selected state → tap → `false`).
- [ ] **Step 2: Run** those tests → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** them and `flutter test test/design_kit_guard_test.dart test/calm_ui_guard_test.dart test/train/` → PASS (existing `ExerciseFilterBar` callers updated to pass `favouritesOnly: false`/a callback until Task 4).
- [ ] **Step 5: Commit** `Kit: list row action and Favourites chip`.

### Task 4: Favourites in the picker, Exercises page and exercise page

**Files:**
- Modify: `lib/features/train/exercise_picker_sheet.dart`, `lib/features/train/exercise_catalog_page.dart`, `lib/features/train/exercise_detail_page.dart`
- Create: `lib/features/train/favourite_star.dart` — `FavouriteStar({required String exerciseId})`, a `ConsumerWidget` IconButton (outline `Icons.star_border` / filled `Icons.star`, tooltips from Global Constraints) wired to `favouriteExercisesProvider`
- Test: `test/train/exercise_picker_sheet_test.dart`, `test/train/exercise_catalog_page_test.dart`, `test/train/favourites_widget_test.dart` (create)

**Interfaces:**
- Consumes: Task 1 provider, Task 2 filter and `favouritesFirst`, Task 3 `action` and chip.

- [ ] **Step 1: Write failing tests:** `star on the exercise page toggles` (app bar star; tooltip switches); `star in the picker does not select the row` (multi-select: tap star → no tick, Add count unchanged; tap row → ticked); `picker shows favourites first with empty search` (favourite second in catalogue order appears first; after typing a query, order is the search order); `Favourites chip with none shows the empty state` (exact copy); `Favourites chip on the Exercises page filters without re-sorting`; `custom exercise can be starred`; light and dark plus `textScaler: TextScaler.linear(2)` pump without overflow for picker and Exercises page.
- [ ] **Step 2: Run** those files → FAIL.
- [ ] **Step 3: Implement.** Picker and Exercises page keep `favouritesOnly` in page state; picker applies `favouritesFirst` only when `query.trim().isEmpty`.
- [ ] **Step 4: Run** those files plus guards → PASS.
- [ ] **Step 5: Commit** `Favourite exercises: stars and Favourites filter`.

### Task 5: Training calendar aggregation and totals (domain)

**Files:**
- Create: `lib/features/progress/domain/training_calendar.dart`
- Modify: `lib/features/progress/domain/progress_overview.dart`
- Test: `test/progress/training_calendar_test.dart` (create), `test/progress/progress_overview_test.dart` (existing or create)

**Interfaces:**
- Produces:
  - `class TrainingDay { final int minutes; final int sessions; final int outside; int get workouts => sessions + outside; int get level; }`
  - `int trainingLevel(int minutes, {required bool trained})` → 0 when not trained, else 1 (<30), 2 (30–59), 3 (≥60).
  - `DateTime outsideLocalDay(OutsideWorkout w)` → local calendar date of `w.end` as `DateTime.utc(y, m, d)`.
  - `Map<int, TrainingDay> trainingCalendar(WorkoutHistorySnapshot snapshot, List<OutsideWorkout> outside, DateTime month)` → day-of-month → day, only days with a workout. BeyondRep: completed sessions, day `originalLocalDay`, minutes = whole minutes of `completedAtUtc - startedAtUtc` (negative → 0). Outside: day `outsideLocalDay`, minutes `w.minutes` (negative → 0).
  - `String trainingDayLabel(DateTime date, TrainingDay? day)` → copy from Global Constraints ("1 workout", "1 minute" singulars; omit the "from another app" part when 0).
  - `weekOverview(snapshot, today, {List<OutsideWorkout> outside = const []})` — workout time and previous add outside minutes, `sessions` adds outside; volume unchanged.
  - `monthConsistency(snapshot, today, month, {List<OutsideWorkout> outside = const []})` — `totalSessions` and `weekStreak` include outside; `trainedDays` includes outside days.
- Callers pass `WorkoutMerge.standalone` as `outside`; merged ones are never passed.

- [ ] **Step 1: Write failing tests:** levels at 0/1/29/30/59/60 minutes and `trained: true` with 0 minutes → 1; `two workouts on one day add minutes`; `session crossing midnight counts on the day it ended`; `outside workout uses its local end day` (run with a non-UTC `TZ` offset via a fixed instant near midnight); `DST day keeps the right date`; `other months ignored`; `merged outside workout counts once` (session + only standalone list → one session, outside 0); `week streak continues through a week with only an outside workout`; `workout time adds outside minutes and volume does not`; `total sessions adds outside`; `no outside list gives today's numbers` (existing expectations unchanged); label strings exactly as in Global Constraints.
- [ ] **Step 2: Run** `flutter test test/progress/` → new tests FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `flutter test test/progress/` → PASS.
- [ ] **Step 5: Commit** `Training calendar: per-day minutes and totals with outside workouts`.

### Task 6: Kit — shaded `NsMonthCalendar`

**Files:**
- Modify: `lib/core/design/stats.dart`
- Test: `test/stats_widgets_test.dart`

**Interfaces:**
- Produces: `NsMonthCalendar({required DateTime month, Map<int, int> levels = const {}, Set<int> marked = const {}, ValueChanged<int>? onDay, String Function(int day)? dayLabel, DateTime? today, VoidCallback? onPrevious, VoidCallback? onNext})`. `highlighted` is removed; its callers move to `levels`. Three tints of `colorScheme.primary` that differ in lightness (level 1 lightest), readable in light and dark. A small dot under the number for `marked` days. Only days with a level are tappable. A legend row under the grid: "Less", four swatches (0–3), "More", plus "• from another app" when `marked` is not empty. `dayLabel` supplies each cell's semantics label.

- [ ] **Step 1: Write failing tests:** `levels shade cells differently` (cell decoration colours for 1, 2, 3 are distinct and level 0 has none); `marked day shows a dot`; `only trained days are tappable` (tap trained → `onDay(day)`; tap untrained → nothing); `cells use dayLabel for semantics`; `legend shows from another app only when marked`; dark theme and `TextScaler.linear(2)` pump without overflow at 320 dp width. Update the two existing tests to `levels`.
- [ ] **Step 2: Run** `flutter test test/stats_widgets_test.dart` → FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** it plus `test/design_kit_guard_test.dart test/calm_ui_guard_test.dart` → PASS.
- [ ] **Step 5: Commit** `Kit: shaded month calendar with marks, legend and day taps`.

### Task 7: Progress page wiring and day sheet

**Files:**
- Modify: `lib/features/progress/progress_page.dart`
- Create: `lib/features/progress/training_day_sheet.dart` — `Future<void> showTrainingDaySheet(BuildContext context, {required DateTime date, required List<WorkoutSessionRecord> sessions, required List<OutsideWorkout> outside, required void Function(String route) open})`, a `showNsSheet` titled with the date (existing `formatHealthDate` style), listing the same row cards as the history list sorted by start; tapping a row closes the sheet and calls `open(route)`.
- Test: `test/progress/progress_page_widget_test.dart`, `test/progress/training_day_sheet_test.dart` (create)

**Interfaces:**
- Consumes: Task 5 functions, Task 6 widget, `workoutMergeProvider` (`lib/features/health/application/health_overview.dart`), existing routes `/progress/...` for a session detail and `/progress/health-workouts/<id>`, and the page's existing `openListItem`/`_select` for the tablet pane.

- [ ] **Step 1: Write failing tests:** `calendar shades from history and outside workouts`; `outside day shows the dot`; `tap a day with one workout opens it` (BeyondRep → history detail; outside → outside detail); `tap a day with several opens the day sheet and a row opens its page`; `tablet day tap opens the pane` (width 1000); `progress without health is unchanged` (merge null → sessions, streak, workout time and shading equal BeyondRep-only values, no error text); `workout time and sessions include outside`; `volume ignores outside`; light/dark and 200% text without overflow.
- [ ] **Step 2: Run** those files → FAIL.
- [ ] **Step 3: Implement.** `outside = showOutside ? merge.standalone : const []`, passed to `weekOverview`, `monthConsistency` and `trainingCalendar`; `levels`, `marked` (days with `outside > 0`), `dayLabel` from `trainingDayLabel`.
- [ ] **Step 4: Run** `flutter test test/progress/` plus guards → PASS.
- [ ] **Step 5: Commit** `Progress: shaded calendar with workouts from other apps`.

### Task 8: Docs and full verification

**Files:**
- Modify: `docs/ROADMAP.md` (both features, implemented in source, not released or device-verified), `docs/RELEASE.md` (new section "Favourites and training calendar (#124, #125, device checks, none run)"), `docs/OBJECTBOX.md` (new local-only field), `docs/DESIGN_SYSTEM.md` (`NsListRow.action`, `NsMonthCalendar` levels/marks/legend)

- [ ] **Step 1:** Add RELEASE checks: star on the three surfaces survives an app restart; second account starts with no favourites; picker star does not select; favourites first only with empty search; calendar shades and dot on a day with an Apple Health / Health Connect workout; a workout overlapping a BeyondRep session is not counted twice; tap one / several / iPad pane; VoiceOver/TalkBack read day labels; light/dark, 200% text.
- [ ] **Step 2: Run** `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test` → all pass; `python3 -m unittest discover -s tool -p 'test_*.py'` from the repository root → pass.
- [ ] **Step 3: Commit** `Docs: favourites and training calendar`.
