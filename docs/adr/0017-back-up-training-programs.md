# ADR-0017 — Back up training programs

**Status:** **Accepted** by the owner 2026-11-28. Implemented in source (programs stage 2), **not deployed, released or device-verified**.
**Builds on:** [ADR-0005](0005-mandatory-auth-and-workout-sync.md) (account, completed-workout backup). Does not change how completed workouts are backed up. Design: [`docs/superpowers/specs/2026-11-28-programs-replace-plans-design.md`](../superpowers/specs/2026-11-28-programs-replace-plans-design.md), "Stage 2"; plan: [`docs/superpowers/plans/2026-11-29-programs-replace-plans-stage-2.md`](../superpowers/plans/2026-11-29-programs-replace-plans-stage-2.md).

## Context

After stage 1 every workout a user trains from lives in a program. ADR-0005 and AGENTS.md list custom plans as never backed up, so a user who builds or edits a program loses it with the phone. The owner decided on 2026-11-28 that custom programs are backed up, with one versioned record per program.

## Decision

1. **What is backed up.** Every non-archived program the user has (created in the app, or added from the catalogue and possibly edited), with the workouts its days use, each workout's exercise rows (prescription: sets, reps or duration, rest, notes) and a **full exercise snapshot** per row (id, name, muscle group, equipment, movement category, input mode, primary and secondary muscles, built-in flag), so a restore never depends on the catalogue being present.
2. **What is not.** Sessions (those follow ADR-0005), which program days were done or missed, which program is active and when it was activated (all stay on each phone), health data, catalogue content, local creation times.
3. **Shape.** One JSON aggregate per program, `schema_version: 1`, strict (additional fields rejected at every level), at most 512 KiB, 30 workouts, 100 exercises per workout, exactly 7 days. The authority is `northstar_private.validate_program_v1`; the field table is in [SYNC_PROTOCOL.md](../SYNC_PROTOCOL.md#cloud-program-payload-phone-to-supabase-schema_version-1).
4. **Server.** `program_records`, hash-only `program_sync_operations` receipts, a separate per-owner change counter and restore epoch, `sync_program` (the `sync_workout` pattern: operation UUID replay, server expected-revision compare-and-set, sticky tombstones) and the `get_program_changes` owner feed. Workout tables, RPCs and cursors are untouched.
5. **Phone.** A separate program outbox, remote state and restore cursor, written in the same ObjectBox transaction as every program content change. Activating a program writes nothing to the outbox. Archiving a program sends a delete (tombstone). A save whose snapshot would pass 512 KiB is refused ("This program is too big to back up. Remove some notes or exercises.") so nothing is ever stuck in the outbox.
6. **Retention.** Records until the user archives the program or deletes the account; tombstones for the account lifetime; receipts for 90 days, pruned by a daily pg_cron job beside the workout one. Deleting the `auth.users` row cascades to all of it.
7. **Restore.** Foreground, after the workout pull. A restored program arrives inactive.
8. **Conflicts.** Deletion wins: a tombstone archives the local program even when this phone has an unsent edit, and the user is told once. An edit that finds the server revision moved keeps both: the phone's version becomes a new, inactive program "<name> (this phone)", the cloud version is imported under the original id (which keeps its active flag and this week's sessions), and the Programs page says once "We kept both versions. Your copy is named <name> (this phone)." An archive whose revision moved is retried against the newer revision.
9. **Export.** The cloud JSON export (#27) gains a `programs` array of the stored payloads (no tombstones).

## Consequences

- Two phones that each add the same catalogue program keep two programs (no matching by `sourceId`); the user can archive one.
- Which program is active, and the done and missed marks, are per phone, so a restored phone starts with no active program and a fresh week.
- Deploy order: the migration `20261129090000_program_backup.sql` must be deployed (manual Codemagic `supabase-database` job) before any app build that uploads programs. Until then, program uploads fail without affecting workout sync.
- The privacy page, the account deletion page, AGENTS.md data ownership, CLOUD_SYNC.md and SYNC_PROTOCOL.md are updated with this ADR.
- Any further program data (done marks, active flag, sessions) or a change in scope needs a new ADR.
