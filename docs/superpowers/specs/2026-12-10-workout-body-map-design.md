# Richer finished workout page: body map, heart rate, sets and PRs (design)

Date 2026-12-10. Requested by Adi. Status: approved by Adi 2026-12-10 (mockups in project files `workout-body-map/`: mockup-v3.png, details-options.png, option B).

## Why
Progress shows one body map for everything trained in the last 72 hours. Adi wants each finished strength workout page to show what that session worked, its heart rate, how it felt and every set with PRs marked (another app's Training Summary was reference only).

## Goals
Page order for a strength workout: headline, **Workout details**, **Muscles worked**, **Heart rate** (only with watch health data), **How it felt**, **Exercises**.
- **Workout details (option B):** a row of Volume, Working sets, Exercises, a divider, then a full-width Active energy row with a heart icon (iOS label "Active energy", Android "Calories"); the energy row is omitted without health data.
- **Muscles worked:** front and back `MuscleMap`, legend (Not worked, Light, Moderate, Heavy), muscle names by level. Computed with `MuscleRecovery.fromWorkouts([session], completedAtUtc)` (age zero, no fade): completed working sets only, drops count, secondary muscles half, custom exercises by muscles or group. Hidden for activities (walks, runs) and when nothing was worked.
- **Heart rate:** line graph of the workout's heart rate samples, then Low, Avg, High (bpm). Same watch-workout gating and read as today's avg/max; the samples are kept in memory with the existing read (`OwnWorkoutHealth` gains `minBpm` and `samples`), never stored or uploaded, no new permission. Hidden when there are fewer than 2 samples.
- **How it felt:** same content; the Edit text button becomes a pencil icon button at the card's top-right (48 dp tap target, label "Edit how it felt"). With nothing logged the card shows one "Add how it felt" line (tappable).
- **Exercises:** every set of every exercise: warm-up label, set number, weight × reps or the time of a timed set, RPE, drops as an indented line under their set (as today). The "Best" tag becomes **PR** badges.
- **PR badges:** a completed working set earns a badge when it beats every earlier completed working set of the same exercise definition (before this workout, by completion time): "PR weight" (heaviest load), "PR 1RM" (best Epley estimate, 1-12 reps, weighted exercises), "PR set" (most volume in one set, drops included). Several can apply (show the first in that order only per set, my call, so rows stay short; accessibility label lists all). Warm-ups never count. First time doing an exercise: no badge (nothing to beat). Same rules and helpers as the exercise page records (`exercise_performance.dart`). Timed exercises: "PR time" for the longest hold.

## Non-goals
Not for activities; no change to Progress, watches, sync, storage or server; no new colours or muscle maths.

## Approaches (muscles)
1. Reuse recovery maths on the one session (chosen): no new logic, Progress and this page cannot disagree.
2. Primary/secondary two-tone: ignores set count. Rejected.
3. New per-session scoring: duplicates maths. Rejected.
PR and heart-rate choices were shown in mockups and approved by Adi.

## Constraints
Kit widgets only (no raw dialogs/inputs); light, dark, tablet (page capped at 820 dp), text scaling, accessibility labels. Never call health SDKs from widgets: samples flow through the existing provider.

## Tests (TDD)
Muscle card levels, warm-up/unticked ignored, drops raise level, hidden for walk and empty; details row B incl. missing energy; heart rate min/avg/max from samples and hidden under 2 samples; pencil edit; set rows with timed sets and drops; PR badge rules (earlier history only, first time none, warm-up excluded, tie is not a PR, timed PR); semantics; dark/light/840 dp pumps without overflow.

## Deploy
Phone-only. No database job, no contract or watch change, no permission change. RELEASE.md device checks added.
