# Non-training exercises and catalogue release 7 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, under strict superpowers:test-driven-development (failing test first for every behaviour). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Non-training (`mobility`) catalogue exercises that log seconds as warm-up sets and never count as training (PR 1), plus catalogue release 7 (new-muscle exercises, stretching coverage, Warm-up, foam-roll and balance moves) (PR 2).

**Architecture:** Non-training is the catalogue category `mobility`, permanent per ID (lock `nonTraining`). Its sets are written as `kind: warmup` with no load or RPE, which every analytic, the server and the watches already exclude. Four session-level and definition-level consumers get explicit rules. No migration, no ObjectBox model change, no contract change.

**Spec:** `docs/superpowers/specs/2026-12-14-non-training-exercises-design.md`. Also read `docs/CATALOG.md`, `AGENTS.md`, and for UI `docs/DESIGN_SYSTEM.md`.

## Global Constraints

- `mobility` means non-training: mode `duration`, empty `primaryMuscles` and `secondaryMuscles`, optional `targetMuscles` (0 to 3). Only mobility rows may use muscle group `Full body` or carry `targetMuscles`.
- Display label `'Mobility'`. `ExerciseRecord.isNonTraining => isBuiltIn && movementCategory == 'Mobility'`.
- Non-training sets are always `kind: warmup`, with `loadGrams`, `rpe` and drops empty. Non-training session snapshots have `muscleSnapshot: ''` and empty muscle lists.
- No change to `contracts/`, `supabase/migrations/` (except the generated release 7 migration), ObjectBox entities or `objectbox-model.json`.
- Release 7: schema 2, `minAppCatalogSchema` 2. Never edit a generated migration. `legacy.json` is never edited.
- No copied Free Exercise DB text.
- Kit components only. Guard tests must pass; no user-visible "plan" or "readiness" wording.
- Agents never deploy or merge.

---

## PR 1: Non-training exercises (app)

### Task 1: Schema and validator rules for mobility exercises

**Files:** `catalog/schema/catalog.schema.json`, `scripts/catalog_validate.py`, `tool/test_catalog_validate.py`.

- [ ] Failing tests: mobility without muscles valid; mobility rejects primary or secondary muscles; mobility must be duration; training exercise still needs a primary; `targetMuscles` only on mobility, at most three and known; `Full body` only on mobility; `foam_roller` accepted; a template cannot use a mobility exercise.
- [ ] Implement. `python3 -m unittest tool.test_catalog_validate tool.test_catalog_migrations` (releases 1 to 6 still validate).
- [ ] Commit `feat(catalog): schema and validator rules for non-training exercises`.

### Task 2: Lock records non-training IDs; permanence check

**Files:** `scripts/catalog_build.py` (`lock_entry`), `scripts/catalog_validate.py` (`_check_lock`), `tool/test_catalog_build.py`, `tool/test_catalog_migrations.py`, `tool/test_catalog_validate.py`.

- [ ] Failing tests: lock entry records non-training IDs; training ID cannot become mobility; mobility ID cannot become training; old lock entries without the key.
- [ ] Implement. Commit `feat(catalog): lock non-training status per exercise id`.

### Task 3: Content-rule tests ready for mobility content

**Files:** `tool/test_catalog_content.py`.

- [ ] Rule tests that pass vacuously now and are proven by bad fixtures: primary count (training 1 to 3, mobility 0); mobility exercises are timed with no muscles; `targetMuscles` only on mobility and required on stretches and foam-roller moves; `Full body` only on mobility; foam-roller names match equipment; templates do not use mobility exercises; extended `OUTCOME_CLAIM`.
- [ ] Commit `test(catalog): content rules for non-training exercises`.

### Task 4: Parser, models and vocabulary pins

**Files:** `catalog_parser.dart`, `catalog_models.dart`, `exercise_choices.dart` (`_equipmentLabels`), `test/catalog/catalog_parser_test.dart`, `catalog_fixtures.dart`, `tool/test_catalog_content.py`.

- [ ] Failing tests: mobility duration row with no muscles is active and `nonTraining`; listed muscles dropped; mobility `reps_load` hidden; non-mobility row with no primary still hidden; `targetMuscles` parsed, unknown names dropped, non-list rejects with `shape`; `Full body` and `foam_roller` accepted; unknown keys ignored; old-rules regression (pre-change hide rule hides mobility rows, snapshot accepted). Python: group and equipment lists agree across schema, parser and labels.
- [ ] Commit `feat(catalog): parse non-training exercises and target muscles`.

### Task 5: Choices, search and filter model

**Files:** `workout_library_models.dart`, new `workouts/domain/non_training.dart`, `exercise_choices.dart`, `exercise_filter.dart`, tests, `tool/test_catalog_coverage.py` (query port).

- [ ] Failing tests: `nonTraining` from catalogue and local Mobility built-in; never for custom; "hamstrings" finds a hamstring stretch via `targetMuscles`; "mobility" finds non-training rows; `Foam roller` label; `ExerciseFilter(mobility: true)` keeps only non-training rows; a group excludes them.
- [ ] Commit `feat(catalog): non-training choices, search and filter`.

### Task 6: Logging rules in the engine and repository

**Files:** `objectbox_live_workout_engine.dart` (`_putSession`), `objectbox_workout_repository.dart` (`addExercise`, `saveSet`, `swapExercise`), `active_workout_state.dart`, tests.

- [ ] Failing tests: starting with a Mobility definition gives planned sets `warmup` and blank snapshots; `saveSet` normalises a working loaded set to `warmup` with no load, RPE or drops; exact retry is a no-op; `addExercise` blanks snapshots; training to non-training swap throws; outbox payload has `kind: warmup` and no muscles.
- [ ] Commit `feat(workouts): non-training sets are saved as warm-ups`.

### Task 7: Session-level measures

**Files:** `non_training.dart`, `training_load.dart`, `health_overview.dart`, `energy_tuning.dart`, `training_insights.dart`, tests (plus regression tests in recovery, history summary, session stats and exercise performance).

- [ ] Failing tests: stretch-only session adds no load; mixed session minutes exclude warm-up seconds; overlapping outside workout merges into a stretch-only session and adds no load (review decision 2026-12-14); energy tuning ignores stretch-only sessions; insights' first workout skips them.
- [ ] Commit `feat(health): non-training sessions add no training load`.

### Task 8: Better fit and swap

**Files:** `plan_fit.dart`, `exercise_swap.dart`, tests.

- [ ] Failing tests: a plan with a Warm-up or a stretch row has the same recovery and `totalSets` as without; only non-training rows returns null; a plank's candidates exclude stretches; a stretch's candidates are stretches, first by target muscle.
- [ ] Commit `feat(train): keep non-training exercises out of plan fit and swaps`.

### Task 9: UI: filter chip

**Files:** `exercise_filter_bar.dart`, `exercise_catalog_page.dart`, `exercise_picker_sheet.dart`, tests.

- [ ] Failing widget tests: "Warm-up & mobility" chip after Core, exclusive with groups; Legs hides a stretch; "Foam roller" in equipment menu; rows show "Mobility"; no overflow at 200 percent text.
- [ ] Commit `feat(train): warm-up and mobility filter`.

### Task 10: UI: active workout card

**Files:** `active_workout_page.dart`, tests.

- [ ] Failing tests: timer and seconds only; badge "1" not "W"; options sheet without Set type, Load unit, Effort or Add a drop; completing saves `warmup` with no effort prompt.
- [ ] Commit `feat(train): log non-training exercises in seconds only`.

### Task 11: UI: exercise page and history

**Files:** `exercise_detail_page.dart`, `exercise_summary_section.dart`, `exercise_history_tab.dart`, `workout_history_detail_page.dart`, `non_training.dart` (`looksNonTraining`), tests.

- [ ] Failing tests: "Stretches: Hamstrings" and the muted line, no records or chart; history rows "Set 1 · 0:45" with and without a definition; a normal exercise's warm-ups still show "Warm-up".
- [ ] Commit `feat(train): show non-training exercises without records`.

### Task 12: Watches

**Files:** `watch_snapshots.dart`, Swift `WorkoutTemplate.swift` and tests, Kotlin `WorkoutTemplate.kt` and tests.

- [ ] Failing tests: a Mobility plan row sends all sets `warmup` and no `muscle`; recent list leaves it out; snapshots still validate (`python3 -m unittest tool.test_protocol_contract`); watch-added set on an all-warm-up exercise is `warmup`, after a working set `working`.
- [ ] Commit `feat(watch): non-training rows stay warm-up sets`.

### Task 13: Docs

**Files:** `docs/adr/0026-non-training-exercises.md`, `docs/CATALOG.md`, `docs/SYNC_PROTOCOL.md`, `docs/HEALTH_DATA.md` (if it describes training-load minutes), `docs/ROADMAP.md`, `docs/RELEASE.md` (device rows).

- [ ] Run format, analyze, full `flutter test`, the tool suite. Commit `docs: non-training exercises (ADR-0026)`.

---

## PR 2: Release 7 content

### Task 14: Coverage map for stretching

**Files:** `catalog/coverage/free-exercise-db.json`, `tool/test_catalog_coverage.py`, `catalog/README.md`, `catalog/PROVENANCE.md`.

- [ ] Failing tests first: complete coverage (841 rows, `stretching` 123); `deferred` outcome replaces `stage2`; only the tibialis row is deferred; stretching rows land on mobility unless borderline with a note; SMR rows use the foam roller (listed exceptions).

### Task 15: New-muscle training exercises

- [ ] Remove the exemption first and watch `test_every_muscle_is_well_covered` fail. Add the exercises (spec §8(a)), at least 5 primary each. Commit `feat(catalog): adductor, neck and hip flexor exercises`.

### Task 16: Mobility content

- [ ] Failing test first: `builtin.v1.warm-up`. Add `catalog/exercises/mobility.json` with stretching, foam-roll, balance and original rows. Commit `feat(catalog): warm-up, stretches, foam roll and balance moves`.

### Task 17: Review sheet, publish and docs

- [ ] Owner review sheet (project file, borderline rows first). `python3 scripts/catalog_build.py publish --timestamp <later than newest migration> --published-at <ISO>Z`. Docs (`CATALOG.md`, `RELEASE.md` with the `muscle_vocabulary_v2` deploy-order row, `ROADMAP.md`). Run the tool suite and full `flutter test`. Commit `feat(catalog): publish release 7`.
