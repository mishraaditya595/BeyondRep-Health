# Finished workout page: body map, heart rate, sets and PRs (plan)

Design: `docs/superpowers/specs/2026-12-10-workout-body-map-design.md` (approved; follow it exactly, including the order of sections). Mockups: `/mnt/project-files/workout-body-map/mockup-v3.png` and `details-options.png` (option B). Work from `apps/mobile`. Strict TDD: failing test first for each task, then code, `dart format`, `flutter analyze`, run the touched tests. Kit widgets only (see AGENTS.md); never call a health SDK from a widget. Existing tests to learn the patterns: `test/progress/workout_history_reflection_test.dart`, `set_drops_history_test.dart`, `watch_workout_health_section_test.dart`, `muscle_map_test.dart`, `test/train/exercise_detail_page_test.dart`.

Run commands with: `export FLUTTER_ALLOW_ROOT=1 CI=true PATH=/tmp/claude-0/flutter/bin:$PATH`.

## Task 1: Muscles worked card
- Extract the figure column (`figure(...)` in `MuscleRecoveryCard`) into a shared private/public widget in `lib/features/progress/muscle_map.dart`; no behaviour change (existing `muscle_map_test.dart` and Progress tests stay green).
- Add `WorkoutMusclesCard(session)`: `MuscleRecovery.fromWorkouts([session], session.completedAtUtc!)`; card title "Muscles worked"; two figures; legend "Not worked / Light / Moderate / Heavy" with `theme.fatigueColor`; names by level as in `MuscleRecoveryCard`; one spoken Semantics label ("Muscles worked. Heavy: ...").
- Insert it in `WorkoutHistoryDetailPage._detail` after "Workout details" only when `session.activity == null` and `recovery.groups` is not empty.
- Tests: levels for a bench session; warm-up and unticked sets ignored; drops raise level; custom exercise by group; hidden for a walk and for no completed sets; semantics label; light/dark and 840 dp without overflow.

## Task 2: Workout details layout (option B) and heart rate data
- `OwnWorkoutHealth` (`lib/features/health/domain/own_workout_health.dart`): add `minBpm` and `samples` (`List<({DateTime at, int bpm})>`, in memory only, default empty); `isEmpty` unchanged semantics (samples alone do not make it non-empty).
- `platform_health_reader.dart` (the workout-series read around the HEART_RATE query): fill `minBpm` and `samples` from the same filtered beats (keep the Android own-source filter). Update the fake reader(s) in tests. Add a reader-level test following existing reader tests.
- Details card: Volume, Working sets, Exercises in one row (activities keep their own facts), a divider, then a full-width Active energy row with a heart icon and value + kcal (label "Active energy" on iOS, "Calories" on Android) when health data has energy; omit without it. Remove avg/max/energy from the facts grid.
- Tests: with and without energy, iOS and Android label, activity sessions unaffected.

## Task 3: Heart rate card
- New card "Heart rate" (own file in `features/progress/`) after Muscles worked: a line graph of `samples` (reuse the style/helpers in `lib/core/design/charts/` if suitable, using the heart metric colour; reference lines, start and end time labels), then Low, Avg, High (bpm) using `NsMetricValue` with `NsMetric.heart`, and the "From Apple Health / Health Connect" source line. Avg stays the value already computed by the reader (`averageBpm`); Low = `minBpm`; High = `maxBpm`.
- Hidden when health is null or fewer than 2 samples (fall back to showing no card; do not invent values; never show missing as zero).
- Tests: values, hidden with 0/1 sample, accessible summary label, light/dark/840 dp, 200% text.

## Task 4: How it felt, sets and PR badges
- "How it felt": replace the Edit `TextButton` with a pencil `IconButton` (tooltip/label "Edit how it felt", 48 dp) at the card's top-right; empty state is one tappable "Add how it felt" line; the blocked message stays. Update `workout_history_reflection_test.dart` expectations accordingly.
- PR badges: add a pure function in `lib/features/progress/domain/` (with its own test file) that, given the whole history, one session and one exercise, returns for each completed working set the first earned badge of: "PR weight", "PR 1RM", "PR set", ("PR time" for timed sets), plus all earned kinds for the semantics label. A set earns a kind when it strictly beats every earlier completed working set of the same `definitionUuid` in sessions completed before this one (ties are not PRs; no earlier history means no badge; warm-ups and unticked sets never count; reuse `epleyOneRepMax`, `volumeGrams` and the exercise-performance helpers, no duplicated formulas; unit-safe via grams). Compute inside the page build from `completedWorkoutHistoryProvider` data (already watched), never stored.
- In `_exerciseCard`/`_setRow`, replace the "Best" tag with the badge (`NsTag`), list all sets including warm-ups, timed sets and drops as today; semantics lists all earned kinds.
- Tests: each badge kind, tie, first time, warm-up excluded, timed PR, drops in "PR set" volume, two exercises in one session, semantics label, existing `set_drops_history_test.dart` still green (update where "Best" was asserted).

## Task 5: Docs
- `docs/RELEASE.md`: new section "Finished workout page" with device checks (watch workout shows heart rate card with graph and Low/Avg/High; phone-only strength workout shows Muscles worked but no heart rate; walk shows neither muscles nor sets; PR badges on a set that beats history; drops under sets; pencil edit; light/dark/tablet) and state: phone only, no DB job, no watch change.
- `docs/DESIGN_SYSTEM.md` / `docs/ROADMAP.md`: add one line if they list finished workout contents.
- Finish with `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, full `flutter test`; also `python3 -m unittest discover -s tool -p 'test_*.py'` from the repo root.
