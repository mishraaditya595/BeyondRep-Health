# Custom exercise muscles and new muscles: design

Date: 2026-12-08. Stage 2 of `2026-12-07-catalogue-expansion-design.md`, first part. Owner decisions from the thread "Find exercises missing from our catalogue".

## Why

The New exercise form has three free-text fields (name, "Muscle group", "Equipment"). Typed text rarely matches what the recovery map understands, so custom exercises barely show there, and nobody can tag a custom "thigh adductor" correctly because the app has no adductors. Adi (2026-12-08): "show users dropdowns for primary and secondary muscle groups and also for equipment", and "add other muscle groups like adductors, neck, hip flexors".

## Goals

- The custom exercise form offers **Primary muscles** and **Secondary muscles** as dropdown selectors over the tracked muscles, and **Equipment** as a dropdown over the catalogue's equipment list. No free text for these.
- Custom exercises carry specific muscles, so the recovery map, swaps and muscle filters treat them like built-ins.
- Three new tracked muscles: `adductors`, `neck`, `hipFlexors`, everywhere a muscle is known (phone, recovery map drawing, server checks, both watches, catalogue validator).

## Non-goals

- No warm-up, stretches or other non-training exercises (stage 2, part two, its own design).
- No catalogue content in this work; release 7 (the 13 `stage2` coverage rows plus warm-up and stretches) comes after.
- Custom exercises stay on the device as today; no new sync of exercise definitions.

## Approaches

1. **Specific muscles with dropdowns (chosen by Adi).** Primary (required, 1 to 3) and secondary (optional) muscles from the full list; the coarse muscle group is derived.
2. Only the six broad groups. Rejected by Adi: the map would keep spreading custom sets over a whole group, and the new muscles would barely matter.

## Design

### Form (phone)

- **Primary muscles \***: a dropdown-style field that opens a checklist of all tracked muscles (17 after part B), 1 to 3 selectable. Required.
- **Secondary muscles**: same field, 0 to 3, never a muscle already chosen as primary (those rows are disabled).
- **Equipment**: single-choice `NsDropdown` over the catalogue equipment values with their existing labels (`exercise_choices.dart`), plus "None / bodyweight". Optional.
- The stored `muscleGroup` (Chest, Back, Legs, Shoulders, Arms, Core) is derived from the first primary muscle: chest to Chest; lats, traps, lowerBack, neck to Back; quads, hamstrings, glutes, calves, adductors, hipFlexors to Legs; shoulders to Shoulders; biceps, triceps, forearms to Arms; abs, obliques to Core. The user does not pick it.
- The kit has `NsDropdown` (single) but no multi-select. Add `NsMultiSelectField` to `lib/core/design/inputs.dart` first, theme-first, in its own commit, with its own widget tests (light, dark, text scaling, screen reader labels).
- Validation messages inline: "Pick at least one primary muscle", "Up to 3".

### Storage

`ExerciseDefinitionEntity` already has `primaryMuscles` and `secondaryMuscles` (used for built-ins); `saveCustomExercise` gains `primaryMuscles` and `secondaryMuscles` parameters and writes them. No ObjectBox model change. Starting a workout already snapshots muscles onto the session exercise, so logged workouts carry them and the existing backup sends them.

**Existing custom exercises** keep working: their free-text group and equipment stay as stored. Opening Edit on one shows empty muscle fields and the equipment dropdown preselected only when the stored text matches a known label; saving requires a primary muscle. Their past workouts are unchanged.

### New muscles (`adductors`, `neck`, `hipFlexors`)

Everywhere the 14-muscle list lives:

- Dart `Muscle` enum (`progress/muscle_recovery.dart`), display names (`workouts/domain/muscles.dart`), recovery windows (adductors and hip flexors as large leg muscles; neck as small), and the body map (`progress/muscle_map.dart`): new shapes on the front figure for adductors (inner thigh) and hip flexors (front of hip, above the quads), and neck on front and back figures. Light and dark, tablet two-column, screen reader labels.
- Server: a new migration replacing the muscle lists in the workout validation functions (the lists in `20261126010000_workout_exercise_muscles.sql` and its successors) with the 17 names, plus pgTAP cases in `supabase/tests/workout_muscles.test.sql`. **Deploy order: the `supabase-database` job runs before any app build that can upload the new muscles.**
- Watches: `knownMuscles` in both `CompletedWorkoutBuilder` (Swift and Kotlin) and the `watch_link/v1` schema enum. An older watch only drops unknown names (no break), so no watch build level change, but phone and watches should still ship from the same commit.
- Catalogue: `scripts/catalog_validate.py` `MUSCLES`, `catalog/schema/catalog.schema.json`, and the Dart parser vocabulary. The phone drops unknown muscle names today, so catalogue content using the new muscles (release 7) publishes only after an app build with this change is out.
- Muscle filters and swap logic pick the new muscles up from the enum; check the Exercise library muscle chips.

## Delivery

Two PRs, each shippable on its own:

1. **Custom form dropdowns** (phone only, no server change): kit `NsMultiSelectField`, form, repository parameters, tests. Uses the current 14 muscles.
2. **New muscles**: enum, map shapes, server migration, watches, contract schema, catalogue validator and schema, tests. The form picks up the new muscles automatically.

Then stage 2 part two (warm-up and stretches) gets its own design, and release 7.

## Testing

TDD throughout. Widget tests for the form (required primary, max 3, secondary excludes primary, derived group, equipment dropdown, edit of an old free-text exercise), repository tests for saving muscles, recovery map tests for the new shapes, pgTAP for the migration, Swift and Kotlin unit tests for `knownMuscles`, tool tests for the validator. Device checks in `docs/RELEASE.md`.

## Left to the builder

Exact shape paths for the three new muscles (keep the figure's style; show screenshots in the PR), the checklist sheet layout, and recovery window values within the existing small/large windows.
