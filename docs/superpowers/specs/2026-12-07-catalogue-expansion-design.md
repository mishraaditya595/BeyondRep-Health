# Catalogue expansion from Free Exercise DB: design

Date: 2026-12-07. Owner decisions from the thread "Find exercises missing from our catalogue".

## Why

Adi searched the Exercise library for "thigh adductor", found nothing, and saw that Free Exercise DB (github.com/yuhonas/free-exercise-db, Unlicense, 880 entries) has it. Release 2 used that database only as a checklist and deliberately picked 240 entries (`docs/CATALOG.md`, "Content rules (release 2, stage 5)"). Adi now wants every movement it lists to be findable in BeyondRep ("add all 800 of those"), and a timed warm-up.

A comparison of all 880 entries (project files `catalogue-gaps/2026-12-07-free-exercise-db-full-comparison.md`) found about 195 already covered, about 280 grip, stance or side variants of something we have, and about 405 not covered (107 stretches, 59 plyometrics, 18 cardio, 21 strongman, 35 Olympic and powerlifting, about 166 strength).

## Goals

- Every Free Exercise DB movement can be found by name in the Exercise library and picker, either as its own exercise or as a search name (alias) of the same movement.
- A timed **Warm-up** exercise: time only, no reps, no load, no volume.
- Keep the catalogue's existing guarantees: permanent IDs and modes, original BeyondRep text, owner review before each release, no app update where none is needed.

## Non-goals and anti-goals

- No copied text. Names of movements are generic; cues, aliases and muscle tags are written by us (`catalog/PROVENANCE.md`). No images or media.
- Not one exercise per Free Exercise DB row. A picker with eight near-identical one-arm triceps extensions is a failure even if it is "complete".
- Never publish an exercise in a mode the app cannot log, or tag a muscle the app does not know, to get it in early: modes are permanent per ID.
- No change to templates, programs or users' logged workouts.

## Approaches considered

1. **Staged, fits-today release first (chosen by Adi, 2026-12-07).** Release 6 adds what today's app already handles. Then an app and server change for non-training exercises and new muscles, then their release. New logging modes last.
2. App changes first, then one big release. Nothing visible for longer, and one very large review sheet.
3. Every entry as its own exercise. Fast to generate, but floods the picker with duplicates.

## Stages

### Stage 1: catalogue release 6 (catalogue only, no app update)

Source rows: Free Exercise DB categories `strength`, `powerlifting`, `olympic weightlifting` and `plyometrics` that are not already covered.

Each source row gets one outcome, recorded in the review sheet:

- **Alias:** the same movement as an existing or new BeyondRep exercise, differing only in wording, a "medium" or default grip, palm angle that does not change the target, alternating versus both arms, or a minor setup detail. It becomes an alias (search name) on that exercise. Aliases stay within the schema limits (10 per exercise, 60 characters) and must never equal another exercise's name.
- **New:** a different movement, or a different grip, stance, angle, side or equipment that changes what a lifter would log separately (for example wide-grip bench, single-arm versions, deficit deadlift, Olympic lifts, jump squats). It becomes a new exercise.
- **Later:** needs something the app does not have yet. Stage 2: a muscle outside the 14-muscle vocabulary as its main mover (adductors, neck, hip flexors), or a stretch, warm-up or foam-roll move. Stage 3: carries, sleds, strongman implements and cardio that need distance or weight-for-time logging.
- **Duplicate:** another Free Exercise DB row already maps to the same outcome.

New exercises follow every existing content rule in `docs/CATALOG.md`, plus:

- Mode `reps_load` (load optional for bodyweight) or `duration` for holds.
- Plyometric jumps and throws use category `conditioning`, which release 2 left out. They do tax the legs, so counting them on the recovery map is correct. The rule text in `docs/CATALOG.md` changes to say so.
- Olympic lifts use the closest existing category: cleans, snatches and pulls are `hinge`, jerks and push presses `push_vertical`, overhead and front-rack squats `squat`.
- Equipment outside the vocabulary (medicine ball, exercise ball, sled, chains, boards) uses `other`, and the first cue names it, as release 2 did for landmines.
- IDs `builtin.v1.<slug>`, never reused.

Release 6 is published with `scripts/catalog_build.py publish` (schema 2, `minAppCatalogSchema` 2 unchanged) as a generated migration, deployed only by Adi's manual `supabase-database` job after merge. The snapshot stays far under the 2 MiB cap (release 5 is about 154 KB).

Owner review gate: a review sheet of every new exercise and every alias, with the Free Exercise DB row it came from and the outcome, goes to Adi before the PR merges (project files `training-library/release-6-exercise-review.md`).

### Stage 2: non-training exercises and new muscles (app + server + release 7)

Designed in its own document before building. Expected shape:

- A way for a catalogue exercise to be **non-training** (warm-up, stretch, foam roll): `duration` mode, no muscles required, excluded from the recovery map, training load and volume. Includes a built-in **Warm-up** exercise (time only), as Adi asked.
- New muscles in the vocabulary, at least `adductors`, and probably `neck` and `hipFlexors`: Dart enum, `scripts/catalog_validate.py`, the `validate_workout_v1` server list (migration) and the recovery map drawing. The migration deploys before any build that uploads the new muscles.
- Possibly new equipment values (medicine ball, exercise ball, foam roller).
- Release 7 then adds the stretches, warm-up, foam-roll moves, and adductor, neck and hip flexor exercises.

### Stage 3: new logging modes (later project)

Carries, sled work, strongman and cardio need weight-for-time or distance logging, plus watch and sync contract changes. This gets its own design when Adi wants it.

## Left to the builder (stage 1)

- The outcome for each row, within the rules above. Borderline cases are flagged in the review sheet for Adi.
- Names in the "Equipment + movement" style, cues, muscles and categories.
- Which equipment file each new exercise goes in.

## Testing

- `python3 -m unittest discover -s tool -p 'test_*.py'` (content rules, uniqueness, muscle coverage, lock and mode checks).
- `python3 scripts/catalog_build.py check`.
- `flutter test` in `apps/mobile`, including the catalogue performance test with the larger snapshot.
- Device check row in `docs/RELEASE.md`: search and scroll the larger library on a phone after the DB job.
