# Program backup v1

Synthetic fixtures for the cloud program payload (`schema_version` 1) the phone sends to `sync_program` (ADR-0017). The field table is in [`docs/SYNC_PROTOCOL.md`](../../../docs/SYNC_PROTOCOL.md#cloud-program-payload-phone-to-supabase-schema_version-1); the server authority is `northstar_private.validate_program_v1`.

- `fixtures/valid/*.json` must decode and re-encode to exactly the same JSON in the Dart codec (`apps/mobile/test/programs/program_payload_test.dart`) and pass the small Python mirror in `tool/test_program_backup_contract.py`.
- `fixtures/invalid/*.json` must each be rejected by both.

All identifiers and names are fictional. Never add real data.

Superseded on the server by v2 (ADR-0019); kept for the app until stage 4.
