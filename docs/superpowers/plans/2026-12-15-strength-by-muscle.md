# Strength by muscle in Trends Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox syntax.

**Goal:** Replace the Progress "Strength trend" card with a monthly, per-muscle strength section inside the Trends card.

**Architecture:** A pure domain function groups each exercise's monthly best load by primary muscle; a new kit multi-line chart draws it; a section widget in `training_trends_card.dart`'s folder owns selection state and the all-muscles sheet.

**Tech Stack:** Flutter, Riverpod, existing design kit.

**Spec:** `docs/superpowers/specs/2026-12-15-strength-by-muscle-design.md`

## Global Constraints

- Kit only (`NsChip`, `showNsSheet`, `NsMultiSelectField`-style sheet); no raw `ChoiceChip`, `showModalBottomSheet`, `SnackBar`. Colours only from `BeyondRepPalette`.
- No user-visible "plan"/"readiness" wording. Loads are logged values, never an estimated 1RM.
- Test first. Format, analyze and `flutter test` before handoff.

## Review Focus

- Month with no workout for a muscle: null, not 0, dotted bridge.
- Muscle logged in one month only: not eligible, "Not enough data".
- New exercise first appearing mid-window: no change until its second month.
- Custom exercise without muscle snapshot: counts via its group.
- Zero-load and bodyweight sets add no point.

---

### Task 1: Domain `muscleStrength`

**Files:** Create `lib/features/progress/domain/muscle_strength.dart`; modify `workout_history_models.dart` (add `muscles` to `ExerciseStrengthTrend`); Test `test/progress/muscle_strength_test.dart`.

**Interfaces:** Produces `List<MuscleStrength> muscleStrength({required DateTime today, required Iterable<WorkoutSessionRecord> sessions, int? bodyGrams})` returning all 17 muscles in `muscleDisplayOrder`. `MuscleStrength{String muscle; List<double?> percent (6 months); List<MuscleExerciseChange> exercises; int entries; bool get hasTrend; double? get latestPercent}`; `MuscleExerciseChange{String name; int firstGrams; int latestGrams; double? percent; int months}`.

- [ ] Failing tests: percent null for a gap month; baseline month 0.0; one-month muscle `hasTrend` false; two exercises in one muscle average; secondary muscle not counted; fallback group; entries ordering input; warm-ups excluded.
- [ ] Implement (add `muscles` list per exercise key in `calculateWorkoutHistory`).
- [ ] Run `flutter test test/progress/muscle_strength_test.dart`: PASS.

### Task 2: Kit `NsMultiLineChart` and series colours

**Files:** Create `lib/core/design/charts/multi_line_chart.dart`; modify `beyondrep_theme.dart`, `metric_colors.dart` (`Color seriesColor(int i)`); Test `test/design/multi_line_chart_test.dart`.

**Interfaces:** `NsMultiLineChart({required List<NsLineSeries> series, required List<String> labels, required String semanticsLabel, double height})`; `NsLineSeries{Color color; List<double?> values}`; gaps between recorded points drawn dotted.

- [ ] Failing widget test: renders, semantics label, no throw with all-null / single point series.
- [ ] Implement painter; run test.

### Task 3: Section in Trends, remove old card

**Files:** Create `lib/features/progress/muscle_strength_section.dart`; modify `training_trends_card.dart` (replace the weekly "Strength change" graph with the section, keep the weight-vs-strength insight), `progress_page.dart` (delete `_strengthTrend`, dropdown, unit toggle state; unit from latest loaded set); Tests `test/progress/muscle_strength_section_test.dart`, update `progress_page_widget_test.dart`, `training_trends_card_test.dart`.

- [ ] Failing widget tests: default top 4 chips selected; tap toggles; sheet lists 17 with "Not enough data"; empty state message; same under dark theme; Weekly tab shows the same monthly section.
- [ ] Implement; fix affected existing tests.
- [ ] `dart format`, `flutter analyze`, `flutter test`; RELEASE.md device-check row; ROADMAP note.
