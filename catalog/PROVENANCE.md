# Catalogue provenance

- All exercise, template and program text in `catalog/` is original BeyondRep writing.
- Licence: MPL-2.0 (the repository licence).
- No third-party text, animations or video are included in `catalog/`.
- Exercise drawings (images) are the one exception, and live outside the
  catalogue snapshot: see "Exercise drawings (ADR-0025)" below.
- If a public-domain or openly licensed exercise list is ever used as a checklist
  of what to cover, it must be named here with its licence before that content is
  published. Its text is still not copied.

## Coverage checklist (release 2)

- Free Exercise DB, github.com/yuhonas/free-exercise-db, Unlicense, used only as
  a coverage checklist; no text copied. Only the idea of which movements exist
  was taken from it. Every name, alias, cue and muscle assignment is original
  BeyondRep writing.

## Coverage checklist (release 6)

- Free Exercise DB, github.com/yuhonas/free-exercise-db, Unlicense, used again
  only as a coverage checklist of which movements exist. The source file was
  read as data and never committed. Its movement names appear in
  `catalog/coverage/free-exercise-db.json` so a reviewer can see where each
  one landed; no instructions, muscle tags or other text were copied. Every
  exercise name, alias, cue and muscle assignment added in release 6 is
  original BeyondRep writing.

## Coverage checklist (release 7)

- Free Exercise DB, github.com/yuhonas/free-exercise-db, Unlicense, used the
  same way for its `stretching` rows and the rows release 6 left for stage 2:
  only as a checklist of which movements exist, read as data and never
  committed. Every exercise name, alias, cue and muscle or target muscle
  assignment added in release 7, including the warm-up, stretches, foam-roll
  and balance moves, is original BeyondRep writing.

## Coverage checklist (release 8)

- Free Exercise DB, github.com/yuhonas/free-exercise-db, Unlicense, used the
  same way for its `strongman` and `cardio` rows and the rows earlier
  releases left for stage 3: only as a checklist of which movements exist,
  read as data and never committed. Every exercise name, alias, cue and
  muscle assignment added in release 8, including the loaded holds and
  strongman lifts, is original BeyondRep writing.

## Coverage checklist (release 9)

- Free Exercise DB, github.com/yuhonas/free-exercise-db, Unlicense, used the
  same way for the carry, sled, yoke and rowing machine rows release 8 left
  for distance logging: only as a checklist of which movements exist, read as
  data and never committed. Every exercise name, alias, cue and muscle
  assignment added in release 9 (the carries, sleds, sprints and rowing
  machine) is original BeyondRep writing.

## Exercise drawings (ADR-0025)

- Free Exercise DB, github.com/yuhonas/free-exercise-db, Unlicense (public
  domain), commit `1932bd844ae839ec2d9bcdc95be43f49636ee0d4`. The two drawings
  per exercise are re-encoded (360 px WebP) and hosted in Supabase Storage, not
  in this repository. `catalog/images/mapping.json` records which drawing
  belongs to which exercise; 574 of the 668 exercises (release 9) have one.
- The dataset does not document the original artist of the drawings; its
  public-domain status is the upstream maintainer's claim, accepted by the
  owner on 2026-12-11. No text from the dataset is used.
- Rebuild: `python3 scripts/exercise_images_build.py mapping --fedb-sha <sha>`,
  then the manual `supabase-storage` Codemagic job.
