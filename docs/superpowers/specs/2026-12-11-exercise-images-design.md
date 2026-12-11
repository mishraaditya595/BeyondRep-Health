# Exercise images and live workout stats: design

Status: draft for Adi's approval (2026-12-11). Phone only. No watch change.

## Why

Adi wants to recognise the exact exercise at a glance in the workout logger, as in Hevy, and see the same picture larger on the exercise page (Summary / History). He also wants the logger to show the session's progress (duration, volume, sets, muscles worked).

## Goals

- A small image beside each exercise name in the logger, and the same image larger on the exercise page. Tapping either opens the exercise page (already true for the name).
- Two frames per exercise (start and finish) that crossfade, giving a GIF-like feel.
- Images are downloaded on demand and cached, hosted in our own Supabase Storage (Adi's decision).
- A logger stats strip: Volume, Sets and a mini body map; duration stays in the app bar.
- A clear fallback for every exercise with no image.

## Non-goals and anti-goals

- No "How to" tab, no technique cues (Adi removed them in PR #184).
- No Hevy images or look. No watch images. No videos or real GIFs.
- Never make the logger wait on the network or block a set from being saved.
- No per-user data in an image request, no analytics, no tokens in image URLs.

## Findings

- Source: Free Exercise DB (Unlicense, public domain), 880 exercises, 2 JPG (850x567, 40-60 KB) each. 465 of our 517 exercises map to a DB entry via `catalog/coverage/free-exercise-db.json`; 52 (including every custom exercise) have none.
- Resized to 360 px WebP a frame is about 8-17 KB, so the full set is roughly 10-14 MB on the server, and a user downloads only what they view (typically a few hundred KB).
- Logger header today: workout name and elapsed time in the app bar only (`active_workout_page.dart`, `_appBar`). Missing: Volume, Sets, body map.
- `catalog/PROVENANCE.md` says "No third-party images". This design changes that, so it needs a new ADR (AGENTS.md) and a provenance update.

## Approaches considered

1. Bundle all images in the app (about 10-14 MB). Offline-safe and simplest, but new exercises need an app update. Not chosen.
2. **Download on demand, cache on device, host in Supabase Storage. Chosen by Adi.**
3. Bundle small thumbnails, download large. More moving parts than either. Not chosen.

## Design

### Hosting
- Public Storage bucket `exercise-images`, WebP only, small per-file size limit, read-only for clients (no client write policy). Public because the content is public domain and a plain GET lets the CDN cache it. Objects live under `v1/<exercise-id>/0.webp` and `1.webp`. Cache-Control one year, immutable for frames (the index only five minutes); a changed image gets a new prefix (`v2/`).
- `v1/index.json` lists exercise id to frame count, plus a `version`. The app fetches it at most once a day, with ETag, and caches it. Adding images later needs no app update.
- Bucket creation is a migration deployed by the owner through `supabase-database`, before the app build. If CI's plain Postgres has no `storage` schema, the migration guards on it and the bucket is created from the dashboard instead (builder to confirm; documented either way).
- Filling the bucket: `scripts/exercise_images_build.py` downloads the pinned Free Exercise DB commit, resizes to WebP, writes `index.json`, and uploads with the service-role key. The key is never in the repo or in Flutter. The recommended way to run it is a new manual Codemagic job `supabase-storage` with the key in the existing deploy group. That changes `codemagic.yaml`, so it needs Adi's explicit approval; the alternative is Adi running the script locally. No image files are committed. The script also writes the exercise-to-image mapping into `catalog/images/mapping.json` (committed, reviewable).
- The app builds URLs from the existing `SUPABASE_URL` dart-define. No hosted project reference enters the source.

### App
- New kit component `NsExerciseImage` in `core/design/` (features must not call `Image.network`; a guard test pins that). Sizes: 52 px thumbnail, full-width hero. It crossfades the two frames, respects reduced motion (shows frame 0 only) and has a text-scale-safe semantic label (the exercise name).
- A repository in `features/catalog/` resolves id to files: reads the cached index, checks the disk cache, otherwise downloads (max 4 at once, de-duplicated, 8 s timeout), writes via temp file and rename, and validates it decodes. Cache lives in the OS cache directory (the OS may evict it; fine). Failed or 404 results back off for an hour. Nothing goes in ObjectBox or Supabase backup.
- When a workout starts (and when the exercise page opens) the images for its exercises are prefetched in the background, so a gym with no signal still shows them after the first start.
- Fallback tile: rounded square in the primary muscle's colour with a simple figure glyph. Used for no mapping, offline first view, download error and custom exercises. It never shows an error.
- Placement: logger exercise header, exercise page hero (above the tabs), and the picker rows if the row stays readable (builder to judge; thumbnails only).
- Credit line "Exercise drawings: Free Exercise DB, public domain" on the exercise page footer area or in app licences (builder's call).

### Logger stats strip
A slim strip under the app bar: Volume (warm-ups excluded, bodyweight rule as in PR #189, drops count in volume), Sets (completed, warm-ups excluded), and a small body map of muscles worked so far, reusing the finished workout page's muscle code. Computed from the in-memory session, no storage change. Updates as sets are ticked. Hidden for timed activities that have no sets (walk, run).

### Privacy
An image request reveals the user's IP and which exercise ids they open to Supabase. No account id or token is sent. Record this in the ADR and `docs/PRIVACY_POLICY_INPUTS.md`. No health data is involved.

## Tests (strict TDD)
Repository: cache hit, miss, offline, 404 backoff, corrupt file, in-flight de-dupe, index refresh by ETag. Widget: thumbnail, hero, fallback, reduced motion, text scale, light/dark, tablet. Guard: no raw `Image.network` in features. Stats strip: volume and sets maths, warm-ups, drops, empty session. Python: build script (pinned input, size cap, mapping covers exactly the coverage map's targets), `tool/` guards for provenance and the new migration.

## Stages, deploy order
1. Pipeline and hosting: ADR, provenance, bucket migration, build script, optional Codemagic job. **DB job needed.** Owner then runs `supabase-database` and the image upload.
2. App: `NsExerciseImage`, repository, logger thumbnails, exercise page hero, prefetch.
3. Logger stats strip (independent of the images; can ship first).
Stage 1 must be deployed and uploaded before an app build that shows images. Until then the app shows fallback tiles, so ordering is safe.

## Risks and open items
- The upstream dataset's licence (Unlicense) is the maintainer's claim; the original image authorship is not documented there. Adi accepts this by approving the design; the ADR records it.
- Supabase free plan egress (5 GB) is ample at these sizes; the project can auto-pause, in which case images fall back until it wakes.
- Device checks (offline, slow network, airplane mode mid-download) go in `docs/RELEASE.md`; they cannot run in the cloud container.
