# ADR-0020 — Rate how a workout felt, and add a note

**Status:** **Accepted** by the owner 2026-12-01. Implemented in source, **not deployed, released or device-verified**.
**Builds on:** [ADR-0005](0005-mandatory-auth-and-workout-sync.md) (completed-workout backup), [ADR-0018](0018-phone-activities.md) (activity `effort`). Design: [`docs/superpowers/specs/2026-12-01-workout-rating-design.md`](../superpowers/specs/2026-12-01-workout-rating-design.md). Issue #126.

## Context

A finished strength workout keeps only its sets. People want to remember how a session went ("felt strong", "short on sleep"). Activities already have an effort score from 1 to 10; strength workouts have nothing.

## Decision

1. **Two optional fields on a completed workout.** `feel` is a whole number from 1 to 10 for a strength workout. `note` is free text the user types, trimmed, 1 to 500 Unicode code points (the unit the server and the outbox count; the note field caps typed and pasted text at 500 code points), for a strength workout or an activity. Locally `feel` 0 and `note` `''` mean none (`WorkoutSessionEntity`, additive fields with fresh UIDs; old databases read them as none).
2. **Activities keep `effort`.** An activity never has `feel`; its 1 to 10 value stays `activity.effort`. An activity can have a `note`. The server rejects any `feel` key on an activity, even `null`, so the phone omits the keys when unset and never sends `null`.
3. **Asked at Finish, skippable.** The Finish sheet offers "How did it feel?" (1 to 10) and "Note". Skipping both writes exactly what Finish wrote before. The plain Finish confirm is now a sheet, because a dialog cannot hold a text input under the kit rules. Finish never fails because of the rating: the values are checked before the transaction.
4. **Editable later, as a new revision.** The history detail page shows "Felt 7/10" and the note, with Edit or "Add how it felt". An edit changes the fields, raises the revision by one and writes the outbox entry in the same ObjectBox transaction; the upload uses the existing expected-revision compare-and-set and the same operation UUID on retry. A stale revision shows "This workout changed. Check and save again." Edit is disabled while the workout waits on conflict review ("Resolve the backup conflict first") and for an old completed workout with no backup record.
5. **Backup scope (change to ADR-0005).** The payload gains optional `feel` and `note`. `schema_version` stays 1 and `origin` is unchanged. Authority: `northstar_private.validate_workout_v1`, extended by migration `20261201100000_workout_feel_note.sql` (pgTAP in `supabase/tests/workout_feel_note.test.sql`); bad values raise SQLSTATE 22023. Restore applies an edit to a workout the phone already has. The JSON export carries both as stored.
6. **Deleting a workout clears both** locally, in acknowledged outbox payloads and on a restored tombstone. A note left in a conflict, blocked or paused payload stays there until that row is resolved, as set values do today.
7. **Where they are not used.** Not in energy, training load, scores, Apple Health / Health Connect, the watches, `contracts/`, telemetry or logs. Editing the rating, note or effort raises the sync revision but not the version the Health export compares, so it never rewrites a workout already saved to Health. The note is user-typed free text, so it is listed in `docs/PRIVACY_POLICY_INPUTS.md`.
8. **Conflict review** shows `feel` and `note` for each version, so a note-only conflict between two phones is visible. "Keep mine" and "take theirs" still replace the whole workout.
9. **Export lag.** The export reads the cloud backup, so an edit that has not uploaded yet is not in it.

## Consequences

- Deploy order: the migration must be deployed (manual Codemagic `supabase-database` job, preview then apply, by the owner) before any build that uploads `feel` or `note`. An older build restoring a workout with either key rejects the unknown key; nothing is released, so the owner updates every test device.
- The server progress RPC does not expose either key.
- AGENTS.md data ownership, CLOUD_SYNC.md, SYNC_PROTOCOL.md, PRIVACY_POLICY_INPUTS.md, OBJECTBOX.md, ROADMAP.md and RELEASE.md are updated with this ADR.
- Using the rating in a score or in load, sending it to Health or a watch, or putting it in telemetry needs a new ADR.
