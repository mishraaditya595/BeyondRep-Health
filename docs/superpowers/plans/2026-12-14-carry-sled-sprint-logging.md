# Carry, sled and sprint logging Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task by task, under strict superpowers:test-driven-development (failing test first for every behaviour). Steps use checkbox (`- [ ]`) syntax.

**Goal:** Log load plus time (`duration_load`) and load plus distance (`distance_load`) sets on the phone, back them up and restore them, show them correctly, keep the watches and older builds safe, and publish catalogue releases 8 and 9.

**Architecture:** One new set field, `distance_meters`, used everywhere stage 4 added `duration_seconds`. One shared `ExerciseMeasure` helper replaces the scattered `inputMode == 'duration'` checks. One new migration replaces two validators. The phone keeps new-mode exercises off the watch link. The catalogue parser becomes lenient about unknown modes, at schema 3.

**Spec:** `docs/superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md`.

## Global Constraints

- Never merge into main. Agents never deploy or apply migrations.
- Never edit an old or generated migration. Write one new file, `supabase/migrations/<timestamp later than every existing migration>_distance_sets_and_carry_modes.sql`.
- Mode IDs are permanent; never change an existing catalogue exercise's mode.
- ObjectBox: stable UIDs from `build_runner` only, with a migration test against an old-model fixture.
- Synthetic data only; the repository is public. Never copy Free Exercise DB text.
- Payload key `distance_meters` (integer 1 to 100000), sent only when non-null. Dart `distanceMeters`.
- Copy: 'Weight and time', 'Distance', 'Enter the metres.', 'Metres must be a whole number.', 'PR distance', header "m".
- Standard checks: `cd apps/mobile && dart format --output=none --set-exit-if-changed lib test && flutter analyze && flutter test`; `python3 -m unittest discover -s tool -p 'test_*.py'`; pgTAP where PostgreSQL is available, else "not run, CI runs it".

---

## PR 1: server and contracts

### Task 1: pgTAP for distance sets (failing)

Create `supabase/tests/workout_distance_sets.test.sql` (modelled on `workout_timed_sets.test.sql`). Cases: completed working set `{distance_meters: 20, load_grams: 60000}` accepted; no load accepted; with `duration_seconds: 4` accepted; `0`, `100001`, `1.5`, `"20"`, `-5` raise 'invalid set distance'; reps with distance raises 'set has both reps and distance'; a completed set with no reps, seconds or distance raises the new completed-set message; a distance-only workout stores NULL volume (never a fictional zero, `docs/CLOUD_SYNC.md`); stage 4 timed payloads and rep payloads still accepted; bodyweight distance set with load 0 accepted.

### Task 2: Workout validator migration

Copy the `validate_workout_v1` body exactly from its latest definition (`20261210120000_require_recorded_load_for_weighted_sets.sql`, check for anything newer). Change only: allowed key `distance_meters`; range check (JSON number, integer text, 1 to 100000) else 'invalid set distance'; reps with distance gives 'set has both reps and distance'; completed rule accepts reps, seconds or distance with the message 'completed set needs reps, duration or distance and time'. Keep grants/revokes. Diff against the source. Commit `feat(db): accept distance on workout sets`.

### Task 3: Program validator, contracts and Python mirrors

Append `validate_program_workouts` copied exactly from its latest definition (`20261130100000_program_routine_v2.sql` or newer), widening `input_mode` to `('reps_load','duration','duration_load','distance_load')`. pgTAP in `program_routine_v2.test.sql` (or a new file): a program with a `duration_load` row (`target_duration_seconds: 30`) and a `distance_load` row (sets and rest only) accepted; `"timed"` rejected. Add `contracts/program_backup/v2/fixtures/valid/carry_and_sled_rows.json`; widen `tool/test_program_backup_contract.py` and `tool/test_program_backup_v2_contract.py`. Commit `feat(db): back up programs with carry and sled exercises`.

### Task 4: Docs for PR 1

`docs/SYNC_PROTOCOL.md` (set rules, omission rule, program input modes, older-build refusal), `docs/RELEASE.md` (section "Carry and sled sets (server)" with the deploy-order row). Commit `docs(sync): distance sets and new program modes`.

## PR 2: phone data layer (inert)

### Task 5: Measure helper
`workouts/domain/exercise_measure.dart` + test: `measureForMode`, set fallback when mode is null, `modeTakesLoad`.

### Task 6: Model, ObjectBox and migration test
`WorkoutSetEntity.distanceMeters`; `WorkoutSetRecord` field, `copyWith`, `validate`; regenerate `objectbox.g.dart` and `objectbox-model.json`; fixture `test/workouts/fixtures/objectbox_pre_distance.g.dart` copied **before** regenerating; `objectbox_distance_migration_test.dart` modelled on `objectbox_duration_migration_test.dart`.

### Task 7: Repository enforcement
`saveSet`, custom exercise mode check, `planItemsFromRows`, `savePlan`, program repository `_checkRow`/`_isTimed`, using `measureForMode`. Tests per measure; plan rows for `distance_load` reject seconds or reps targets; `duration_load` rows accept seconds targets.

### Task 8: Outbox, restore, export, snapshot writer
`distance_meters` only when set; unchanged request hash for sets without it; local mirror rejects reps with distance; restore keeps it and rejects bad values with `invalid_set_distance`; export passes it through; snapshot writer and history mapper keep it.

Decoder level: store a decoder level (an integer this build raises whenever its decoders accept more) with the workout and program restore cursors/prefs, per account. On the first pull after the stored level is lower than the build's, clear decode-type pauses once, then store the new level: for programs an `invalid_change` block (the existing `newer_schema` lift stays), for workouts a decode block such as `unsupported_field` or an `invalid_*` code. Never clear conflict state (conflict versions, blocked uploads, conflict review entries). The pull then re-fetches from the unchanged cursor, so the page an older build refused is read again. Tests: a workout restore paused with `unsupported_field` and a program restore paused with `invalid_change` at the old level both resume after the level rises and import the distance set or `distance_load` program; a second pull at the same level does not clear a new pause; a conflict block and its versions are untouched; the cursor is not advanced by the clear.

### Task 9: Program payload
Decoder accepts the four loggable modes; `"timed"` still `invalid_change`; round trip. A well-formed but unknown `input_mode` string (lowercase letters and underscores, not one of the four and not the known-invalid `"timed"` or `"reps"`) is classified as `newer_schema`, not `invalid_change`, so the existing upgrade path (`clearNewerSchemaBlock`) lifts it when a later build adds the mode; a non-string, empty or mixed-case mode stays `invalid_change`. Tests for each class. Move the fixture `contracts/program_backup/v2/fixtures/valid_server_only/carry_and_sled_rows.json` to `valid/` once the phone decoder accepts it, and update the hard-coded path in `tool/test_program_backup_v2_contract.py` (`test_input_modes`, line 101) in the same commit.

## PR 3: read side and watches

### Task 10: History displays — `formatSetDistance` ('40 m', '999 m', '1 km', '1.5 km'); rows "60 kg × 20 m", "20 m", "20 kg × 45 s", "20 m in 4 s", lb when `inputUnit` is lb.
### Task 11: Performance, records, badges and summary — `ExerciseKind.distance`, longest distance, best session distance, heaviest load, `PrKind.distance` 'PR distance', summary tiles.
### Task 12: Energy and pins — energy volume key `'<exercise>|metres'`; distance sets count as working sets; tonnage 0; recovery counts one set; all-sled headline shows time; Health export has no distance.
### Task 13: Watch omission — plans, recent list (definitions map), phone session state and `current_set_id`, `not_allowed` for commands on left-out sets; snapshots still validate (`python3 -m unittest tool.test_protocol_contract`); docs `contracts/watch_link` README and `docs/WEARABLES.md`.

## PR 4: logger UI, catalogue parser and docs

### Task 14: SetEditorTile and logger — measure rows, timer button for `duration_load`, metres field, messages, previous text and "Use previous", no drops, **warm-up toggle and effort choice keep the metres**.
### Task 15: Targets — `duration_load` defaults to 3 × 30 s; `distance_load` sets only, labelled "3 sets"; targets sheet hides reps and seconds for metres.
### Task 16: Custom exercises and labels — Tracking offers 'Reps and weight', 'Time', 'Weight and time', 'Distance'; detail page labels.
### Task 17: Parser, schema 3, leniency, loggable modes — schema 3 with `distance_load` parses; unknown mode hides that exercise and its templates; template with a `distance_load` row hidden; `minAppCatalogSchema: 4` gives `outdatedApp`; `loggableModes` has four modes.
### Task 18: Docs — ADR-0010 amendment, `CATALOG.md`, `HEALTH_DATA.md`, `RELEASE.md` (device checks, "Update every TestFlight and Android install"), `ROADMAP.md`.

## PR 5: tooling and release 8

### Task 19: Tooling — schema mode enum, validator (`distance_load` needs min schema 3; no template rows), content tests (`TEMPLATE_MODES`), coverage (`activity` outcome with note, `strongman`, `cardio` categories, counts).
### Task 20: Release 8 content — about 28 exercises (`duration_load` holds, timed conditioning, strongman `reps_load`), coverage rows (19 `stage3` rows resolved, strongman and cardio rows), publish with schema 2, docs.

## PR 6: release 9 (after every install updates)

### Task 21: About 22 `distance_load` exercises (carries, sleds, sprints, rowing machine), publish with `--schema-version 3 --min-app-schema 3`, RELEASE.md row (older build shows the update notice).
