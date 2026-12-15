# Program backup v2

Synthetic fixtures for the cloud program payload (`schema_version` 2) that Supabase stores and serves (ADR-0019). A program is an ordered routine: `order` lists the workout ids in the sequence the person does them, and `workouts` carries the workouts. It replaces v1's seven weekday `days` and `first_day_weekday`.

Top-level keys, exactly: `schema_version` (2), `program_id`, `name`, `description`, `source_id`, `source_release`, `order`, `workouts`. `workouts` follows v1's rules unchanged. `order` is 0 to 30 lowercase hyphenated UUIDs with no duplicates, and its set equals the set of `workouts[].workout_id` (empty only when `workouts` is empty). The server authority is `northstar_private.validate_program_v2`.

- `fixtures/valid/*.json` must pass and `fixtures/invalid/*.json` must each fail the Python mirror in `tool/test_program_backup_v2_contract.py`.
- An exercise snapshot's `input_mode` is one of the four loggable modes `reps_load`, `duration`, `duration_load` (load and time) and `distance_load` (load and metres), the last two since migration `20261215090000_distance_sets_and_carry_modes.sql`. `fixtures/valid/carry_and_sled_rows.json` holds a `duration_load` row with `target_duration_seconds` 30 and a `distance_load` row with sets and rest only; the phone decoder accepts it and `apps/mobile/test/programs/program_payload_test.dart` round-trips it like every valid file. The phone reads a well-formed `input_mode` it does not know (lowercase letters and underscores, other than `timed` and `reps`) as `newer_schema` and pauses program restore. The phone lifts a `newer_schema` pause once per app session (`clearNewerSchemaBlock`), so the same page is fetched again at each launch and pauses again until an update that knows the mode decodes it; any other unknown value is `invalid_change`. The phone keeps only the targets that fit a row's mode (reps for `reps_load`, seconds for `duration` and `duration_load`, none for `distance_load`) and drops the rest on restore. `supabase/tests/program_distance_modes.test.sql` builds the same payload.
- `conversion/*.json` hold `{"v1": ..., "v2": ...}` pairs. `program_v1_to_v2` (server) and `convert_v1_to_v2` (Python) must turn each `v1` into exactly its `v2`, and the stage 4 phone migration reuses them. The rule: `order` is the non-null `days[].workout_id` sorted by `day_index` with repeats dropped (first kept), then every workout no day uses, in `workouts` order. `first_day_weekday` and `days` are dropped and `schema_version` becomes 2.

All identifiers and names are fictional. Never add real data.

Stage 4 phone requirements (ADR-0019):

- Resend an outbox entry already attempted as v1 byte for byte as v1 under the same operation UUID; re-encode only never-attempted entries as v2.
- Match `order` ids to `workouts[].workout_id` case-insensitively (or lowercase both on decode): `order` is always lowercase, but `workouts` keeps the case v1 stored (the conversion lowercases only `order`).
- Clear a persisted `newer_schema` program-restore pause on upgrade, and tolerate a v1 payload in the decoder.
- The pgTAP conversion cases in `supabase/tests/program_routine_v2.test.sql` are retyped from these files, not loaded; keep them in step.
