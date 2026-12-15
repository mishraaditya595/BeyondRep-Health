# Logging carries, sleds, strongman, sprints and cardio drills: design

Date: 2026-12-14. Stage 3 of `2026-12-07-catalogue-expansion-design.md`, which said stage 3 "gets its own design". Owner decision 2026-12-14: the rest of the exercise library is done before launch. It reuses the pattern of stage 4 (timed sets) in `docs/superpowers/plans/2026-11-25-training-library-stage-4.md`.

Nothing here is built, deployed or released.

## Why

Every catalogue exercise is logged as reps and weight (`reps_load`) or time (`duration`). You cannot log a farmer's walk ("60 kg each hand for 40 m"), a yoke, a sled push, a weighted plank or farmer's hold ("20 kg for 45 s") or a 40 m sprint. The Free Exercise DB has three groups set aside so far: 19 `stage3` rows in `catalog/coverage/free-exercise-db.json`, 21 strongman and 25 cardio entries. `docs/CATALOG.md` says carries "come with the stage that makes them loggable".

## Goals

1. Log **load plus time** (weighted holds and carries for time) and **load plus distance** (carries, sleds, yoke, sprints) on the phone, with backup, restore and export.
2. Programs containing these exercises back up and restore.
3. History, records, PR badges, recovery and energy show the new sets correctly, without distorting tonnage or the workout headline.
4. Watches and older phone builds stay safe: nothing crashes, nothing is lost silently, an older build that cannot show a release asks to be updated.
5. Catalogue content ships as release 8 (no schema bump) and release 9 (schema 3).

## Non-goals

- No watch logging of these modes in this stage.
- No distance targets in plans ("4 × 20 m"). Distance rows carry sets and rest only.
- No miles or yards; distance is metric only.
- No sprint timing in the logger (the data model accepts seconds next to distance; the phone does not write them yet).
- No bodyweight `reps` mode (`reps_load` with optional load covers it).
- No Health export change; a strength workout stays one summary entry with no distance.
- No change to phone activities (ADR-0018); steady-state cardio stays an activity.

## Approaches

- **A. One generic mode with flexible per-set fields.** Breaks "an exercise's mode never changes"; every display path guesses per set; needs a watch kind and schema bump at once. Rejected.
- **B. Enable `duration_load` and add one new mode, `distance_load` (recommended).** `duration_load` already exists in parser and validator, and the server already accepts `load_grams` with `duration_seconds`. `distance_load` is the only new measure: one set field (`distance_meters`), one migration, one catalogue schema bump.
- **C. Distance as an activity inside a workout.** Sleds and carries are sets with load and rest, not routes. Rejected.

## Design

### 1. Modes, `minAppCatalogSchema` and parser leniency

| Mode | Measure | Load | Status |
|---|---|---|---|
| `reps_load` | reps | required unless bodyweight (current rule) | unchanged |
| `duration` | seconds | none | unchanged |
| `duration_load` | seconds | optional | becomes loggable |
| `distance_load` | metres (seconds optional, not written by the logger) | optional | new |
| `reps` | reps | none | stays unused |

Today an unknown mode in `catalog_parser.dart` throws `CatalogFormatException('shape')` and rejects the whole snapshot, so an older build keeps its cache silently. Therefore:

- **Release 8** (schema 2, min 2): `duration_load`, `reps_load` and `duration` content. Older builds parse `duration_load` and `loggableModes` hides those exercises.
- **Release 9** (schema 3, min 3): every `distance_load` exercise. Older builds get `outdatedApp` and show "Update BeyondRep to get the latest exercises."
- **The stage 3 build** supports schema 3, adds `distance_load`, and becomes **lenient about unknown modes**: such an exercise is hidden like other unknown vocabulary, and templates using it are hidden. Templates with `distance_load` rows are hidden too (no distance prescription yet). A future mode then needs no bump. Recorded as an ADR-0010 amendment.
- **Validator**: `distance_load` in `MODES`; rejected when `minAppCatalogSchema < 3`; rejected in template and program rows.
- Catalogue templates and programs stay `reps_load` and `duration` in this stage.

### 2. Data

- `WorkoutSetEntity.distanceMeters` (`int?`), stable UIDs via `build_runner`, migration test against an old-model fixture. No new plan field (`targetDurationSeconds` serves `duration_load`).
- `WorkoutSetRecord.validate`: distance 1 to 100000; not with reps; seconds and distance may combine; drops need reps; a completed set needs reps, seconds or distance.
- `workouts/domain/exercise_measure.dart`: `ExerciseMeasure { reps, seconds, metres }`, `measureForMode(mode, sets:)` (falls back to the sets when the mode is null), `modeTakesLoad`. Replaces scattered `inputMode == 'duration'` checks.
- Repository `saveSet`: reps measure rejects seconds or distance; seconds rejects reps or distance; metres rejects reps. Required load stays `reps_load` only. Custom exercises accept the four loggable modes.
- Sync: `distance_meters` sent only when non-null, so existing request hashes are unchanged. Snapshot writer, history mapper, restore (`invalid_set_distance`) and export carry it.
- **Server**: one migration `create or replace`s `validate_workout_v1` (copied exactly from its latest body, adding the key, the range check, "set has both reps and distance", and distance in the completed rule) and `validate_program_workouts` (input modes widened to the four loggable modes). Volume and weighted-set rules unchanged.
- Restore across versions: old payloads restore unchanged; a newer payload on an older build is refused (`unsupported_field`), as in stage 4, so **every TestFlight and Android install updates** before cross-device use.
- Program payload decoder accepts the four modes; new contract fixture; Python mirrors widened.
- Display: "40 m" below 1000 m, "1.5 km" from 1000 m (`formatSetDistance`). No distance unit setting.

### 3. Logger, targets, display, volume, records, recovery, energy

- `SetEditorTile` takes a measure and `showsLoad`. `duration_load` row: load and seconds with a "Start timer" button under the row; `distance_load` row: optional load and whole metres ("m"). Messages: 'Enter the metres.', 'Metres must be a whole number.'. Previous text "20kg · 45 s", "60kg · 20 m". No drops. `_chooseEffort` and `_changeKind` must keep `distanceMeters` (tested).
- Targets: `duration_load` rows default to 3 × 30 s; `distance_load` rows are sets only ("3 sets").
- Custom exercise Tracking adds 'Weight and time' and 'Distance'.
- History: "20 kg × 45 s", "60 kg × 20 m", "20 m", "20 m in 4 s".
- Volume: carries and sleds add nothing to tonnage; an all-sled workout headline falls back to time.
- Working sets count reps, seconds or distance sets. Recovery counts each carry set as one set.
- Energy tuning volume key `'<exercise>|metres'`.
- Records: `ExerciseKind.distance`; longest distance, most in a workout, heaviest load; 'PR distance' badge; the weight PR covers loaded time and distance sets.

### 4. Watches

No contract or watch code change: `watch_link/v1` kinds are `["reps","duration"]` and reject unknown values. The phone leaves `duration_load` and `distance_load` exercises out of watch plans (a plan left empty is dropped), the recent list, and phone-owned session state; a watch command for a left-out set gets `not_allowed`.

### 5. Health export

No change; a test pins that a strength workout with sled sets exports with no distance.

### 6. Catalogue

Schema mode enum adds `distance_load`. Content tests: `TEMPLATE_MODES = {reps_load, duration}`; every `distance_load` exercise is in a schema 3 release. Coverage: new outcome `activity` (needs a note) for steady-state cardio; categories `strongman` and `cardio`. Conventions: category `carry` for carries, `conditioning` for sleds, sprints and drills; equipment outside the vocabulary is `other` with the first cue naming it; carry load is recorded per hand for two-implement carries and as the total for a single implement (trap bar, frame, yoke, sandbag, Zercher bar); each carry's cue says which.

Rough counts: release 8 about 28 exercises (`duration_load` holds, timed conditioning, strongman `reps_load`); release 9 about 22 `distance_load` exercises (carries, sleds, sprints, rowing machine).

### 7. Deploy order

1. Merge the server PR; the owner runs `supabase-database` **before** any app build from the phone PRs.
2. Build the phone PRs into one app build; **update every TestFlight and Android install** before cross-device use.
3. Publish release 8 after that build is with testers.
4. Publish release 9 only when every install runs the stage 3 build.

## Product defaults (the owner can disagree)

1. Load is optional for `duration_load` and `distance_load`.
2. Distance is metric only; max 100 km per set.
3. Seconds next to distance are accepted in data but not written by the logger.
4. No distance targets in plans.
5. `duration_load` rows default to 3 × 30 s.
6. Carries and sleds add nothing to tonnage; each set counts as one set for recovery.
7. The weight PR covers loaded time and distance sets; new 'PR distance' badge.
8. The watches leave these exercises out.
9. Health export unchanged.
10. Release 8 (schema 2) and release 9 (schema 3) are split.
11. Carry load is recorded per hand for two-implement carries and as the total for a single implement (trap bar, frame, yoke, sandbag, Zercher bar); each carry's cue says which.
12. Sprints use `distance_load`; steady-state cardio is an `activity` outcome, not a catalogue exercise.
13. Catalogue templates and programs stay `reps_load` and `duration` only.
14. Older builds refuse backups and programs with the new data, so every install must update (as in stage 4).

## Delivery

| PR | Scope |
|---|---|
| 1 | Server migration, pgTAP, program contracts and Python mirrors, sync docs |
| 2 | Phone data layer (inert): measure helper, ObjectBox field and migration test, validation, repository, outbox, restore, export, program payload |
| 3 | Read side and watches: history, records, badges, energy, working-set and tonnage pins, watch omission |
| 4 | Logger UI, targets, custom tracking, parser schema 3 and leniency, loggable modes, docs |
| 5 | Catalogue tooling, coverage, release 8 |
| 6 | Release 9 `distance_load` content (schema 3), publish only after every install updates |

## Review focus

1. No silent data loss: `_chooseEffort` and `_changeKind` keep distance; restore round trip; outbox hash unchanged without the field.
2. Server copy fidelity: both function bodies match their source apart from the listed lines; revoke kept.
3. Older builds: release 8 parses on schema 2 builds; release 9 gives `outdatedApp`.
4. Watches never receive a new-mode exercise.
5. Tonnage, headline and Health export unchanged for carry and sled sets.
6. Parser leniency hides only the affected exercise or template, never the snapshot.
