# ADR-0025 — Exercise images from Supabase Storage

**Status: accepted by the owner (project thread, 2026-12-11); implemented in source in stages. Not released, deployed or device-verified.** Design: [exercise images](../superpowers/specs/2026-12-11-exercise-images-design.md).

**Amends:** [catalog/PROVENANCE.md](../../catalog/PROVENANCE.md) ("no third-party images") and [ADR-0010](0010-shared-training-catalogue.md) (the catalogue is text only).

## Context

The owner wants to recognise an exercise by a picture in the workout logger and on the exercise page. The Free Exercise DB (github.com/yuhonas/free-exercise-db, Unlicense, public domain) has two drawings per exercise (start and finish). 462 of the 517 catalogue exercises map to one with both drawings; custom exercises and the rest have none.

## Decision

1. The app shows the Free Exercise DB drawings for catalogue exercises, with a muscle-coloured fallback tile for every other exercise and whenever an image is unavailable.
2. Images are re-encoded (360 px WebP, two frames per exercise) from a pinned dataset commit and hosted in the project's Supabase Storage in a **public** bucket `exercise-images` under `v1/`, with `v1/index.json` listing which exercises have images. Clients cannot write to the bucket.
3. The phone downloads an image only when it is shown (and when a workout starts, for that workout's exercises), caches it in the OS cache directory and works without network after that. A missing, failed or corrupt download is the fallback tile, never an error.
4. The bucket is created by a migration (`supabase-database` job); the images are built and uploaded by the manual `supabase-storage` Codemagic job with a service key fetched for that run. No image is committed to Git. The exercise-to-drawing mapping is `catalog/images/mapping.json`.
5. The image key is the catalogue exercise id, so an exercise's picture never changes meaning; a replaced picture gets a new prefix (`v2/`).

## Privacy

An image request carries no token and no account id, but Supabase (and its CDN) sees the device's IP address and which exercise images are requested, which reveals which exercises a person opens. No workout values or health data are involved. Store and policy inputs are in `docs/PRIVACY_POLICY_INPUTS.md`.

## Licence and provenance

The dataset is released under the Unlicense. The dataset's own README does not document who drew the pictures, so the public-domain status is the upstream maintainer's claim. The owner accepted this (2026-12-11). The app credits "Exercise drawings: Free Exercise DB, public domain" on the exercise page. Exercise names, aliases, cues and muscle assignments in `catalog/` stay original BeyondRep writing.

## Consequences

- **Deploy order:** run `supabase-database` (bucket migration), then `supabase-storage` (upload), before any app build that shows images. Until then the app shows fallback tiles.
- Offline on the very first view of an exercise shows the fallback tile.
- Supabase free-plan egress (5 GB) is far above a few hundred KB per user; the free project can auto-pause, which also shows fallback tiles.
- Rollback: delete the objects or point the app's prefix at an earlier version; nothing in user data depends on the images.
