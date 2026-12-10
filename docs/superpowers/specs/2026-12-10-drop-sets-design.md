# Drop sets inside one set (design)

Date 2026-12-10. Requested by Adi. Status: approved by Adi 2026-12-10.

## Why
After 5-6 reps Adi cannot lift the weight, drops it and keeps going for 4-5 more reps with no rest. Today that needs a second set row and a rest timer starts between them. A drop is decided on the day, not planned. It must stay one set.

## Goals
- Add one or more drops (a lighter load and a rep count) to a working set while logging, on the phone, Apple Watch and Wear OS.
- One set row, one tick, one rest timer (started once, after the whole set).
- Drops count in volume, muscle recovery, history and the Previous column, and back up to the cloud with the set.

## Non-goals and anti-goals
- No pre-planned drop sets in programs or routines; no drop prescription.
- No new set row, no rest between drops, no set-number change. Warm-up and timed sets cannot have drops.
- Drops never become a separate workout set in Apple Health / Health Connect (export is summary only, unchanged).

## Approaches considered
1. **Drops as a list on the set (chosen).** One optional list per set: `{load_grams, reps}`, max 5. Smallest change to every screen: a set keeps its identity, position, completion time and rest.
2. A new set kind "drop" linked to a parent set. Rejected: it is a second row, shifts set numbers and counts, and breaks "one set".
3. Free-text note on the set. Rejected: no volume, nothing structured to sync.

Adi picked mockup A (drop lines under the set, mockups in `/mnt/project-files/drop-sets/options.png`) on 2026-12-10.

## Design
- **Model.** `WorkoutSetRecord.drops: List<SetDrop>` (`loadGrams` 0..100,000,000, `reps` 1..10,000), at most 5, working sets with reps only. Drops use the set's load unit. Default empty, so old sets and old app versions are unaffected.
- **Phone UI.** "Add a drop" in the set options sheet and a "+ Drop" button under the set. Each drop is an indented line with weight and reps and a remove button. A new drop's weight starts at 80% of the line above (the main weight for the first), rounded to a 2.5 kg or 5 lb step; reps start empty. "Add drop" shows once reps are typed or a drop exists. Tapping Previous also fills its drops. Drops are drafts until the set is ticked (as typed values are today); on an already ticked set, edits save like a correction. Uses existing kit widgets only.
- **Volume and recovery.** Every volume sum (finished workout format, history, energy tuning, widget snapshot, muscle recovery sets) adds `load x reps` of each drop (muscle recovery adds 25% of the set's stimulus per drop, builder's call). A set with drops still counts as one set.
- **Previous column.** Shows `60x8` with a second line `down 50x4`.
- **History.** The set row shows its drops under it.
- **Sync.** The set payload gets an optional `drops` array. A server migration lets the sync functions accept, validate and return it and the volume check count it. **A `supabase-database` Codemagic job is needed before any app build that uploads drops.**
- **Watches.** The set screen gets "+ Drop": it adds a drop line, the crown edits it, "Log set" logs the main set and its drops as one event (one set, one rest). The watch contracts (`workout_sync/v2` set event, `watch_link/v1` session state, command and completed workout) gain the same optional `drops` array, with golden fixtures; Swift, Kotlin and Dart codecs follow. An older watch ignoring the field is not supported: ship phone and both watches from one commit, like the rest-timer buzz.

## Delivery
- **PR 1:** phone, ObjectBox, outbox/restore, server migration, volume everywhere, history, Previous.
- **PR 2:** contracts, Apple Watch, Wear OS, phone live-session mirror. Swift and Android `:app` build only on CI.
- Strict TDD, Opus review each, RELEASE.md device checks "Drop sets". No ADR needed (no policy or provider change); ADR-0005's backup scope is extended by data on already-backed-up sets.

## Left to the builder
Exact prefill rounding, the Apple Watch layout of the drop line, ObjectBox storage as a JSON string property.
