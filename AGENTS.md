# BeyondRep agent operating agreement

Applies to every AI coding, design, test and review agent, and to humans. Nested `AGENTS.md` files in `apps/mobile/`, `apps/watch_os/`, `apps/wear_os/` and `apps/website/` add rules for that app: read the one for the app you touch.

## Project status

Nothing is released. Merged, deployed, device-verified and released are different states: say "implemented in source" for merged work and never call something released, deployed or device-verified unless [docs/RELEASE.md](docs/RELEASE.md) records it. Check [docs/ROADMAP.md](docs/ROADMAP.md) (source of truth for what is built) before describing status. In `codemagic.yaml` only `mobile-ios-testflight`, `mobile-android-release`, `supabase-database` and `supabase-functions` are real jobs, and none has a recorded hosted run; every other workflow is a template that intentionally fails. Never report any of them as a working build. The Supabase backend is development-only (setup: `docs/CONTRIBUTOR_SUPABASE_SETUP.md`).

## What to read first

Read `README.md` and this file. External contributors also read [CONTRIBUTING.md](CONTRIBUTING.md). Then read only what your change touches:

| Touching | Read |
| --- | --- |
| UI | `docs/DESIGN_SYSTEM.md` (with `prototypes/performance-v2/` as visual authority) |
| Storage, ObjectBox | `docs/OBJECTBOX.md`, `docs/ARCHITECTURE.md` |
| Sync, Supabase, accounts | `docs/CLOUD_SYNC.md`, `docs/SYNC_PROTOCOL.md`, ADR-0003, ADR-0005, `docs/SUPABASE_CODEMAGIC_DEPLOY.md` |
| Health data | `docs/HEALTH_DATA.md`, the health ADRs (0008, 0011, 0013, 0014, 0016) |
| Watches, `contracts/` | `docs/WEARABLES.md`, ADR-0012 (Apple Watch), ADR-0015 (Wear OS) |
| Catalogue (`catalog/`, `scripts/catalog_build.py`) | `docs/CATALOG.md` |
| Telemetry | `docs/FIREBASE_PRIVACY.md` |
| Codemagic, CI | `docs/CODEMAGIC.md` |
| Reviews | `docs/REVIEW_GUIDE.md` |

Decisions live in `docs/adr/`. Monorepo boundaries are in `docs/REPOSITORY_LAYOUT.md`.

## Commands

Flutter project root is `apps/mobile/` (the repository root has no `pubspec.yaml`). Flutter 3.47.7 stable.

```sh
cd apps/mobile
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test                                   # all tests
flutter test test/app_test.dart                # one file
flutter test --plain-name "<test name>"        # one test
dart run build_runner build --delete-conflicting-outputs   # ObjectBox codegen; commit objectbox.g.dart + objectbox-model.json
flutter run --dart-define-from-file=supabase.local.json    # needs your own Supabase project
flutter build apk --debug --no-pub

# repository, protocol, catalogue and Codemagic checks (from the repository root)
python3 -m pip install -r tool/requirements-ci.txt
python3 -m unittest discover -s tool -p 'test_*.py'
python3 -m unittest tool.test_protocol_contract    # one module

# Wear OS core (no Android SDK needed); full app needs JDK 17 and Android SDK 35
cd apps/wear_os && ./gradlew :core:test -Pbeyondrep.coreOnly=true
cd apps/wear_os && ./gradlew :app:assembleDebug

# watchOS proof target (macOS)
cd apps/watch_os && xcodegen generate --spec project.yml
xcodebuild -project BeyondRepWatch.xcodeproj -scheme BeyondRepWatch -configuration Debug \
  -sdk watchsimulator -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build

# website (Node 22.23.4+)
cd apps/website && npm ci && npm test && npm run build && npm run check-links
```

Swift (`apps/watch_os`, `swift test` in `BeyondRepWatchCore`), Android `:app`, pgTAP and Semgrep run on GitHub CI only unless you have macOS, the Android SDK or PostgreSQL locally. Semgrep (`semgrep/ci`) needs the `SEMGREP_APP_TOKEN` secret; see `docs/SEMGREP.md`. Say which checks you did not run.

`tool/test_*.py` pin README asset paths, repository layout, Codemagic config, permissions and protocol fixtures: moving files or editing `codemagic.yaml` can break them. Guard tests in `apps/mobile/test/` pin UI rules: `design_kit_guard_test.dart` (kit only), `calm_ui_guard_test.dart` (calm rules in `docs/DESIGN_SYSTEM.md`), and `plan_wording_guard_test.dart`, `routine_wording_guard_test.dart`, `energy_wording_guard_test.dart` (no user-visible "plan", weekday-program or "readiness" wording). Fix the code, not the guard.

## External contributions

These rules apply to every pull request from someone other than the maintainer, including PRs written wholly or partly by an AI agent.

1. **Open scope:** UI and accessibility using the existing component kit, tests for existing behavior, documentation, `apps/wear_os/` and `apps/watch_os/` non-recording UI, and bug fixes with a failing test. Work from an open issue and link it in the PR.
2. **Maintainer-approved issue required first** (a PR without one will be closed): `supabase/`, `apps/mobile/lib/features/sync/`, `apps/mobile/lib/features/account/`, `apps/mobile/lib/core/storage/`, ObjectBox entities or `objectbox-model.json`, `contracts/`, `.github/workflows/`, `codemagic.yaml`, `docs/adr/`, platform permissions, new dependencies, and anything touching health data, authentication, sync or telemetry.
3. **Do not modify** `prototypes/performance-v2/`, `LICENSE`, `.github/CODEOWNERS` or the data ownership rules below.
4. **AI disclosure:** state in the PR whether an AI agent wrote any of it and which one. The human who opens the PR is accountable for it: they must have read the whole diff, run the checks themselves, and be able to answer review questions without relaying them to the agent.
5. **Honest evidence:** list the checks you actually ran. Contributors without physical devices, watches or a Supabase project write "not run" for those items; never tick a box you did not verify.
6. **Small and focused:** one issue per PR, no drive-by refactors, formatting churn or renames. Large or speculative PRs will be closed and can be reopened as smaller pieces.
7. Use synthetic data only. Never commit keys, `supabase.local.json`, real health exports or personal data.

## Agent workflow

1. Inspect the current code and tests first. Write a short plan naming the data owner, device behavior, permissions, recovery tests and changed files. Each step names the check that verifies it.
2. **Test first.** Write a failing test before the code for every behavior change, and start every bug fix with a failing test.
3. Work in a task branch; keep PRs small and independently reviewable; split large work into stages that each ship and verify on their own. Agents may branch, implement, run tests, open PRs and address review findings. **Never merge into `main`**, self-approve, override a check, or claim CI ran when it did not.
4. Write the minimum code that solves the task: no speculative features, single-use abstractions or unrequested error handling, except where the durable write and conflict contract requires it. Every changed line traces to the task; match the surrounding code's style. Report unrelated dead code instead of removing it; no unrelated formatting.
5. Ask when data ownership, sync or permissions are ambiguous instead of guessing. State other assumptions.
6. Before handing off, run format, analyze and `flutter test` (and the checks of any other app or tool you touched). Native, persistence and watch integration also need runtime and real-device tests: record them as not run when you cannot run them, with the risks.
7. When paths move, update `docs/REPOSITORY_LAYOUT.md`, the README and build docs. A change to policy, provider choice, backup scope or watch ownership needs a new numbered ADR in `docs/adr/`.

## Code conventions

- `apps/mobile/lib/` has `app/` (app shell, navigation, theme), `core/design/` (component kit, tokens), `core/storage/` (account-bound ObjectBox) and feature-first modules in `features/`. Widgets render Riverpod state; go_router owns routes; repositories and mappers isolate ObjectBox, Supabase, HealthKit/Health Connect and platform channels. Never call a network, storage or health SDK from a widget.
- **Use the component kit in `apps/mobile/lib/core/design/`; never invent UI components.** Features must not call raw `TextField`, `DropdownButton`, `AlertDialog`, `showDialog`, `showModalBottomSheet`, `ChoiceChip`/`FilterChip` or `SnackBar`. If something is missing, extend the kit first, theme-first, in its own small change.
- Support light and dark, phone and tablet (two columns from 840 dp, primitives in `lib/core/design/layout.dart`), split screen, text scaling, accessibility, safe areas, reduced motion and low-end Android.
- Test loading, empty, stale, denied, failure and retry, offline, process death, duplicates and account separation where they apply.
- `apps/watch_os/` (SwiftUI, XcodeGen) and `apps/wear_os/` (Kotlin/Compose, Gradle) are independent native apps. Phone and watches share only the language-neutral JSON contracts in `contracts/` (`workout_sync/v1` and `v2`, `watch_link/v1`, `program_backup/v1` and `v2`), never Dart models. Watch Swift sources live only in `apps/watch_os/Sources`.
- Never modify `prototypes/performance-v2/` (the original HTML prototype). No monorepo-wide Dart workspace until a second production Dart package exists.
- No watch UI may show a session as saved before its local journal commit succeeds.
- Respect ObjectBox stable model UIDs; commit generated code and `objectbox-model.json`; test migrations against an old database.

## Data ownership hard rules

- **ObjectBox phone:** durable BeyondRep workouts, exercises, sets, plans, in-progress checkpoints, outbox, export receipts, local activity routes and explicitly opted-in paired-device replicas (ADR-0023; no server route data); only temporary, authorized health caches.
- **Supabase:** authenticated sync/backup of **completed** BeyondRep phone workouts (finished by the user) and essential exercise/set snapshots, of the user's non-archived training programs with their workouts and exercise snapshots (ADR-0017), and of completed phone activity summaries (kind, distance, moving time; never routes, calories or heart rate; ADR-0018), including the optional 1-10 rating and typed note of a completed workout (ADR-0020); tombstones preserve deletions. Everyone requires an account. Authenticated users can save offline and synchronize later. In-progress, paused and discarded sessions, local rest/checkpoint state, old standalone plans, templates, catalog, which program is active and program day done/missed marks, health caches, imported workouts and platform vitals are **never** backed up in this phase, except that completed workouts logged on the BeyondRep Apple Watch are backed up by the phone after durable import (ADR-0012, owner decision 2026-11-26). See ADR-0005.
- **HealthKit/Health Connect:** source of user-authorized physiological measurements. Only app-owned completed workout **summaries** may be exported, with separate write permission, platform record identity and dedup receipts. Never fabricate calories/readiness or show missing as zero.
- **Firebase Crashlytics/Analytics:** decided provider but disabled/unconfigured until reviewed consent/redaction. Never collect user notes, health measurements, workout values, tokens, source/device IDs or raw API errors. Sentry is no longer the selected solution.
- **Authentication/identity:** everyone must register/sign in before entering workout features (no guest mode); initial login requires internet. Returning authenticated users may save offline. Never keep tokens in ObjectBox or service_role/secret keys in Flutter or Git; account-scoped RLS and replay-safe RPC; never attach local workouts to a different account.

## Durable write and conflict contract

- Local workout edit and `SyncOutbox` entry commit atomically. Show saved only after local commit. Cloud retries keep the same operation UUID, use **server-enforced expected revision compare-and-set**, preserve conflict versions and use durable ACK before dequeue.
- Watch logs its own set and event durably, phone records set+inbox receipt atomically, phone ACKs, then independently attempts Supabase backup. ACK from phone != cloud backup.
- WatchOS: native HealthKit workout engine, watch-origin `HKWorkout` saved once and never duplicated by phone. Wear OS: native Health Services session, one chosen platform export writer.
- Permission revocation invalidates cached health reads. Platform health data can **never** flow into cloud workout backups or Firebase telemetry.

## Deploys and ordering

- Agents never deploy. Supabase migrations and Edge Functions reach the hosted project only through the manual Codemagic `supabase-database` and `supabase-functions` jobs, run by the owner (preview, then deploy, with the full 40-character reviewed commit SHA). Do not apply migrations through the Supabase MCP connector or CLI. See `docs/SUPABASE_CODEMAGIC_DEPLOY.md`.
- A migration that the app depends on must be deployed **before** any app build that uploads the new data. Say so in the PR and in `docs/RELEASE.md`.
- Catalogue content changes go through `scripts/catalog_build.py` and the rules in `docs/CATALOG.md` (IDs are permanent, an exercise's mode never changes, never edit a generated migration).
- Do not add automatic triggers, signing references, credential groups, release artifacts or publishing to `codemagic.yaml` without owner approval and a privacy/security review. Keep the GitHub Actions gates until matching Codemagic validation passes, then avoid duplicate builds. See `docs/CODEMAGIC.md`.

## Secrets in a public repository

This repository is **public**. Anything committed, including in later-deleted commits, PR text, issue comments and CI logs, should be treated as published.

- **Never commit** signing material or credentials: Apple `.p8`/`.p12`/`.cer`/provisioning profiles, Android keystores and `key.properties`, `.env` files, `supabase.local.json`, Supabase service-role/secret keys, database passwords, personal access tokens, SMTP/Brevo keys, Firebase config files or service-account JSON. `.gitignore` blocks these and `tool/test_repository_layout.py` fails CI if one is tracked; never weaken either to make a commit pass.
- **Where secrets live:** Codemagic protected variable groups and integrations (signing, `ns_supabase_deploy`, `ns_mobile_supabase_public`), the Supabase dashboard (Auth/SMTP) and GitHub Actions secrets. Reference them by name only.
- **Hosted identifiers stay out of the source too:** do not hard-code the hosted Supabase project ref/URL or the publishable key. It is injected at build time via `--dart-define`, never committed. Use placeholders like `YOUR_PROJECT_REF` in docs.
- **No real personal data:** use synthetic users, emails and workouts in tests, fixtures, docs and screenshots. Never paste real user emails, JWTs, OTP codes or exported health data into commits, PRs or logs.
- **Agents:** before committing, check `git status` for unexpected files, and never print secret values in commands, logs or PR descriptions. If a secret is ever pushed, tell the owner immediately: **rotate it first** (deleting the commit is not enough), and only rewrite history with explicit owner approval.

## Review completion checklist

Every PR states: **why / changed behavior / data ownership / privacy / offline and sync state / UI light, dark and tablet evidence / tests actually run / failure and rollback / deferred functionality / deploy order**. A reviewer challenges serialization contracts, migrations, RLS and replays separately.
