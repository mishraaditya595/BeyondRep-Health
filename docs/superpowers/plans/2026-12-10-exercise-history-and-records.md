# Exercise history and records Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the exercise page into Summary and History tabs with a progress chart, personal records, set records and past sessions, opened by tapping an exercise name in an active or finished workout.

**Architecture:** Pure functions turn `WorkoutHistorySnapshot` into an `ExercisePerformance` value for one exercise; a Riverpod family provider feeds the existing `ExerciseDetailPage`, which gains a kit tab control. No storage, sync, server or watch change.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router, existing kit (`core/design/`, `NsLineChart`, `NsChoicePills`, `NsMetricValue`).

**Spec:** `docs/superpowers/specs/2026-12-10-exercise-history-and-records-design.md`

## Global Constraints
- Kit widgets only (`design_kit_guard_test`); extend the kit first for the tab control. No raw `TextField`, `showDialog`, `SnackBar`, chips.
- User-visible text must not say "plan", weekday program or "readiness" (wording guard tests).
- Counted sets: `status == completed` and `kind == working` only; warm-ups appear in History, never in records or chart. Drops add to volume only (set volume and session volume), never to weight, 1RM or set records.
- Est. 1RM = Epley `w * (1 + reps / 30)`, sets of 1 to 12 reps only. Stored grams never change; display unit = `inputUnit` of the exercise's most recent completed set (kg or lb, via `LoadUnits.fromGrams`).
- Exercise identity: `WorkoutExerciseRecord.definitionUuid == ExerciseChoice.id` (same rule as `previousSetsFor`).
- Light/dark, 840 dp two-column Summary (`core/design/layout.dart`), text scaling, reduced motion, screen-reader labels.
- Only branch `claude/project-thread-8v3ms0`; never merge; run `dart format`, `flutter analyze`, `flutter test` before PR. Local tests need `libobjectbox.so` (see `mobile_ci.yml`).

## Review Focus
- Exercise never logged: Summary shows muscles plus "No sets logged yet", History shows the same text, no crash.
- One session only: chart shows one point and a number, not an empty graph.
- Sets in both kg and lb across sessions: values convert to the latest set's unit and ties are compared in grams.
- Timed exercise (durationSeconds, no load) and bodyweight (no load): no weight or 1RM rows; time or reps rows instead.
- History still loading or failed: page never blocks; shows loading or "Couldn't load your history. Try again".

---

### Task 1: Performance calculations (pure Dart)

**Files:**
- Create: `apps/mobile/lib/features/progress/domain/exercise_performance.dart`
- Test: `apps/mobile/test/progress/exercise_performance_test.dart`

**Interfaces:**
- Produces:
  - `enum ExerciseMetric { heaviestWeight, oneRepMax, bestSetVolume }`
  - `enum ExerciseKind { weighted, bodyweight, timed }`
  - `class ExerciseSessionEntry { String sessionUuid; String sessionName; DateTime completedAtUtc; int originalOffsetMinutes; List<WorkoutSetRecord> sets /* all sets incl. warm-ups, position order */ }`
  - `class ExercisePerformance { ExerciseKind kind; LoadUnit unit; List<ExerciseSessionEntry> sessions /* newest first */; bool get isEmpty; ... }`
  - `ExercisePerformance exercisePerformance(WorkoutHistorySnapshot s, String definitionUuid)`
  - `double? epleyOneRepMax(int loadGrams, int reps)` (null when reps < 1 or > 12)
  - On `ExercisePerformance`: `List<({DateTime at, double value})> series(ExerciseMetric m, {DateTime? since})` in display unit (kind-adjusted: timed returns best seconds, bodyweight returns best reps for every metric); `int? heaviestGrams`, `double? bestOneRepMaxGrams`, `({int loadGrams, int reps, int volumeGrams})? bestSet` (largest `volumeGrams` incl. drops), `int? bestSessionVolumeGrams`, `Map<int,int> setRecords` (reps -> heaviest loadGrams, main entry only, sorted by reps via `SplayTreeMap`), `int? mostReps`, `int? mostRepsInSession`, `int? longestSeconds`, `int? bestSessionSeconds`; `double toDisplay(int grams)`.

- [ ] **Step 1: Write failing tests** in the test file covering: warm-up excluded from every record and series; skipped/planned sets excluded; drops add to `bestSet.volumeGrams` and `bestSessionVolumeGrams` but not `heaviestGrams` or `setRecords`; Epley (50 kg x 7 -> 61.67 kg; 13 reps -> null); set records keep exact rep counts (6 -> 50 kg, 8 -> 45 kg); mixed kg/lb sets compare by grams and display unit is that of the newest set; timed exercise has `kind == timed`, `longestSeconds`, no weight; load-less reps exercise is `bodyweight` with `mostReps`; other exercises and non-completed sessions ignored; empty snapshot -> `isEmpty`; `series(since:)` filters; sessions newest first.
- [ ] **Step 2: Run** `cd apps/mobile && flutter test test/progress/exercise_performance_test.dart` -> FAIL (file missing).
- [ ] **Step 3: Implement** the types above in `exercise_performance.dart` (pure Dart, no Flutter import); derive `kind` from the newest counted set.
- [ ] **Step 4: Run** the same command -> PASS.
- [ ] **Step 5: Commit** `git add apps/mobile/lib/features/progress/domain/exercise_performance.dart apps/mobile/test/progress/exercise_performance_test.dart && git commit -m "feat(progress): exercise performance and records calculations"`.

### Task 2: Provider, kit tab control and two-tab page shell

**Files:**
- Create: `apps/mobile/lib/core/design/tabs.dart` (`NsTabs`), `apps/mobile/lib/features/progress/exercise_performance_state.dart`
- Modify: `apps/mobile/lib/features/train/exercise_detail_page.dart`
- Test: `apps/mobile/test/design/ns_tabs_test.dart`, `apps/mobile/test/train/exercise_detail_page_test.dart` (extend if it exists, else create)

**Interfaces:**
- Consumes: `exercisePerformance`, `completedWorkoutHistoryProvider`.
- Produces: `final exercisePerformanceProvider = Provider.family<AsyncValue<ExercisePerformance>, String>` (loading/error pass through from `completedWorkoutHistoryProvider`); `NsTabs({required List<String> labels, required int index, required ValueChanged<int> onChanged})` (selected tab copper underline, `Semantics(selected)` per tab, 48 dp targets).

- [ ] **Step 1: Write failing tests:** `NsTabs` renders labels, calls `onChanged`, marks the selected tab semantically. Detail page shows tabs "Summary" and "History" (and no "How to"), starts on Summary, switches to History on tap, still shows favourite star and the existing muscles, and no longer shows the Technique section, and for an unknown id still shows "This exercise isn't available.".
- [ ] **Step 2: Run** both files -> FAIL.
- [ ] **Step 3: Implement** `NsTabs`, the provider, and restructure `_Detail` so the page body is `NsTabs` plus `IndexedStack`-free switching between `_SummaryTab` (existing content, moved) and `_HistoryTab` (placeholder text for now). Remove the technique cues section (Adi's call); `cues` is no longer shown anywhere on this page.
- [ ] **Step 4: Run** both files and `flutter test test/design_kit_guard_test.dart` -> PASS.
- [ ] **Step 5: Commit** `feat(train): exercise page tabs`.

### Task 3: Summary tab (chart, records, set records)

**Files:**
- Create: `apps/mobile/lib/features/train/exercise_summary_section.dart`
- Modify: `apps/mobile/lib/features/train/exercise_detail_page.dart`
- Test: `apps/mobile/test/train/exercise_summary_section_test.dart`

**Interfaces:**
- Consumes: `ExercisePerformance` API from Task 1, `exercisePerformanceProvider`.
- Produces: `ExercisePerformanceSection({required ExercisePerformance performance})` shown in Summary under the muscles; handles `isEmpty` ("No sets logged yet.").

- [ ] **Step 1: Write failing widget tests** (override `completedWorkoutHistoryProvider` with synthetic sessions): headline value and date of latest point; range selector options `1M`, `3M` (default), `6M`, `1Y`, `All` via `NsChoicePills` and the chart series changes with range; metric pills Heaviest weight / One rep max / Best set volume switch the headline; Personal records card text for the Lat Pulldown fixture (`50 kg`, `61.7 kg`, `45 kg × 12`, `1,390 kg`); Set records rows "6 50 kg"; lb exercise shows lb; timed exercise shows "Longest time" and no weight rows; bodyweight shows "Most reps"; one-session case renders; at 900 dp width two columns, at 400 dp one column; loading and error ("Couldn't load your history.", "Try again" invalidates `completedWorkoutHistoryProvider`) states.
- [ ] **Step 2: Run** -> FAIL.
- [ ] **Step 3: Implement** with `NsLineChart(values, color: training metric colour, dots: true, startLabel/endLabel dates)`, `NsMetricValue` for the headline, `Card` + rows for records; Set records is a collapsible card (default expanded). Exact label copy: "Personal records", "Heaviest weight", "Best est. 1RM", "Best set volume", "Best session volume", "Set records", "Reps", "Best". Semantics label for the chart summarises first/last value.
- [ ] **Step 4: Run** the test file plus `calm_ui_guard_test.dart`, `plan_wording_guard_test.dart` -> PASS.
- [ ] **Step 5: Commit** `feat(train): exercise progress chart and records`.

### Task 4: History tab

**Files:**
- Create: `apps/mobile/lib/features/train/exercise_history_tab.dart`
- Modify: `apps/mobile/lib/features/train/exercise_detail_page.dart`
- Test: `apps/mobile/test/train/exercise_history_tab_test.dart`

**Interfaces:**
- Consumes: `ExercisePerformance.sessions`; route `/progress/workouts/:id`.
- Produces: `ExerciseHistoryTab({required ExercisePerformance performance})`.

- [ ] **Step 1: Write failing tests:** newest session first; each card shows workout name, local date and time, header "Set" / "Weight & reps"; working sets numbered by position + 1, warm-ups labelled "Warm-up"; drops shown as `↓ 35 × 4` under their set; lb sets keep their own unit; timed set shows duration; tapping a card navigates to `/progress/workouts/<uuid>` (use a `GoRouter` test harness); empty -> "No sets logged yet."; skipped sets omitted.
- [ ] **Step 2: Run** -> FAIL.
- [ ] **Step 3: Implement**, reusing the formatting helpers in `finished_workout_format.dart` and `workout_history_detail_page.dart` where public; do not duplicate private ones, extract to `finished_workout_format.dart` if needed.
- [ ] **Step 4: Run** the new test and `workout_history_detail_page` tests -> PASS.
- [ ] **Step 5: Commit** `feat(train): exercise history tab`.

### Task 5: Entry points

**Files:**
- Modify: `apps/mobile/lib/features/train/active_workout_page.dart` (title `Text` near line 754), `apps/mobile/lib/features/progress/workout_history_detail_page.dart` (`_exerciseCard`, near line 571)
- Test: `apps/mobile/test/train/active_workout_page_test.dart`, `apps/mobile/test/progress/workout_history_detail_page_test.dart` (add cases to existing files)

**Interfaces:**
- Consumes: route `/train/exercises/:id` with `Uri.encodeComponent(definitionUuid)`.

- [ ] **Step 1: Write failing tests:** tapping the exercise name in the active workout card pushes `/train/exercises/<definitionUuid>` and back returns to the workout without losing typed set values; same in the finished-workout card; exercises with null `definitionUuid` stay non-tappable; semantics label "Open <name> history" with button role; 48 dp minimum tap target.
- [ ] **Step 2: Run** -> FAIL.
- [ ] **Step 3: Implement** with `context.push`; keep the existing options (⋯) button untouched.
- [ ] **Step 4: Run** those test files plus `flutter test test/train test/progress` -> PASS.
- [ ] **Step 5: Commit** `feat(train): open exercise history from workouts`.

### Task 6: Docs and full verification

**Files:**
- Modify: `docs/RELEASE.md` (new section "Exercise history and records"), `docs/ROADMAP.md` (one line: implemented in source), spec status line
- Verify: from `apps/mobile`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`

- [ ] **Step 1:** Add RELEASE.md section: "No DB job, no watch change." Device checks: tap name from an active workout and from a past workout; chart range and metric pills; warm-up excluded; drop set raises volume but not heaviest weight; lb exercise; timed exercise; bodyweight exercise; exercise never logged; tablet two columns; dark and light; large text; screen reader reads chart summary and tabs.
- [ ] **Step 2:** Run format, analyze, full tests; fix only what this change broke.
- [ ] **Step 3: Commit** `docs: exercise history and records device checks`.
