# Quick effort after each set (short design)

Date: 2026-12-07. Requested by Adi: effort (RPE) must be easy to log, since it feeds muscle fatigue. Option A chosen on `fatigue-colours/effort-options.png` in the project files. Ships as its own PR after the fatigue levels PR.

## Why

Effort lives in the "Set N options" sheet behind the set number, so almost nobody fills it and most sets count as unrated (x0.8) in muscle fatigue.

## Approaches

- **A (chosen): ask after each set.** Ticking a working set shows four optional chips under it. Asks when the answer is known, one tap, keeps the set row unchanged.
- B: an Effort column in the set table. Always visible but cramps the row on small phones and large text.
- C: once per exercise. Fewest taps, one answer for all sets.

## Design

- When a working set (not warm-up) is ticked and has no effort yet, a line "How hard was that? (optional)" and four chips appear under it: Easy (4+ left, RPE 6), Good (2-3 left, RPE 7.5), Hard (1 left, RPE 9), Max (0 left, RPE 10).
- A chip tap saves the RPE through the existing set update (same local commit and outbox path as editing the set), then the chips fold into a small tag under the set, for example "Hard · 1 left". A typed RPE that is not one of the four values shows as "RPE 8".
- Ignored chips fold away when the next set is ticked; the set stays unrated. Tapping the tag reopens the chips. The exact number field stays in the set options sheet.
- Screen readers: each chip is a button, "Set 2 effort: Hard, 1 rep left", with selected state; the tag reads "Set 2 effort Hard, change".
- Fatigue maths unchanged (RPE 8+ x1.0, 6-8 x0.75, below 6 x0.5, unrated x0.8).

- Watches: both already ask "How hard was it?" after each set with RPE 6, 7, 8, 9, 10 and Skip, closing after 5 s. They switch to the same four words (Easy, Good, Hard, Max, same RPE values) plus Skip, so phone and watch log effort the same way. The values they send are unchanged.

Non-goals: no change to sync, backup or the watch contracts (RPE is already a set field).
