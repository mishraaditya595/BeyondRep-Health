# Non-training exercises and catalogue release 7: design

Date: 2026-12-14. Stage 2, part two of `2026-12-07-catalogue-expansion-design.md`. It follows part one, `2026-12-08-custom-exercise-muscles-design.md`, which put adductors, neck and hip flexors in source. Owner decision 2026-12-14: the rest of the exercise library is done before launch.

Nothing here is built, deployed or released. File and function references are to `main` at `49dac0e`.

## Why

Owner decisions:

- 2026-12-07 spec: a timed Warm-up exercise, "time only, no reps, no load, no volume". Non-training exercises use `duration` mode, need no muscles, and are left out of the recovery map, training load and volume.
- 2026-12-14: this lands before launch, together with release 7. Release 7 also gives the three new muscles their exercises.

Today the app cannot hold a non-training exercise safely:

- The catalogue requires a primary muscle on every exercise (`catalog.schema.json`, `primaryMuscles.minItems: 1`).
- The phone hides any exercise left without one: `_exercise()` in `catalog_parser.dart` sets `hidden = ... || primary.isEmpty || ...`.
- If such an exercise were logged, it would be counted as training in most places (see Findings).

## Goals

- Mark a catalogue exercise as **non-training** (warm-up, stretch, foam roll, balance drill, non-training isometric hold). It is always `duration`, has no muscles, and its sets never reach recovery, training load, energy, volume, working-set counts, records or strength trends.
- This holds after the catalogue changes, after a restore on another device, on the watches, and on older app builds.
- Add a built-in timed **Warm-up** exercise.
- Release 7 content:
  - Each of `adductors`, `neck` and `hipFlexors` is primary in at least 5 active exercises, and the exemption in `tool/test_catalog_content.py` is removed.
  - The Free Exercise DB `stretching` category (123 rows) is mapped in the coverage file.
  - Warm-up, foam-roll and balance moves are added.
- No server migration, no ObjectBox model change and no sync or watch contract change.
- No `minAppCatalogSchema` bump.

## Non-goals

- No custom (user-made) non-training exercises. The custom form keeps requiring a primary muscle.
- No catalogue templates or programs that use non-training exercises in release 7.
- No change to Health export. A stretch-only session is saved to HealthKit or Health Connect like any BeyondRep workout.
- No distance, carry or weight-for-time logging (stage 3, `2026-12-14-carry-sled-sprint-logging-design.md`).
- No retagging of existing exercises with the new muscles.
- No copied text from Free Exercise DB.

## Findings: how exercises and sets flow today

### Catalogue to phone

**Parser** (`catalog_parser.dart`, `_exercise`): vocabularies are lenient. An unknown list value is dropped. An unknown scalar (category, muscle group), a blank name, no primary muscle or no equipment hides only that exercise, and templates that use it are hidden too. `mobility` is already in `_categories` and in the schema, and is unused. `categoryLabel('mobility')` is `'Mobility'` (`exercise_choices.dart`).

**Pickers**: `buildExerciseChoices` offers only `loggableModes = {'reps_load', 'duration'}`.

**Copy into the account** (`ObjectBoxWorkoutLibraryRepository.materializeCatalogExercise`): stores the display fields, `movementCategory` (the label, for example `'Mobility'`), `inputMode` (never changed) and the muscles after `validMuscles()`. `syncCatalogDefinitions` refreshes stored built-ins of an older release.

**Session snapshot** (`ObjectBoxLiveWorkoutEngine._putSession`, `ObjectBoxWorkoutRepository.addExercise`): `WorkoutExerciseEntity` copies `nameSnapshot`, `muscleSnapshot` (the coarse group), equipment and primary and secondary muscle snapshots. It stores **no category and no mode**; the mode is read from the definition through `definitionUuid`.

**Sync payload** (`ObjectBoxWorkoutOutbox`): exercise `id`, `name`, `muscle`, `equipment`, `position`, optional `primary_muscles` and `secondary_muscles`, and `sets`; each set includes `kind` (`working` or `warmup`). **No definition id is sent.** Restored and watch-imported exercises are written by `writeCompletedSnapshot` (`completed_snapshot_writer.dart`) **with `definitionUuid` null**, so anything derived from the definition is lost after a restore or a watch import. Only per-set and snapshot fields survive.

**Server** (`validate_workout_v1`, latest body in `20261210120000_require_recorded_load_for_weighted_sets.sql`): accepts an empty `primary_muscles` array, rejects non-empty `secondary_muscles` with an empty primary, accepts an empty `muscle` string, accepts timed `warmup` sets, and counts only `kind = 'working'` completed sets into `working`, `loaded` and `volume`.

**Program backup** (ADR-0017): exercise snapshots carry `movement_category`, `is_built_in` and muscle arrays; empty arrays are fine. Program restore recreates the definition with `movementCategory` and `isBuiltIn`.

### Every place that counts sets or exercises

"Wrong today?" means: would a stretch logged as `working` timed sets with a muscle group (for example "Legs") be counted?

| Consumer | File / function | Filter today | Wrong today? |
| --- | --- | --- | --- |
| Recovery map, Progress card, widget and watch recovery | `muscle_recovery.dart` `MuscleRecovery.fromWorkouts` | completed working sets; coarse path when no primary | Yes |
| Training load and energy drain | `training_load.dart` `loadSessions` / `_minutesOf` | session wall minutes × RPE of working sets | Yes |
| Energy tuning | `energy_tuning.dart` | sessions: any completed. Volumes: working sets | Yes |
| Sleep and resting-HR after training | `training_insights.dart` | working sets per day, `firstWorkout` from any session | Yes |
| Progress summary, strength trends, volume | `workout_history_models.dart` | working sets | Yes (set counts) |
| Bodyweight volume | `bodyweight_volume.dart` | working sets with reps | No |
| Live stats strip, workout body map | `session_stats.dart` | working | Yes |
| Records and PR badges | `exercise_performance.dart`, `set_pr_badges.dart` | working | Yes |
| "How hard was that?" | `active_workout_page.dart` | skips warm-up | Yes |
| Better fit today | `plan_fit.dart` `planRecoveryOf` | definition primaries, else group | Yes |
| Swap suggestions | `exercise_swap.dart` | same mode; same group | Yes |
| Watch plan snapshot | `watch_snapshots.dart` `_planJson` | sets hard-coded `'working'` | Yes |
| Watch recent exercises | `_recentExercises` | all | Yes |
| Watch-added set | Swift `WorkoutTemplate.addSet`, Kotlin `WorkoutTemplate.addingSet` | new set `"working"` | Yes |
| Server stored totals | `validate_workout_v1` | working | Yes |
| Week count, workout time, calendar, streak | `progress_overview.dart` | sessions, wall time | Counted (see defaults) |

Almost everything already filters on `kind == working`. The exceptions are three session-level measures and three definition-based features.

## Approaches

1. **Catalogue category `mobility` means non-training, and its sets are logged as warm-up sets (recommended).** The set's `kind` is already stored on the phone, in the sync payload, on the server, in restore and in export, and almost every analytic already ignores warm-ups. No contract, server or ObjectBox change. Cost: a stretch's sets are stored as "warm-up"; older builds and restored history label them "Warm-up", which is honest.
2. **An explicit `training: false` flag** on the payload exercise and on `WorkoutExerciseEntity`. Needs a server migration, the `watch_link/v1` schema, both watch builders, an ObjectBox change. Rejected: more surface for the same guarantee.
3. **Derive at read time from the definition's category.** Lost after a restore or watch import. Rejected.
4. **Empty muscles only.** Set counts, load and volume would still count it. Kept only as a second guard.

Category: reuse `mobility` (already in schema, parser and labels, unused). Its meaning becomes fixed: `mobility` means non-training, permanently per ID.

Display-only muscles: a new optional `targetMuscles` (0 to 3, vocabulary names, `mobility` only), used for search and the exercise page; never stored on definitions, snapshotted or synced. `secondaryMuscles` is rejected because `validMuscles` and the server reject secondary muscles without a primary, and secondaries carry training meaning.

## Design

### 1. Catalogue format

**Schema** (`catalog/schema/catalog.schema.json`): `muscleGroup` gains `"Full body"`; `equipment` gains `"foam_roller"`; `exercise.properties.targetMuscles` = array, unique, max 3, items muscle; `primaryMuscles` loses `minItems` at property level and the exercise gains an `if category == mobility then (mode duration, no primary or secondary) else (primary minItems 1, group not Full body, no targetMuscles)` rule. Releases 1 to 6 still validate because none uses `mobility`.

**Validator** (`scripts/catalog_validate.py`): a template prescription may not use a `mobility` exercise; lock permanence through a new per-release `nonTraining` list in `releases.lock.json` (an ID locked as non-training must stay `mobility`, an ID locked as training must never become `mobility`; old entries without the key mean none). Error: `"{id}: non-training status changed; use a new id"`.

**Build** (`scripts/catalog_build.py`): `lock_entry` writes `"nonTraining": sorted(mobility ids)`; `tool/test_catalog_migrations.py` tolerates old entries without it.

**Phone parser**: `_muscleGroups` += `'Full body'`, `_equipment` += `'foam_roller'`; optional `targetMuscles` (must be a list, unknown names dropped); for `mobility` primary and secondary are forced empty and the exercise is hidden unless `mode == 'duration'`; the hide rule becomes `primary.isEmpty && category != 'mobility'`. `CatalogExercise` gains `targetMuscles` and `nonTraining`.

**Older builds reading release 7** (schema 2, min 2): their parser hides every mobility row (no primary muscle, and `Full body` is an unknown scalar); `foam_roller` is dropped; `targetMuscles` is ignored. New-muscle training rows show on builds with the new muscles; earlier builds drop the unknown names and hide rows left with no primary.

### 2. Phone model

- `ExerciseRecord.isNonTraining => isBuiltIn && movementCategory == 'Mobility'`. Custom exercises can never match.
- New `lib/features/workouts/domain/non_training.dart`: `nonTrainingCategoryLabel`, `isNonTrainingOnly(session)`, `trainingMinutesOf(session)`, `looksNonTraining(exercise, sets)`.
- `ExerciseChoice` gains `nonTraining` and `targetMuscles`; `matchesExerciseQuery` also matches target muscle names and `'Mobility'`; `Foam roller` equipment label.

### 3. Logging rule and persistence

A non-training exercise's sets are always `kind: warmup`, with no load, RPE or drops, enforced where sets are written:

- `ObjectBoxLiveWorkoutEngine._putSession`: planned sets get `warmup`; the exercise snapshot gets `muscleSnapshot: ''` and empty muscle lists.
- `ObjectBoxWorkoutRepository.saveSet`: normalise before the exact-retry comparison.
- `addExercise` and `swapExercise` blank snapshots; a swap that changes non-training status is rejected.

`kind` survives catalogue changes, upload, restore, watch import, export and older builds. The blank snapshot is a second guard.

### 4. Session-level measures

- `training_load.dart`: stretch-only sessions add no load; mixed sessions' minutes exclude completed warm-up seconds (`trainingMinutesOf`). The merge with outside workouts still runs over every session, so an outside workout overlapping a stretch-only phone session merges into it and adds no load either: it is most likely the same stretch recorded by another app, and the history view merges it the same way.
- `energy_tuning.dart`: ignores stretch-only sessions.
- `training_insights.dart`: `firstWorkout` skips stretch-only sessions.
- Unchanged: week count, workout time, calendar, streak, history list.

### 5. Definition-based features

- `plan_fit.dart`: skip non-training rows and their target sets.
- Home-screen widget next workout (`widget_snapshot_builder.dart`): muscle groups and set count skip non-training rows; the exercise count keeps them.
- `exercise_swap.dart`: candidates keep the same non-training status; non-training subjects match first by target muscle, then group.
- `watch_snapshots.dart`: a non-training row sends every set as `warmup` and omits `muscle`; the recent list skips non-training exercises.
- Watches: Swift `WorkoutTemplate.addSet` and Kotlin `addingSet` give a new set `"warmup"` when every existing set of that exercise is `"warmup"`. No contract change.

### 6. UI

- Exercises page and picker: a **"Warm-up & mobility"** chip after the six group chips; group chips show training exercises only; rows show "Mobility"; "Foam roller" in the equipment menu.
- Active workout card: seconds-only timer row, set number badge (not `W`), no Set type, Load unit, Effort or Add a drop; no effort prompt.
- Exercise page: "Targets: Hamstrings" from `targetMuscles` (a neutral word that also fits foam-roll and balance moves) and one muted line, "Doesn't count toward recovery, training load or volume."; no records or chart.
- History: rows read "Set n · 0:45", detected from the definition or, without one, `looksNonTraining` (blank group, no muscles, all warm-up).
- No catalogue templates use them in release 7.

### 7. What does not change

No server migration, no Edge Function, no ObjectBox model change, no `contracts/` change. `docs/SYNC_PROTOCOL.md` gains a sentence; new `docs/adr/0026-non-training-exercises.md` amends ADR-0013 (training-load minutes) and ADR-0010 (content rules).

### 8. Release 7 content plan

**(a) New muscles**, at least 5 primary exercises each:

| Muscle | Coverage `stage2` rows | Original additions |
| --- | --- | --- |
| Adductors | Band Hip Adductions, Cable Hip Adduction, Thigh Adductor (hip adduction machine) | Side-lying hip adduction; Copenhagen plank (`duration`) |
| Hip flexors | Hip Flexion with Band | Cable standing hip flexion; banded supine psoas march; seated leg lift; ankle-weight standing knee raise (`other`) |
| Neck | Isometric neck front and back hold, isometric neck side hold (`duration`); plate lying neck extension and flexion; head harness neck extension (`other`) | Plate side-lying neck side flexion |

Balance Board, Downward Facing Balance and Isometric Chest Squeezes become mobility rows. Smith Machine Reverse Calf Raises trains the tibialis (not tracked) and becomes a new `deferred` outcome. `test_every_muscle_is_well_covered` counts all 17 muscles.

**(b) Stretching category (123 rows)** mapped in `catalog/coverage/free-exercise-db.json` with the same outcomes: `new` mobility exercises, `alias` for wording variants, `covered` (borderline, with a note) for training moves the source files under stretching. Rough counts: 60 to 70 new mobility exercises, 40 to 50 aliases, 8 to 12 covered or training rows. SMR rows become foam-roller moves.

**(c) Original additions**, about 10: `builtin.v1.warm-up` ("Warm-up", `mobility`, `duration`, `Full body`, `bodyweight`), couch stretch, deep squat hold, thoracic open book, 90/90 hip switch, ankle rocks, band shoulder dislocate, single-leg balance, foam roller upper back.

**Rules**: foam-roll names start "Foam roller"; stretches end in "stretch" unless the movement has a common name; unilateral moves are per side; 2 to 4 cues with no outcome claims (`OUTCOME_CLAIM` extended with knots, trigger points, flush, detox, release tension, improve flexibility); `targetMuscles` required on stretches and foam-roll moves.

Size: about 350 KB, far under 2 MiB.

### 9. Ordering and deploy

1. The app PRs need no migration and no deploy.
2. The release 7 PR generates `supabase/migrations/<ts>_catalog_release_7.sql`.
3. **Before release 7 goes live on any project**, `20261208130000_muscle_vocabulary_v2.sql` must be applied there, or a workout using a new-muscle catalogue exercise fails backup.
4. The launch build contains the non-training change and the new-muscles change. Older builds only hide the new rows.
5. `docs/RELEASE.md` gets a section with the deploy-order row and device rows.
6. Rollback: `python3 scripts/catalog_build.py rollback --to 6`.

## Product defaults (the owner can disagree)

1. Every non-training move uses category `mobility`; no new categories.
2. Warm-up is catalogue-only, not seeded for offline use before the first download.
3. A new muscle group, `Full body`, is used only by mobility exercises.
4. New equipment `foam_roller`; exercise ball and balance board stay `other`.
5. `targetMuscles` is for display and search only.
6. Group chips show training exercises only; a "Warm-up & mobility" chip shows the rest.
7. A stretch-only session still counts in history, the calendar, the week's workout count, workout time and the streak.
8. Timed warm-up seconds are subtracted from a session's training-load minutes; stretch-only sessions add no load and are ignored by energy tuning and insights.
9. Non-training exercises get no records, charts, set type, load, drops or effort.
10. No catalogue templates use mobility exercises in release 7.
11. Health export is unchanged.
12. The watch's recent list leaves non-training exercises out; a set added on the watch to an all-warm-up exercise is a warm-up.
13. Smith machine reverse calf raise is `deferred` (tibialis is not tracked).
14. No existing exercise gets the new muscles as secondaries in release 7.

## Delivery as PRs

1. **Non-training exercises (app)**: catalogue tooling, phone domain and storage, phone UI, watches. No content, no release.
2. **Release 7 content**: coverage rows, new-muscle exercises, mobility content, exemption removed, review sheet, generated migration, docs.

## Testing

TDD throughout. Tooling: `python3 -m unittest discover -s tool -p 'test_*.py'` and `python3 scripts/catalog_build.py check`. Phone: `flutter test`, `dart format`, `flutter analyze`, guard tests. Watches: Kotlin `./gradlew :core:test -Pbeyondrep.coreOnly=true` where a JDK exists; Swift on CI only. Device rows in `docs/RELEASE.md`, all "not run".

## Review focus

1. A non-training set counted anywhere: a session with a Warm-up must change no recovery, load, drain, tuning, insight, volume, working-set count or record.
2. Older build safety: a release-7 snapshot through the old parser rules hides every mobility row, and the snapshot is still accepted.
3. Permanence: an ID moving between training and non-training is rejected against the lock.
4. Restore and watch paths keep `warmup` and display correctly without a definition.
5. Better fit and swap never mix training and non-training.
6. Deploy order for `muscle_vocabulary_v2` before release 7.
