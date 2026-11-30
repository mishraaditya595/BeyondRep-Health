# UX simplify stage 3: routine programs on the server and contract — implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Supabase stores and serves programs as an ordered routine, using payload v2 with an `order` list instead of 7 weekday `days`. Every stored v1 program is converted. The rule is written down once, as contract golden cases that the stage 4 phone migration will reuse.

**Architecture:** One new migration adds `validate_program_v2` and a pure conversion function `program_v1_to_v2`, converts the stored rows, and changes `sync_program_internal` so that a v1 upsert is validated as v1, converted and stored as v2. Old TestFlight builds therefore keep backing up during the changeover. Reads (the restore feed and resolution lookup) return v2 only, and a current build pauses program restore on `newer_schema` once its own change comes back as v2 (Retry does not clear it until updated). A new contract folder `contracts/program_backup/v2/` has valid, invalid and conversion fixtures, mirrored by a Python check, and ADR-0019 records the decision.

**Tech Stack:** PostgreSQL 15 (Supabase), pgTAP, Python 3 `unittest`.

**Spec:** `docs/superpowers/specs/2026-11-30-ux-simplify-design.md`, section 3 ("Backup (Supabase), new ADR-0019") and "Stages". Executors read both.

**Change from the spec's staging (decided here, told to Adi):** the catalogue schema change (`week` → `workouts`), its validator, content, phone parser and release move to stage 4. Two reasons:
- Its parser change is part of the app model that stage 4 rewrites, and doing it here would mean building a throwaway compatibility model.
- A catalogue release published before the app can read it would break the program library in current builds.

The spec's "reject v1 writes" also becomes "accept a v1 write and store it as v2" for the changeover. Without that, running the `supabase-database` job for any reason before stage 4 ships would stop program backup in every current build.

## Global Constraints

- **Payload v2 top-level keys, exactly:** `schema_version` (2), `program_id`, `name`, `description`, `source_id`, `source_release`, `order`, `workouts`. All are required, with no extra keys.
- **`workouts`** keeps v1's rules unchanged: 0 to 30, unique UUIDs, exercises 1 to 100, row, prescription and snapshot checks.
- **`order`:**
  - It is an array of 0 to 30 lowercase hyphenated UUID strings, with no duplicates.
  - Its set equals the set of `workouts[].workout_id` exactly. Every workout appears once, and nothing outside `workouts` appears.
  - It is empty only when `workouts` is empty.
- **Unchanged:** the 512 KiB cap (524288 bytes, measured as `octet_length(payload::text)`), revision compare-and-set, op-UUID replay receipts, tombstones, RLS, the restore epoch and the envelopes (`get_program_changes` and `get_program_for_resolution` keep envelope `schema_version` 1, and the payload carries its own version).
- **Errors:** all validation errors stay SQLSTATE 22023. A payload `schema_version` other than 1 or 2 raises `unsupported program schema_version`. A v2 `order` problem raises `invalid program order`, or `order refers to an unknown workout`, or `workout missing from order`.
- **Conversion rule `program_v1_to_v2(v1) -> v2`, pure and deterministic:**
  - `order` is the non-null `days[].workout_id` sorted by `day_index`, with repeats dropped (the first occurrence is kept). Any workout listed in `workouts` that no day uses is then appended, in `workouts` array order.
  - `first_day_weekday` and `days` are dropped, and `schema_version` becomes 2.
  - `workouts`, `name`, `description`, `source_id` and `source_release` are copied unchanged.
  - An all-rest program with no workouts becomes an empty `order`.
- **The stored-row conversion keeps `server_revision`, `server_change_seq` and `updated_at`.** No phone sees a conflict and nothing is re-fed. A phone that later reads the row gets v2.
- **No app (Dart) changes** in this stage. The v1 contract folder stays because the Dart payload test still reads it until stage 4. Its README gets a line saying v2 replaces it on the server.
- **Public repository:** synthetic UUIDs and names only, and no hosted project ref.
- **Deployment:** the manual `supabase-database` Codemagic job, run by Adi. With v1 accepted, it is safe at any time after merge.

## Review Focus

1. **Replay across the migration.** An op UUID that was first sent as v1 before the migration and is retried after it with the same body returns `replay: true` with the stored result, and is not rejected. Pin it in Task 2 (the receipt hash is over the request as sent, so a v1 retry hashes the same).
2. **A v1 upsert after the migration** with an expected revision taken before the migration still applies (the revision was kept), and stores v2. Pin it in Task 2.
3. **Conversion edge cases:**
   - A, B, A becomes [A, B].
   - All-rest with 0 workouts becomes [].
   - An unused workout is appended.
   - Seven different workouts keep their day order.
   - A program whose day 0 is rest starts with day 1's workout.

   Pin these as contract conversion cases (Task 1), in pgTAP (Task 2) and in Python (Task 1).
4. **Size.** Conversion drops `days` but appends one id per unused workout, so a v1 payload just under 512 KiB can grow (by at most 30 * 38 bytes). The converted form is validated as v2, so one that exceeds the cap is rejected with 22023 and nothing is stored. Pin it in pgTAP: a 524288-byte v1 payload with used workouts is accepted, and one with 30 unused workouts is rejected.
5. **Tombstones and deleted rows** (`payload` null) are untouched by the conversion `UPDATE`. Pin it in Task 2.

---

### Task 1: Contract v2 and conversion goldens

**Files:**
- Create: `contracts/program_backup/v2/README.md`
- Create: `contracts/program_backup/v2/fixtures/valid/`:
  - `empty.json` (0 workouts, `order` [])
  - `minimal.json` (1 workout)
  - `full.json` (3 workouts covering every exercise field the v1 `full.json` covers)
  - `thirty_workouts.json`
- Create: `contracts/program_backup/v2/fixtures/invalid/`:
  - `thirty_one_order.json`
  - `duplicate_order.json`
  - `unknown_order_id.json`
  - `workout_missing_from_order.json`
  - `has_days_key.json`
  - `has_first_day_weekday.json`
  - `schema_version_1.json`
  - `uppercase_order_id.json`
  - `extra_program_key.json`
  - v2 copies of v1's `bad_input_mode`, `empty_name`, `extra_exercise_key`, `reps_max_below_min` and `reps_with_duration`
- Create: `contracts/program_backup/v2/conversion/<case>.json`, each `{"v1": {...}, "v2": {...}}`, with these cases:
  - `alternating_repeat` (A on days 0 and 4, B on day 2, so [A, B])
  - `ppl_six_day` (P, L, Lg, P, L, Lg, rest, so [P, L, Lg])
  - `all_rest_empty`
  - `unused_workout_appended`
  - `seven_distinct`
  - `rest_first_day`
- Create: `tool/test_program_backup_v2_contract.py`
- Modify: `contracts/program_backup/v1/README.md` (one line: "Superseded on the server by v2 (ADR-0019); kept for the app until stage 4.")

**Interfaces:**
- Produces:
  - In the Python test: `program_v2_errors(doc) -> list[str]`, mirroring the Global Constraints, and `convert_v1_to_v2(doc) -> dict`.
  - Reuse `program_errors` from `tool/test_program_backup_contract.py` for the v1 side by importing it. Do not copy it.

- [ ] **Step 1: Write failing tests** in `tool/test_program_backup_v2_contract.py`:
  - `every valid fixture has no errors and is at most 524288 bytes` (at least 4 fixtures)
  - `every invalid fixture has at least one error` (at least 14 fixtures)
  - `each conversion case: v1 is valid v1, v2 is valid v2, and convert_v1_to_v2(v1) == v2` (at least 6 cases)
  - `conversion never grows a payload`
  - `fixtures are synthetic` (the same rule as the v1 synthetic-data test)
- [ ] **Step 2:** Run `python3 -m unittest tool.test_program_backup_v2_contract`. Expected: FAIL (no fixtures).
- [ ] **Step 3:** Write the fixtures, the cases and the two functions.
- [ ] **Step 4:** Run it again and expect PASS. Then run `python3 -m unittest discover -s tool -p 'test_*.py'` and expect all OK.
- [ ] **Step 5:** Commit `feat(contracts): program backup v2 with routine order and v1 conversion cases`.

### Task 2: Migration, validator, conversion and pgTAP

**Files:**
- Create: `supabase/migrations/20261130100000_program_routine_v2.sql`
- Create: `supabase/tests/program_routine_v2.test.sql`
- Modify: `supabase/tests/program_sync.test.sql`. Its v1 cases now prove "accepted and stored as v2". Every assertion that read back a stored v1 payload checks the v2 conversion instead. The v1 shape-rejection cases stay, because v1 is still validated as v1.

**Interfaces:**
- Produces:
  - `northstar_private.validate_program_v2(p_payload jsonb) returns void`. It uses the same structure as `validate_program_v1`, with the key set and the day loop replaced by the `order` checks. Share the workouts block by moving it into `northstar_private.validate_program_workouts(p_workouts jsonb) returns void`, called by both validators, so the rules cannot drift. `validate_program_v1` is redefined to call it, with no change in behaviour.
  - `northstar_private.program_v1_to_v2(p_payload jsonb) returns jsonb`: immutable, pure, and assumes valid v1.
  - In `sync_program_internal`, on upsert:
    - The payload's `schema_version` decides the path. 2 means `validate_program_v2`. 1 means `validate_program_v1`, then the stored payload is `program_v1_to_v2(p_payload)`. Anything else raises `unsupported program schema_version`.
    - The receipt hash stays over the payload as received.
    - Everything else in the function is unchanged. Redefine it with `create or replace` and the same signature, owner, grants and `security definer` settings as the original.
  - A one-time `update public.program_records set payload = northstar_private.program_v1_to_v2(payload) where payload is not null and payload->'schema_version' = '1'::jsonb;`. It does not touch the revision, change sequence or `updated_at`.
  - Grants: the new private functions are not executable by `anon` or `authenticated`. Update the allow-list check in `supabase/tests/catalog.test.sql` (about L228) only if it lists private functions exhaustively.

- [ ] **Step 1: Write failing pgTAP tests** in `program_routine_v2.test.sql`, following the `program_sync.test.sql` setup (users, `pg_temp.try_*` helpers, JWT claims, rollback):
  - v2 valid: empty, one workout, 30 workouts.
  - v2 invalid, rejected with 22023: 31 entries, a duplicate, an unknown id, a workout missing from `order`, a `days` key, a `first_day_weekday` key, an uppercase id, and `schema_version` 3 with the message `unsupported program schema_version`.
  - `program_v1_to_v2` gives the expected output for the six contract conversion cases. Write them inline as SQL literals that match the JSON files.
  - A v1 upsert is stored as v2 and the revision advances by 1.
  - A v1 retry with the same op UUID after storage returns `replay` true.
  - A v1 upsert with a pre-migration expected revision applies.
  - A stored v1 row converted by the migration `UPDATE` keeps its revision and change sequence. Insert it as v1 in the test, run the same `UPDATE` statement and check.
  - A tombstone stays null.
  - A 524288-byte v1 payload converts to at most 524288 bytes.
  - `get_program_changes` returns v2 payloads.
  - The anonymous and authenticated roles cannot execute `program_v1_to_v2`, `validate_program_v2` or `validate_program_workouts`.
- [ ] **Step 2:** Run the pgTAP suite and expect FAIL. Use the local runner the repository already uses:
  - If the Supabase CLI is available, run `supabase start && supabase db reset && supabase test db`.
  - Otherwise use PostgreSQL 16 locally, as stage 2 of programs did (see `docs/adr/0017-back-up-training-programs.md` or the ROADMAP for the exact command), and say in the report which runner was used.
  - If neither can run here, say so and rely on CI (`.github/workflows/supabase_sql.yml`, job `database`).
- [ ] **Step 3:** Write the migration.
- [ ] **Step 4:** Run the whole pgTAP suite. Expected: PASS, including the updated `program_sync.test.sql` and `catalog.test.sql`.
- [ ] **Step 5:** Commit `feat(supabase): store programs as routine payload v2 and convert v1`.

### Task 3: ADR-0019 and protocol docs

**Files:**
- Create: `docs/adr/0019-programs-as-ordered-routines.md` (status Accepted, 2026-11-30, by Adi). It amends ADR-0017. It records:
  - the routine model
  - payload v2
  - the conversion rule, with a pointer to the contract cases
  - the changeover: v1 is accepted and stored as v2, and reads are v2 only, so a current build, once its own change comes back as v2, pauses program restore with "update the app" until updated
  - that a v1 op retried after the migration replays safely
  - that the routine position is not backed up
  - that the catalogue change follows in stage 4
  - the deployment through `supabase-database`
  - the rollback: a forward migration to v1 is not provided. Restore is from the database backup, and there are no real users.
- Modify: `docs/SYNC_PROTOCOL.md`. Add a "Cloud program payload, schema_version 2" section, mark the v1 section as accepted-on-write only, and link the contract folder.
- Modify: `docs/ROADMAP.md`, `CLAUDE.md` (one Project state line for UX simplify stage 3) and `docs/RELEASE.md`. RELEASE.md gets a "UX simplify stage 3 (server)" list:
  - run `supabase-database`
  - check that 24/24 migrations are aligned
  - check that an existing program still backs up from the current TestFlight build
  - check that restore on a second phone with an old build shows the "update the app" note
- Modify: `supabase/RESTORE_RUNBOOK.md`, only if it describes the program payload shape.

- [ ] **Step 1:** Write the docs.
- [ ] **Step 2:** Run `python3 -m unittest discover -s tool -p 'test_*.py'`. Some doc and layout tests check the ADR index and links, so all must pass.
- [ ] **Step 3:** From `apps/mobile`, run `flutter test test/programs`. Expected: PASS and unchanged, which proves the app is untouched.
- [ ] **Step 4:** Run `git status` and confirm nothing stray. Commit `docs: ADR-0019 programs as ordered routines, protocol v2`.
