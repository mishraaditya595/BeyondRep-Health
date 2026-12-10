# Body map on each finished workout (design)

Date 2026-12-10. Requested by Adi. Status: awaiting Adi's approval.

## Why
Progress shows one body map for everything trained in the last 72 hours. Adi wants to see, on a finished strength workout, which muscles that session worked (reference: another app's Training Summary, used only as a picture of the idea).

## Goals
- A "Muscles worked" card on the finished workout page (`WorkoutHistoryDetailPage`) for strength sessions: front and back `MuscleMap`, a legend and the muscle names, in BeyondRep's copper style, light and dark, phone and tablet.
- Show only what this session did: completed working sets (warm-ups and unticked sets do not count), drops included, custom exercises by their muscles or group.

## Non-goals
- Not shown for walks, runs and other activities (`session.activity != null`). No change to Progress, watches, sync, storage or the server.
- No new muscle maths and no new colours.

## Approaches
1. **Reuse the recovery maths on this one session (chosen).** `MuscleRecovery.fromWorkouts([session], session.completedAtUtc)` gives per-muscle load with no fade (age zero). Same stimulus rules as Progress (working sets, RPE weight, drops 25%, secondary muscles at 50%, custom groups). Zero new logic, and the two screens cannot disagree.
2. Two-tone primary/secondary shading as on the exercise page. Rejected: it ignores how many sets were done, so one set and ten sets look the same.
3. A new per-session scoring. Rejected: duplicates the maths.

## Design
- New `WorkoutMusclesCard(session)` in `features/progress/muscle_map.dart`, placed after "Workout details" and before the route/reflection/exercises sections. The figure column widget is shared with `MuscleRecoveryCard` (small extraction, no behaviour change there).
- Shading uses the existing sand / copper / brick levels; the legend reads "Light, Moderate, Heavy" (workload of this session, not fatigue), unworked stays grey. Under the figures, muscle names grouped by level, largest first (same rule as Progress).
- Hidden when nothing is drawable (no completed working set, or only custom groups that map to no muscle still list their names but nothing is shaded; if no groups at all, no card).
- Accessibility: one spoken label ("Muscles worked. Heavy: Chest, Triceps. ..."), as on Progress.
- Tablet: the page is already capped at 820 dp; the card is full width of that column, figures capped at 170 dp each.

## Tests (TDD)
Card shown for a strength session with the expected levels; warm-up and unticked sets ignored; drops raise the level; hidden for a walk and for a session with no completed sets; name list order; semantics label; light/dark and 840 dp pump without overflow.

## Deploy
No database job, no contract or watch change, no new permission. Phone-only. RELEASE.md gets device checks.
