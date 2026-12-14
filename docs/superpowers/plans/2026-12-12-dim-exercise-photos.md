# Dim exercise photos in dark mode (2026-12-12)

Owner's ask (follow-up to the exercise header fix): the exercise pictures are busy gym photographs (Free Exercise DB, ADR-0025) on a white backing, and they clash with the dark theme. Dim them slightly so they sit quieter.

Data owner: display only, no stored data changes.

## Change

In `NsExerciseImage` (`lib/core/design/exercise_image.dart`), when the theme is dark and the image is a thumbnail (not `hero`), draw the frames through one `ColorFiltered` (key `exercise-image-dim`) that lowers saturation to 70% and brightness to 85% (named constants). This covers the white backing too, so the tile no longer glows.

Unchanged: light theme, the hero picture on the exercise page (people look at it on purpose), and the fallback tile when there are no frames (already themed). A picture file that fails to decode shows the fallback tile inside the filtered frames, so in dark mode that tile is dimmed along with the frames.

Risk: each dark thumbnail adds one offscreen pass. Profile the exercise library in dark mode on a low-end Android phone before release; if it janks, fall back to a black overlay at about 15% alpha (no desaturation).

## Tests first (`test/design/exercise_image_test.dart`)

- Dark theme thumbnail with frames: one `exercise-image-dim` filter, and it wraps the frames.
- Light theme thumbnail: no filter.
- Dark theme hero: no filter.
- Dark theme without frames (fallback tile): no filter.
- The filter's matrix leaves a mid-grey pixel darker and pulls a saturated red towards grey (check `matrix` values via a small pure helper).

Checks: `dart format`, `flutter analyze`, the image tests and the guard tests.
