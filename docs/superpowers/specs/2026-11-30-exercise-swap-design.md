# Swap one exercise for a close alternative (issue #122)

Status: design, 2026-11-30. Owner: Adi. Phone only (Flutter, `apps/mobile`).

## Why

A whole-day swap exists ("Do a different workout", PR #120), but there is no
way to trade a single exercise when the bench is taken, a machine is missing
or a movement does not feel right. Adi wants a quick, close alternative
during a live workout and in the workout editor. Idea taken from
workout-cool's "shuffle" button; no code or text is copied.

## Goals

- A **Swap exercise** action on every strength exercise in the active
  workout (phone-owned sessions) and on every row of the workout editor.
- A short, ranked list of close catalogue alternatives, with "Show more".
- In a live workout: replace the exercise when nothing is logged on it, or
  add the new one right after it when sets are logged.
- When a program workout with swaps is finished, ask once whether the swaps
  were **just for today** or should **update the program** (Adi, 2026-11-30).
- The equipment the user picks in the swap sheet is remembered for the
  account on this phone, so #123 can reuse it.

## Non-goals

- No Supabase, contract, catalogue or watch change. Program backup already
  carries the saved workout's rows; the session payload already carries
  exercise snapshots.
- No swap on the Apple Watch or Wear OS, and none on a workout the watch
  owns (the phone's "Apple Watch workout" page stays read-only).
- No swap for activities (walk, run, swim...).
- No reorder or delete-exercise feature beyond what the swap needs.

## Anti-goals

- A swap must never lose or move a completed set.
- A swap must never pick an exercise whose logging mode differs
  (`reps_load` vs `duration`).
- A failed "update program" must never put the finished workout at risk.

## Approaches considered (for remembering swaps until Finish)

- **A. A local "swapped from" field on the session's exercise (chosen by
  Adi).** Survives process death; one small ObjectBox model change; fields
  are local only, never in the outbox, export or restore.
- B. Keep swaps in memory. No model change, but a killed app silently loses
  the Finish question.
- C. Diff the finished session against the saved workout. No field, but it
  cannot tell a swap from an added or skipped exercise.

## Design

### 1. Candidates (pure domain function)

`swapCandidates(current, catalogue, equipment, excludeIds)` in
`features/catalog/domain/` returns a ranked list of `ExerciseChoice`.

Hard filters for every tier:
- not retired, not the current exercise, not already in the workout or the
  edited workout (`excludeIds`: catalogue id / local definition uuid);
- same `mode` as the current exercise;
- every equipment id it needs is in `equipment` or is `bodyweight`; an empty
  `equipment` set means "everything" (same rule as `CatalogFilter`).

Tiers, best first (an exercise appears once, in its best tier):
1. same `category` and same first primary muscle;
2. same first primary muscle, any category;
3. same coarse muscle group.

Within a tier, rank by muscle overlap: shared primaries count 2, a primary
matching a secondary (either way) counts 1, shared secondaries 0.5; ties by
name. Custom exercises (no category, no primaries) start at tier 3, using
`muscleGroup`. A custom exercise with no muscle group gets no swap button.
Only catalogue exercises are offered as candidates (custom exercises have no
category or muscles to compare).

Measured on catalogue release 4 (240 exercises): tier 1 alone leaves 13
exercises with no alternative and 8 with one, which is why tiers 2 and 3
exist.

### 2. The swap sheet

`features/train/swap_exercise_sheet.dart`, built from the kit
(`showNsSheet`, `NsChip`, list cards). Content:
- title "Swap <exercise name>";
- equipment chips ("Equipment I have", bodyweight noted as always counting),
  pre-selected from the saved preference; changing them re-ranks live and
  saves the preference;
- the first 5 candidates with name, equipment and main muscles, "Show more"
  adds 5 at a time;
- an empty state ("No close match with this equipment") with a "Pick any
  exercise" link that opens the existing exercise picker filtered to the
  same mode.

Picking a candidate materializes the catalogue exercise
(`materializeCatalogExercise`, as templates do) and returns its definition.

### 3. Equipment preference

New ObjectBox entity `TrainingPreferenceEntity` in the account store (one
row): `List<String> equipment` (catalogue equipment ids). Account
partitioning and deletion come with the account's store. Read through a
small repository and a Riverpod provider; widgets never touch ObjectBox.
Never synced or exported. #124 (favourites) may add a field to this entity.

### 4. Live workout: new repository operation

`WorkoutRepository.swapExercise({sessionUuid, exerciseUuid,
newExercise, expectedRevision})`, one ObjectBox write transaction:
- session must be in progress or paused and phone-owned; revision
  compare-and-set like `saveSet` (exact retry returns without a write, a
  changed stale command throws `WorkoutRevisionConflict`);
- **no completed sets on the old exercise:** the old exercise and its
  planned/skipped sets are removed; the new exercise takes the old position,
  `restSeconds` and the same number of planned sets (targets copied as
  planned, never as performed values);
- **completed sets exist:** the old exercise keeps its completed sets; its
  remaining planned sets move to the new exercise, which is inserted at
  position + 1; later exercises shift by one; positions stay unique and
  contiguous;
- the session revision advances, the checkpoint's selected exercise points
  at the new exercise, any running rest timer is kept.

The new exercise carries two new **local-only** fields on
`WorkoutExerciseEntity`:
- `swappedFromDefinitionUuid` — the original definition (a chain A→B→C keeps
  A; swapping back to A clears it);
- `planExerciseUuid` — the saved workout row it stands in for, copied from
  the replaced exercise.

Sessions now also record `planExerciseUuid` on each exercise at start
(`startWorkout` from a plan or program day). Older in-progress sessions have
none; their swaps are simply today-only.

Both fields are excluded from the outbox payload, export and restore, like
`restSeconds`. Model change: new properties with fresh UIDs, generated code
and `objectbox-model.json` committed, old-database test.

A phone-owned session followed by a watch (stage 5b) rebuilds its
`session_state` from the session, so the watch sees the new exercise; a
watch command naming the removed exercise uuid is rejected as stale by the
existing command path (test pinned).

### 5. Finish: "just today" or "update program"

When the session has a `planUuid` owned by a non-archived program and at
least one exercise with both fields set, where the saved row still exists
and still uses `swappedFromDefinitionUuid`, the Finish confirmation becomes
a sheet:

```
Finish workout?
You swapped 2 exercises:
  Barbell bench press → Dumbbell bench press
  Cable fly → Pec deck
( ) Just today      (•) Update Push day     <- one choice for all swaps
[ Finish workout ]   Keep training
```

Default is **Just today**. Finish commits exactly as now. After the commit,
"Update <workout>" changes each affected saved row's exercise to the new
definition, keeping its targets, through the existing `savePlan` path, which
writes the program outbox in the same transaction. If that fails or the
workout changed meanwhile, the finished workout stays saved and a snackbar
says the program was not changed. If the app dies between Finish and the
update, the swaps stay today-only. Quick and template workouts never ask.

### 6. Workout editor

A swap icon on each row of `plan_editor_page.dart` opens the same sheet with
`excludeIds` = the rows being edited. Picking replaces the row's exercise in
the draft and keeps sets, reps, duration, rest and note. Saving works as
today.

## Tests (TDD)

- Domain: tiers, filters (mode, retired, equipment with bodyweight, empty
  equipment, exclusions), ranking and ties, custom fallback, no-candidate.
- Repository: replace with no completed sets; insert-after with completed
  sets and planned sets moved; position shift; exact retry; stale revision;
  non-editable session; checkpoint; field persistence across a store reopen
  (process death); outbox payload unchanged by the new fields.
- Model: opening an old database.
- Finish: no prompt for quick/template/no swaps; prompt lists swaps;
  "Update" changes the saved rows and enqueues the program outbox; failure
  keeps the workout; chain and swap-back.
- Widget: swap sheet (chips, re-rank, show more, empty state), active
  workout entry point, editor entry point, light/dark and large text.
- Watch: stale command on a swapped-out exercise is rejected.

## Clarifications (from the builder check)

- **Current exercise's mode, category and equipment:** resolved from the
  session exercise's `definitionUuid`. A catalogue-backed definition's uuid
  *is* the catalogue id (`materializeCatalogExercise`), so the catalogue
  entry gives category, mode, equipment ids and muscles; a custom definition
  gives `inputMode` and `muscleGroup`. No new snapshot fields. When the
  definition cannot be found, the exercise has no swap button (Claude's
  call).
- **Exclusions:** `excludeIds` are definition uuids, which equal catalogue
  ids for catalogue exercises, so an exercise already in the workout is
  excluded by id.
- **Sets are rows:** planned and skipped sets are `WorkoutSetEntity` rows
  with a status. Moved planned sets keep their uuids and only change
  `exerciseUuid` and `position`, so a watch command naming one still works.
  Removed sets are gone; a watch command naming one fails the existing set
  lookup and is reported in `rejectedCommands`. "Planned" means status
  `planned` with no reps, duration or load, exactly as `startWorkout` writes
  them.
- **Retry:** the caller mints the new exercise uuid (and uuids for any new
  planned sets) before the call, like `addExercise`. A retry with the same
  uuids that finds the swap already applied returns without a write.
- **Watch follower:** `phone_live_session.dart` already rebroadcasts on every
  `activeWorkoutProvider` change, so no new trigger. `session_state` is built
  from the session's exercise list in position order; the builder confirms
  no index assumptions break when positions shift, with a test.
- **Update program:** goes through `savePlan`, which already accepts
  program-owned workouts, keeps row uuids it is given and writes the program
  outbox in the same transaction. A row is updated only when its uuid still
  exists and its exercise still equals `swappedFromDefinitionUuid`; no plan
  revision check beyond that (Claude's call). A row missing after a restore
  or edit is skipped silently.
- **New fields** are nullable with no backfill; null means today-only.
- **Chains after logging:** A→B (B logged) then B→C inserts C after B. C gets
  `swappedFromDefinitionUuid = A` and B's `planExerciseUuid`; B keeps its
  fields. For each `planExerciseUuid`, only the exercise with the highest
  position that carries it counts, so the Finish sheet lists "A → C" and B
  stays in history as performed (Claude's call).

## Left to the builder

File names, provider names, exact copy beyond what is above, the swap icon,
and how the tiers are coded, as long as the tests above hold.
