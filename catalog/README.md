# Catalogue source

This folder is the source of the shared exercise, workout template and program catalogue. The server serves it and phones download it, so changing it never needs an app update.

Before you edit anything here, read [docs/CATALOG.md](../docs/CATALOG.md), and especially "Changing content after launch". In short:

- Edit the JSON, then run `python3 scripts/catalog_build.py check` and `publish`. Never edit a generated migration by hand.
- Users' copied workouts, added programs and past sessions never change when this content changes.
- IDs are permanent: never delete, rename or reuse one. An exercise's `mode` never changes; add a new ID instead.
- To withdraw something, set `"status": "retired"` on the exercise, template or program instead of deleting it. An active program cannot use a retired template, and a retired template must still use only active exercises. Builds from before stage 8 keep showing a retired template or program until they update.
- Use `rollback --to N` to undo a bad release.
- A program is an ordered `workouts` list (1 to 30 unique template ids, schema 2), not a week; `daysPerWeek` is advice.
- Raise `minAppCatalogSchema` only for a breaking format change, which also needs an app update.
- `coverage/free-exercise-db.json` records, for every in-scope Free Exercise DB movement, whether it is covered, an alias, a new exercise, deferred (with a note) or steady-state cardio logged as an activity (with a note); since release 9 no row is left for a later stage. It is not part of a release (the build reads only `exercises/`, `templates/` and `programs/`); `tool/test_catalog_coverage.py` checks it.
