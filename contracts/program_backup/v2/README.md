# Program backup v2

Synthetic fixtures for the cloud program payload (`schema_version` 2) that Supabase stores and serves (ADR-0019). A program is an ordered routine: `order` lists the workout ids in the sequence the person does them, and `workouts` carries the workouts. It replaces v1's seven weekday `days` and `first_day_weekday`.

Top-level keys, exactly: `schema_version` (2), `program_id`, `name`, `description`, `source_id`, `source_release`, `order`, `workouts`. `workouts` follows v1's rules unchanged. `order` is 0 to 30 lowercase hyphenated UUIDs with no duplicates, and its set equals the set of `workouts[].workout_id` (empty only when `workouts` is empty). The server authority is `northstar_private.validate_program_v2`.

- `fixtures/valid/*.json` must pass and `fixtures/invalid/*.json` must each fail the Python mirror in `tool/test_program_backup_v2_contract.py`.
- `conversion/*.json` hold `{"v1": ..., "v2": ...}` pairs. `program_v1_to_v2` (server) and `convert_v1_to_v2` (Python) must turn each `v1` into exactly its `v2`, and the stage 4 phone migration reuses them. The rule: `order` is the non-null `days[].workout_id` sorted by `day_index` with repeats dropped (first kept), then every workout no day uses, in `workouts` order. `first_day_weekday` and `days` are dropped and `schema_version` becomes 2.

All identifiers and names are fictional. Never add real data.
