# New muscles (adductors, neck, hip flexors) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add three tracked muscles, `adductors`, `neck` and `hipFlexors`, everywhere a muscle name is known: phone, recovery body map, server validation, both watches, the watch link contract and the catalogue tooling.

**Architecture:** The muscle vocabulary is duplicated by design across languages; each copy gets the three names, with a test per copy. One new Supabase migration replaces the validation functions that hold the list. No ObjectBox model change. No catalogue content (release 7 is later).

**Tech Stack:** Flutter/Dart, PL/pgSQL + pgTAP, Swift (BeyondRepWatchCore), Kotlin (`apps/wear_os/core`), JSON Schema, Python tooling.

**Spec:** `docs/superpowers/specs/2026-12-08-custom-exercise-muscles-design.md` (section "New muscles", PR 2).

## Global Constraints

- Exact names: `adductors`, `neck`, `hipFlexors` (camelCase like `lowerBack`). Display names: "Adductors", "Neck", "Hip flexors".
- Group derivation (`muscle_groups.dart`): neck→Back; adductors, hipFlexors→Legs.
- Display order (`muscleDisplayOrder` in `workouts/domain/muscles.dart`): Chest, Shoulders, Traps, Neck, Lats, Lower back, Biceps, Triceps, Forearms, Abs, Obliques, Glutes, Hip flexors, Quads, Adductors, Hamstrings, Calves.
- Recovery windows: adductors and hipFlexors use the large-muscle window (like quads); neck the small window (like forearms/calves); follow how `muscle_recovery.dart` assigns windows today.
- Body map (`progress/muscle_map.dart`, 100 x 215 figure space, absolute SVG paths): adductors = inner thigh on the front figure (between the quads, left and right); hipFlexors = front of the hip just below the abs and above the quads (left and right); neck = front figure under the head and back figure above the traps. Shapes must not overlap existing shapes and must keep the figure's style. Light and dark.
- Server: **one new migration** `supabase/migrations/20261208130000_muscle_vocabulary_v2.sql` that `create or replace`s every function whose current body (latest definition) holds the 14-name list, copying the latest body exactly and changing only the list (find them: `northstar_private.validate_workout_v1` in `20261202123000_watch_origin_activity.sql`, and any program backup validator in `20261130100000_program_routine_v2.sql` or later that checks `primary_muscles`). Keep grants/revokes as in the source migration. Never edit old migrations. Agents never apply migrations.
- Watches: `knownMuscles` in `apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Session/CompletedWorkoutBuilder.swift` and `apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/session/CompletedWorkoutBuilder.kt`; any watch code mapping muscle keys to labels (check `RecoveryDetailView.swift`, `RecoveryDetailScreen.kt`, `WatchViewModel.kt`, complications/tiles) gets the three labels. `contracts/watch_link/v1/message.schema.json` enums (two places) get the three names; update any fixture tests under `tool/` and `contracts/` that pin the enum. No watch build level change (older watches drop unknown names).
- Catalogue tooling: `scripts/catalog_validate.py` `MUSCLES`, `catalog/schema/catalog.schema.json` muscle enum, `apps/mobile/lib/features/catalog/domain/catalog_parser.dart` vocabulary. `tool/test_catalog_content.py::test_every_muscle_is_well_covered` requires each muscle to be primary in ≥5 exercises: the new muscles have none yet. Change that test to apply the ≥5 rule only to the original 14 muscles and document in `docs/CATALOG.md` that the 3 new muscles get content in release 7; do not publish any catalogue release.
- Kit/UI guards unchanged and passing. Commit footer per repo instructions.

## Review Focus

1. **Server rejects a workout tagged `adductors`** if any validator was missed: pgTAP test inserting a completed workout with each new muscle, plus one with an unknown name still rejected (Task 2).
2. **Old phone build vs new server / new phone vs old server**: new server accepts old payloads (pgTAP: a 14-muscle payload still accepted); new phone uploading before the migration is deployed is the documented deploy-order risk (RELEASE.md + PR body).
3. **Body map tap/semantics for new shapes** and no overlap with quads/abs: widget test that each new muscle draws a non-empty path inside the figure bounds and that its semantics label is announced (Task 1).
4. **Watch-recorded workout with a new muscle** keeps `primary_muscles` (Swift and Kotlin unit tests, Task 3).
5. **Catalogue parser** keeps an exercise whose primary is `hipFlexors` (Dart parser test, Task 4).

---

### Task 1: Phone vocabulary, recovery and body map

**Files:** `apps/mobile/lib/features/progress/muscle_recovery.dart` (enum, windows), `apps/mobile/lib/features/progress/muscle_map.dart` (shapes, labels), `apps/mobile/lib/features/workouts/domain/muscles.dart` (vocabulary, display names, display order), `apps/mobile/lib/features/workouts/domain/muscle_groups.dart`, plus tests in `test/progress/` and `test/workouts/` (existing tests pin 14 → update to 17).
- [ ] Failing tests first: vocabulary has 17 names; display names; display order exactly as above; group table; recovery window per new muscle; each new muscle has front/back shapes as specified, within bounds, with semantics; `validMuscles` accepts them; custom exercise sheet lists 17 options in order.
- [ ] Implement; run `flutter test test/progress test/workouts test/train test/core`, format, analyze. Commit `feat(muscles): adductors, neck and hip flexors on the phone`.
- [ ] Render the recovery map (front and back, light and dark, with the three new muscles loaded) to PNGs under `/mnt/project-files/custom-exercise-muscles/` (throwaway test, not committed).

### Task 2: Server migration

**Files:** Create `supabase/migrations/20261208130000_muscle_vocabulary_v2.sql`; modify `supabase/tests/workout_muscles.test.sql` (and the program backup pgTAP file if a program validator changed).
- [ ] pgTAP cases first (Review Focus 1 and 2). pgTAP runs in CI only unless PostgreSQL is available; say so.
- [ ] Write the migration as specified. Check `tool/` tests that pin migrations (run the tool suite). Commit `feat(db): accept adductors, neck and hip flexors`.

### Task 3: Watches and contract

**Files:** the two `CompletedWorkoutBuilder` files and their tests, any watch label maps found, `contracts/watch_link/v1/message.schema.json`, fixtures/tests that pin it.
- [ ] Tests first (Swift test cannot run here: write it and say not run; Kotlin: `cd apps/wear_os && ./gradlew :core:test -Pbeyondrep.coreOnly=true` if a JDK is available, else not run). `python3 -m unittest tool.test_protocol_contract` must pass.
- [ ] Implement. Commit `feat(watch): know adductors, neck and hip flexors`.

### Task 4: Catalogue tooling and docs

**Files:** `scripts/catalog_validate.py`, `catalog/schema/catalog.schema.json`, `apps/mobile/lib/features/catalog/domain/catalog_parser.dart` (+ parser test), `tool/test_catalog_content.py` (coverage rule as specified), `docs/CATALOG.md`, `docs/RELEASE.md` (row "New muscles": run the `supabase-database` job BEFORE building the app; then on device: custom exercise with Adductors shows on the inner thigh after a workout; Neck and Hip flexors likewise; Apple Watch and Wear OS workouts with a custom adductor exercise back up), `docs/ROADMAP.md`, `docs/HEALTH_DATA.md` only if it lists muscles.
- [ ] Tests first, implement, run `python3 -m unittest discover -s tool -p 'test_*.py'`, `python3 scripts/catalog_build.py check`, full `flutter test` (ObjectBox tests may not run locally; CI runs them), format, analyze. Commit `feat(catalog): muscle vocabulary v2 tooling`; push.
