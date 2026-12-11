# Exercise images and logger stats (plan)

> **For agentic workers:** use superpowers:executing-plans, strict TDD (failing test first, then code, `dart format`, `flutter analyze`, run touched tests). Kit widgets only (AGENTS.md).

**Goal:** show Free Exercise DB drawings (downloaded from our Supabase Storage, cached) next to exercises in the logger and larger on the exercise page, plus a Volume/Sets/body-map strip in the logger.

**Architecture:** a public bucket `exercise-images` holds `v1/<exercise-id>/0.webp|1.webp` and `v1/index.json`. A repository downloads on demand into the OS cache directory; `NsExerciseImage` (kit) renders two crossfading frames or a muscle-coloured fallback tile. Exercise id equals `definitionUuid` (`builtin.v1.<slug>`), so the image key needs no extra mapping in the app.

**Spec:** `docs/superpowers/specs/2026-12-11-exercise-images-design.md` (approved by Adi 2026-12-11, incl. the Codemagic `supabase-storage` job).

## Global Constraints
- Phone only; no watch, ObjectBox, sync-contract or catalogue-schema change.
- Image URL base comes from the existing `SUPABASE_URL` dart-define; never commit a project ref or key. Service-role key only in the Codemagic group, never in Flutter or Git.
- Image requests carry no auth header, token or account id.
- Logger never waits on the network; a failed image is the fallback tile, never an error.
- Frames: WebP, longest side 360 px, each at most 40 KB. Cache-Control one year. Reduced motion shows frame 0 only.
- No `Image.network` or `http` in feature widgets (guard test).
- Warm-ups never count in Volume or Sets; drops count in volume; bodyweight rule from `bodyweight_volume.dart`.
- Python runs from the repository root: `python3 -m unittest tool.test_<module>`. Flutter from `apps/mobile`, with `export FLUTTER_ALLOW_ROOT=1 CI=true PATH=/tmp/claude-0/flutter/bin:$PATH`.

## Review Focus
- Offline on first view: fallback tile, no spinner loop, no exception.
- Corrupt or truncated download: never cached as valid; next try refetches.
- Two rows with the same exercise at once: one download.
- Index fetch fails or is stale: use the cached one; absent index means no images, not an error.
- Text scale 2.0 and tablet: logger header and strip do not overflow.

## Stage 1: hosting and pipeline (DB job needed)

### Task 1: Build script and mapping
**Files:** Create `scripts/exercise_images_build.py`, `tool/test_exercise_images_build.py`; modify `tool/requirements-ci.txt` (add Pillow).
**Interfaces (Produces):**
- `build_mapping(coverage: list[dict], fedb: list[dict], exercise_ids: set[str]) -> dict[str, str]` (our id to Free Exercise DB id; coverage `source` is the DB name; prefer outcome `covered`/`new` over `alias`; skip `stage2`/`stage3`; only ids in `exercise_ids`).
- `encode_frame(jpeg: bytes) -> bytes` (WebP, longest side 360, quality 72).
- `build_index(mapping, version: int) -> dict` giving `{"version":1,"frames":{"<our id>":2,...}}`.
- CLI `build --fedb-sha <sha> --out <dir>` (downloads pinned dataset, writes files and `index.json`, writes `catalog/images/mapping.json`) and `upload --dir <dir>` (Storage REST, env `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`, upsert, `cache-control: public, max-age=31536000, immutable`).
- [ ] Tests: mapping on a small synthetic coverage (alias vs covered precedence, stage2 skipped, unknown id dropped); `encode_frame` output is WebP, <=360 px, <=40 KB for a synthetic 850x567 image; index shape; the committed `catalog/images/mapping.json` targets exactly cover the coverage map's active targets (count from `catalog/coverage/free-exercise-db.json`).
- [ ] Implement, run `python3 -m unittest tool.test_exercise_images_build`, commit.

### Task 2: Bucket migration
**Files:** Create `supabase/migrations/20261211100000_exercise_images_bucket.sql`, `supabase/tests/exercise_images_bucket.test.sql`.
Insert bucket `exercise-images` (public, file_size_limit 51200, allowed_mime_types `image/webp,application/json`) idempotently, guarded by `to_regclass('storage.buckets') is not null`; no policy for client writes (default deny). pgTAP: bucket exists and is public, mime and size set, and `anon`/`authenticated` have no insert on `storage.objects`. If CI's Postgres has no `storage` schema the test is skipped with `skip()`. Check `tool/test_supabase_migration_reconciliation.py` still passes. Commit.

### Task 3: Codemagic `supabase-storage` job
**Files:** modify `codemagic.yaml`, `scripts/codemagic_supabase.sh` (accept job `storage`), `tool/test_codemagic_supabase.py`, `tool/test_codemagic_config.py`, `docs/CODEMAGIC.md`, `docs/SUPABASE_CODEMAGIC_DEPLOY.md`.
Manual only, same inputs and confirmations as `supabase-database` (action preview|deploy, exact project ref, full 40-char SHA) plus input `fedb_sha`; group `ns_supabase_deploy`; preview builds and prints counts and sizes, deploy also uploads. No triggers, no artifacts. Tests mirror the existing database-job tests. Commit.

### Task 4: Policy docs
**Files:** create `docs/adr/0025-exercise-images-supabase-storage.md`; modify `catalog/PROVENANCE.md`, `docs/CATALOG.md`, `docs/PRIVACY_POLICY_INPUTS.md`, `docs/RELEASE.md`, `docs/ROADMAP.md`, `docs/REPOSITORY_LAYOUT.md` (new `catalog/images/`).
ADR: decision, Unlicense with the unverified upstream authorship noted, public bucket, privacy of requests, deploy order, rollback (delete objects / `v2` prefix). RELEASE.md gets "Exercise images" device checks (offline, slow, airplane mid-download, dark, tablet, reduced motion) as not run. Run `python3 -m unittest discover -s tool -p 'test_*.py'`. Open PR 1 (note deploy order). Commit.

## Stage 2: app images

### Task 5: Index model and repository
**Files:** create `lib/features/catalog/domain/exercise_image_index.dart`, `lib/features/catalog/data/exercise_image_repository.dart`, tests `test/catalog/exercise_image_index_test.dart`, `test/catalog/exercise_image_repository_test.dart`.
**Produces:**
- `class ExerciseImageIndex { static ExerciseImageIndex parse(String json); int framesFor(String exerciseId); }` (unknown or malformed gives 0 frames, never throws).
- `class ExerciseImageRepository { ExerciseImageRepository({required http.Client client, required Directory cacheDir, required Uri baseUrl, DateTime Function() now}); Future<List<File>> frames(String exerciseId); Future<void> prefetch(Iterable<String> ids); }` returns `[]` for no image, offline, 404 or corrupt data.
- Behaviour: index cached on disk, refreshed at most daily with ETag (If-None-Match, 304 keeps cache); max 4 concurrent downloads; in-flight de-duplication; 8 s timeout; temp file plus rename; decode check via `ui.instantiateImageCodec`-style validator injected as `bool Function(Uint8List)`; failure or 404 backs off one hour.
- [ ] Tests (fake `MockClient`, temp dir): cache hit makes no request; miss downloads once for two concurrent callers; offline gives `[]`; 404 backoff then retry after an hour; corrupt bytes not cached; 304 keeps index; unknown id gives `[]`.
- [ ] Implement, run, commit.

### Task 6: Providers and kit widget
**Files:** create `lib/features/catalog/application/exercise_image_providers.dart`, `lib/core/design/exercise_image.dart`, tests `test/design/exercise_image_test.dart`, `test/design_kit_guard` additions in `test/design_kit_guard_test.dart` (no `Image.network`/`package:http` in `lib/features/**` outside `catalog/data`).
**Produces:** `exerciseImageRepositoryProvider` (reads `SUPABASE_URL`, cache dir from path_provider); `exerciseImageFramesProvider = FutureProvider.family<List<File>, String>`; `class NsExerciseImage extends ConsumerWidget { const NsExerciseImage({required String? exerciseId, required String semanticLabel, double? size, Color? fallbackColor, bool hero = false}) }`: shows crossfade of two frames (2.4 s loop, frame 0 only when `MediaQuery.disableAnimations`), fallback tile (muscle-coloured rounded square with figure glyph) while loading, when empty or on error; `size` null with `hero` fills width at 850:567 aspect.
- [ ] Widget tests: fallback when `[]`, image when two files, frame 0 only with disabled animations, semantics label, 2.0 text scale, dark/light.
- [ ] Implement, run, commit.

### Task 7: Placements and prefetch
**Files:** modify `lib/features/train/active_workout_page.dart` (exercise card header, line ~700-760: 52 px thumbnail before the name; tap opens the exercise page like the name), `lib/features/train/exercise_detail_page.dart` (hero above tabs plus credit line "Exercise drawings: Free Exercise DB, public domain"), `lib/features/train/exercise_picker_sheet.dart` (thumbnail on rows only if `NsListRow` accepts a leading widget without breaking existing tests), start-of-workout prefetch where the session is created; tests `test/train/active_workout_images_test.dart`, `test/train/exercise_detail_page_test.dart`.
- [ ] Tests: logger row shows `NsExerciseImage` for a catalogue exercise and the fallback for a custom one; tapping the thumbnail opens `/train/exercises/<id>`; detail page hero and credit present; prefetch called once with the workout's ids. Existing guard tests (`calm_ui_guard_test`, `design_kit_guard_test`) stay green.
- [ ] Implement, `flutter test`, format, analyze, add RELEASE.md checks, commit, open PR 2.

## Stage 3: logger stats strip

### Task 8: Session stats and strip
**Files:** create `lib/features/train/domain/session_stats.dart`, `lib/features/train/session_stats_strip.dart`, tests `test/train/session_stats_test.dart`, `test/train/session_stats_strip_test.dart`; modify `active_workout_page.dart` (strip under the app bar of a strength session, hidden for timed activities without sets).
**Produces:** `SessionStats sessionStats(WorkoutSessionRecord session, {required int? bodyGrams})` with `volumeGrams`, `completedWorkingSets`, `musclesWorked` (ids, from the exercises' primary muscles of ticked working sets); strip shows Volume (unit as the app's unit setting), Sets, and a small `MuscleMap` (front and back) sharing the finished page's muscle code.
- [ ] Tests: warm-ups excluded, drops included, bodyweight rule, empty session shows 0 and an empty map, only ticked sets count, text scale 2.0 no overflow, tablet width.
- [ ] Implement, run all Flutter tests, format, analyze, RELEASE.md checks, commit, open PR 3.

## Self-review
Spec coverage: hosting, index, cache, prefetch, fallback, privacy doc, ADR, Codemagic job, placements, strip, tests, deploy order all map to tasks. Types: `frames(String)` returns `List<File>` in Tasks 5 to 7.
