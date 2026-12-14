# ADR-0026 — Non-training exercises

**Status: proposed for the owner's review (in source, PR 1 of the non-training plan). Not released, deployed or device-verified.** Design: [non-training exercises and catalogue release 7](../superpowers/specs/2026-12-14-non-training-exercises-design.md).

**Amends:** [ADR-0011](0011-read-workouts-from-health-platforms.md) decision 6 (the minutes of a BeyondRep session in training load), [ADR-0013](0013-energy-score.md) (workout drain and personal tuning, which use the same sessions), and [ADR-0010](0010-shared-training-catalogue.md) content rules (every exercise had a primary muscle). Does not alter ADR-0003 ownership, ADR-0005 backup scope or ADR-0012 watch rules.

## Context

The owner wants a timed Warm-up exercise and stretches, foam-roll and balance moves in the library: "time only, no reps, no load, no volume". The catalogue required a primary muscle on every exercise, and a logged exercise counted as training in recovery, training load, energy, volume, records and the watches.

## Decision

1. **Non-training is the catalogue category `mobility`.** A mobility exercise has mode `duration`, no primary or secondary muscles, and 0 to 3 optional `targetMuscles` used only for display and search. Only mobility rows may use muscle group `Full body` or carry `targetMuscles`. Equipment gains `foam_roller`. No catalogue template uses a mobility exercise.
2. **The status is permanent per ID.** Each `catalog/releases.lock.json` entry records `nonTraining` (the mobility IDs). The validator rejects an ID that moves between training and non-training; a lock entry without the key means none. A change needs a new ID, as for modes.
3. **Non-training sets are warm-up sets.** The phone saves every set of a non-training exercise as `kind: warmup` with no load, RPE or drops, and gives its session exercise a blank muscle snapshot. Almost every analytic, the server totals and both watches already ignore warm-up sets, and `kind` survives sync, restore, export, watch import and older builds. No contract, server or ObjectBox change.
4. **Session-level rules.** A session whose exercises are all non-training (blank snapshot, warm-up sets only) adds no training load, no energy drain, is ignored by energy tuning and is not the first workout of the training insights. Outside workouts still merge with every finished session, as in the history view: an outside workout that overlaps a stretch-only session is most likely the same stretch recorded by another app (for example an Apple "Flexibility" workout), so it merges into that session and neither adds load or drain. An outside workout that overlaps no session still counts. A mixed session's training-load minutes are its wall time minus the seconds of its completed warm-up sets; rep-based warm-ups have no seconds and change nothing.
5. **Definition-based features.** "Better fit today" and the home-screen widget's next workout skip non-training rows and their target sets. Swaps never cross between training and non-training; a stretch's alternatives are stretches, first by shared target muscle, then by group. The watch plan snapshot sends a non-training row with warm-up sets and no muscle, the watch recent list leaves it out, and a set added on a watch to an all-warm-up exercise is a warm-up.
6. **UI.** A "Warm-up & mobility" chip after the group chips, rows labelled "Mobility", a seconds-only logger card with numbered sets and no effort prompt, and an exercise page that names its target muscles ("Targets: Hamstrings") and says that it doesn't count toward recovery, training load or volume, with no records or chart.

## Consequences

- Week count, workout time, the calendar, the streak and the history list still count a stretch-only session, and Health export saves it like any BeyondRep workout (spec defaults).
- Restored history and older builds label these sets "Warm-up"; this build numbers them where it can tell.
- Older builds hide every mobility row (no primary muscle, unknown `Full body`) and drop `foam_roller`, so no `minAppCatalogSchema` bump is needed.
- Custom exercises are never non-training.
- A program backup with a stretch row, restored on an older development build, recreates the stretch there as a training exercise, because that build has no non-training rules. No released build is affected, because none has been released.
