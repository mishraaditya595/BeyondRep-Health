# Count bodyweight in exercise volume (design, short)

## Why
A pull-up logged at 0 kg adds 0 volume (SetLog.volumeGrams = reps x added load). Adi: you are moving your body, so it must count.

## Decision (Adi, 2026-12-10)
Body weight = latest weight from Apple Health / Health Connect, read when volume is shown. Nothing stored on disk or in the cloud. No migration, no DB job, no ADR change, no watch change.

## Rule
For a set of a bodyweight-tagged exercise (equipment includes bodyweight): effective load = fraction x body weight + added load (negative load = assistance, floor at 0). Volume = effective load x reps.
Fractions (a small table in the catalogue domain, my call, easy to tune): pull-up/chin-up/muscle-up/dip 100%, push-up 65%, inverted row 60%, default bodyweight move 100%. Only the exercises where the share is clearly under 100% get a lower value.
Warm-ups excluded as today; drops count in volume only as today; timed sets unchanged.

## Logging (Adi, 2026-12-10)
For bodyweight exercises the set row gets an explicit, clearly optional "Added weight" field (label shows "optional"; negative or an "assisted" toggle for assistance). Leaving it empty is valid and logs a plain bodyweight set, which now counts your body weight. It is no longer shown as a missing or zero load. Exact placement in the existing set row is left to the builder, using the component kit only.

## Where it applies
Workout volume (finished workout page, history summary), best set by volume, set PR badges, exercise page Summary/History volume and records, energy tuning volume. 1RM (Epley) stays based on added load only, my call: a 1RM that moves with body weight is misleading.

## Unknown weight
No Health weight (denied, none logged, not connected): volume stays as today and the loaded/unloaded counts stay, with no invented number. Never treated as 0 kg of body.

## Trade-off to accept
Because nothing is stored, old workouts re-evaluate with your latest weight, so past volume shifts a little when your weight changes. A snapshot per workout would fix that but needs an ADR, DB job and privacy review; can be a later change.

## Not doing
Storing weight, syncing it, changing watches, changing the catalogue content, calories.

## Approaches considered
1 latest weight no storage (chosen); 2 snapshot on workout (needs migration + ADR); 3 typed weight setting (extra thing to keep updated).

## Checks
TDD on the volume function (fractions, assistance, unknown weight, warm-ups), then RELEASE.md device check "Bodyweight volume". Flutter format/analyze/test.

## Built differently from the plan above (recorded after the build)
- Assisted sets are not included: load is validated as zero or more and the server enforces the same, so a negative load would need a DB job. Deferred; the added weight is optional and never negative.
- Volume only: workout volume (finished workout page and headlines, week overview, history summary). Records, 1RM, PR badges and the exercise page are unchanged, since bodyweight exercises are already ranked by reps there. Energy tuning is unchanged (it already uses reps for unloaded exercises and compares to its own norms).
- The body part is added on top of the existing volume (`bodyweightExtraGrams`), so nothing existing changes when the weight is unknown.
