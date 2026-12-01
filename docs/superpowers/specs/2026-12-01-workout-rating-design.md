# Rate how a workout felt (issue #126)

Status: design, 2026-12-01. Owner: Adi. Phone (Flutter, `apps/mobile`) and
Supabase (`supabase/`). Needs a new ADR (backup scope).

## Why

People want to remember how a session went: "felt strong", "shoulder
niggle", "short on sleep". Today a finished strength workout keeps only its
sets. Activities already have an effort score, strength workouts have
nothing. Idea taken from workout-cool's session rating; no code or text is
copied.

## Decisions by Adi (2026-12-01)

- **Scale 1 to 10 for everything**, the same as the activity effort that
  already exists. No 1 to 5 scale.
- **Walks, runs and other activities keep their effort as it is.**
- **Back up**: the rating and the note are backed up, restored on a new phone
  and included in the JSON export.
- **Approach A** (below).

## Approaches considered

- **A. Rating and note on the workout (chosen).** Every finished phone
  workout may carry an optional 1-10 "How did it feel?" (strength) and an
  optional note (all). Activities keep their effort, which plays the role of
  the rating, and get the note. Both can be edited later on the history
  page.
- B. One shared effort for all: move the activity effort onto the workout.
  Changes data already backed up, needs a data migration, no visible gain.
- C. Like A, Finish only, no later edits. Smaller, but mistakes stay.

## Goals

- Finish sheet of a **strength** workout: optional "How did it feel?" 1 to
  10 and an optional note. Skipping both is the default and always works.
- Finish sheet of an **activity**: the existing optional effort 1 to 10,
  plus the optional note.
- History detail page: shows the rating (or effort) and the note, and an
  **Edit** action changes them later, for phone and Apple Watch workouts.
- Backed up, restored and exported.

## Non-goals

- Not fed into energy, training load or any score (a separate issue after a
  validity review, as #126 says).
- Not written to Apple Health / Health Connect.
- Not on the watches (Apple Watch or Wear OS): no rating on the watch, no
  change to `contracts/`.
- No editing of anything else in a finished workout (sets, times).

## Anti-goals

- Finishing a workout must never be blocked or slowed by the rating.
- An edit must never lose or overwrite a newer version from another phone
  silently: it follows the existing revision compare-and-set and conflict
  review.
- A missing rating is shown as nothing, never as 0.
- The note never reaches telemetry, logs or Health.

## Design

### 1. Data

`WorkoutSessionEntity` gains two local fields (new properties, fresh UIDs,
generated code and `objectbox-model.json` committed, old-database test):
- `feel`: int, 0 = none, else 1..10. Used for strength workouts only. For an
  activity the existing activity `effort` is the value; `feel` stays 0.
- `note`: String, empty = none, trimmed, at most **500 characters**
  (Claude's call; the UI counts characters and stops input at 500).

### 2. Cloud payload (v1, backup scope change)

The `sync_workout` v1 payload gains two optional top-level keys:
- `feel`: integer 1..10, or absent/null.
- `note`: string of 1..500 characters after trimming, or absent/null.

`schema_version` stays 1. The server validator
(`northstar_private.validate_workout_v1`) is extended by a new migration in
the same style as `20261129120000_workout_activity.sql`: allow the two
keys, reject anything else (wrong type, out of range, over 500 characters,
`feel` on an activity) with 22023. The stored row keeps them in the payload
as today. pgTAP covers accept and reject cases. The progress RPC is
unchanged.

Restore (`workout_restore_feed.dart`) and the importer accept and store both
keys; the JSON export carries them as stored. An older build restoring a
workout with these keys rejects the unknown key: nothing is released, so the
owner updates both test devices (same as ADR-0018).

**Deploy order:** the migration must be deployed (manual Codemagic
`supabase-database` job) before any build that uploads a rating or note.

A new ADR (next number) records the backup-scope change: the user's note is
free text they type, kept in their own backup and export, never in
telemetry. `docs/PRIVACY_POLICY_INPUTS.md` gets a line for it. AGENTS.md
data ownership, `docs/CLOUD_SYNC.md` and `docs/SYNC_PROTOCOL.md` are
updated.

### 3. Finish

- Strength: the Finish confirmation gains a "How did it feel?" row of 1 to
  10 (kit chips or the existing effort picker used by activities) and a
  "Note" field (kit text input, multiline, 500 max). Both are written in the
  same finish transaction as today (same outbox entry); nothing is written
  if both are empty. The exercise swap prompt (#122) still works.
- Activity: the existing activity finish sheet keeps its effort and gains
  the same note field.

### 4. Edit later

- History detail (phone workouts, activities and Apple Watch workouts) shows
  "Felt 7/10" (strength) or the effort (activity) and the note, or an "Add
  how it felt" link when both are empty.
- Edit opens a kit sheet with the same controls. Save is a new repository
  operation `updateWorkoutReflection({sessionUuid, feel, note,
  expectedRevision})`: one ObjectBox transaction that changes only those
  fields (or the activity effort), advances the session revision and writes
  the outbox entry for the new revision, the same contract as finish. "Saved"
  shows only after the commit.
- A stale revision (the workout changed meanwhile, for example a restore)
  throws `WorkoutRevisionConflict`; the sheet reloads and says "This workout
  changed. Check and save again."
- A server conflict (edited on two phones) goes through the existing
  conflict review unchanged.
- A deleted workout cannot be edited.

### 5. Clarifications (from the builder check)

- **Edits are new revisions.** The server already takes an expected
  revision and the outbox already queues a higher local revision behind an
  unacknowledged one, but no path has uploaded a second non-delete revision
  of a completed workout yet. The plan adds explicit tests for: an edit
  upload at revision 2+, its replay, and restoring an edit onto a phone that
  already holds the workout.
- **Delete clears them.** Deleting a workout clears `feel` and `note` locally
  and in acknowledged outbox payloads, the same way `clearActivityValues`
  clears activity values, and a restored tombstone clears them too (Claude's
  call).
- **Edit while the first upload is pending** is allowed: the edit is saved
  locally and its upload waits behind the earlier one, as the outbox already
  does. **Edit is disabled** while the workout waits on conflict review
  ("Resolve the backup conflict first") and for an old workout with no
  backup record (the importer's untracked case) (Claude's calls).
- **Conflict review** shows `feel` and `note` in both versions, so a
  note-only conflict is visible. "Keep mine" and "take theirs" still replace
  the whole workout (Claude's call).
- **Export lag.** The export reads the cloud backup, so an edit that has not
  uploaded yet is not in it. Noted in the ADR (Claude's call).

## Tests (TDD)

- Domain/storage: fields persist across store reopen; old-database
  migration; finish writes them atomically with the outbox; empty values
  write nothing; 500-character limit and trimming; update operation (revision
  bump, outbox entry, stale revision, deleted workout, activity effort path,
  Apple Watch origin).
- Payload: outbox payload includes the keys only when set; restore accepts,
  stores and round-trips them; export includes them; an activity never sends
  `feel`.
- Server (pgTAP): accept null/absent, 1, 10 and a 500-character note; reject
  0, 11, a decimal, a string `feel`, a 501-character note, `feel` on an
  activity.
- Widget: Finish sheet (skip, rate, note, large text, light/dark), activity
  finish note, history display, edit sheet, conflict message.
- Guards: kit, calm UI and wording guards pass.

## Left to the builder

The exact rating control (as long as it is a kit component and matches the
activity effort picker), copy beyond what is above, file and provider names,
and the migration file name.
