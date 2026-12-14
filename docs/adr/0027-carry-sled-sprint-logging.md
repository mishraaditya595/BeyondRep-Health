# ADR-0027 — Carry, sled and sprint logging

**Status: proposed for the owner's review (in source, PRs 1 to 4 of the carry, sled and sprint plan). Not released, deployed or device-verified.** Design: [carry, sled and sprint logging](../superpowers/specs/2026-12-14-carry-sled-sprint-logging-design.md), plan: [plan](../superpowers/plans/2026-12-14-carry-sled-sprint-logging.md).

**Amends:** [ADR-0010](0010-shared-training-catalogue.md) (the catalogue's loggable modes, the supported catalogue schema and how the phone treats an unknown mode). Does not alter ADR-0003 ownership, ADR-0005 backup scope, ADR-0012 watch rules, ADR-0014 Health export or ADR-0026 non-training rules.

## Context

Every catalogue exercise was logged as reps and weight (`reps_load`) or time (`duration`). A farmer's walk, a yoke, a sled push, a weighted hold or a sprint could not be logged, so their Free Exercise DB rows were set aside as `stage3`. `duration_load` already existed in the parser and validator but was hidden, and an unknown mode made the phone parser reject the whole snapshot, so an older build kept its cache without telling the person.

## Decision

1. **Four loggable modes.** `duration_load` (load and seconds) becomes loggable, and a new mode, `distance_load` (load and whole metres), is added. Load is optional for both. `reps` stays unused. A logged set gains `distance_meters` (1 to 100000, never with reps). The logger shows load and seconds with a timer for `duration_load`, and load and metres for `distance_load`, with no drop sets. Custom exercises can be tracked by "Weight and time" or "Distance".
2. **Targets.** `duration_load` rows default to 3 × 30 s. `distance_load` rows target sets only ("3 sets"); there is no distance target.
3. **Catalogue schema 3.** The phone supports catalogue schema 3. `distance_load` content needs `minAppCatalogSchema` 3 (the validator rule comes with the catalogue tooling, PR 5), so an older build shows "Update BeyondRep to get the latest exercises." and keeps its cache. `duration_load` content needs no bump: older builds parse it and hide it.
4. **An unknown mode hides the exercise.** The phone no longer rejects a snapshot for an unknown mode: the exercise is hidden like other unknown vocabulary, and every template that uses it is hidden too. A future mode then needs no schema bump unless older builds must be told to update. A mode value that is not a string still rejects the snapshot.
5. **No distance templates yet.** A catalogue template with a `distance_load` row is hidden by the phone and is to be rejected by the validator (PR 5); catalogue templates and programs stay `reps_load` and `duration`. A person's own program may hold `duration_load` and `distance_load` rows.
6. **Two releases.** Release 8 (schema 2) carries the `duration_load`, timed and strongman `reps_load` content. Release 9 (schema 3, minimum 3) carries every `distance_load` exercise and is published only once every install runs this build.

## Consequences

- An older build refuses a backup page with a distance set and a program with the new modes, so every TestFlight and Android install must update before a second device is used (as in stage 4). The server migration goes out before any app build that uploads distance.
- Watches leave `duration_load` and `distance_load` exercises out; no `watch_link/v1` change.
- Health export is unchanged: a strength workout with carry or sled sets is still one summary entry with no distance.
- Carries and sleds add nothing to tonnage, and each set counts as one set for recovery.
- Distance is metric only, with no unit setting. Carry load is recorded per hand.
- A mode stays permanent per ID: a catalogue exercise cannot move to or from `distance_load`.
