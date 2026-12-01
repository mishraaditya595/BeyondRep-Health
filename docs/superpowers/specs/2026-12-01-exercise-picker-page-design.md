# Exercise picker page design

Date: 2026-12-01. Owner decision: Adi, in the project thread "Show more exercises in the picker". Mockups: option A of the picker mockups artifact.

## Why

The "Add exercises" bottom sheet shows about one exercise while the keyboard is up. A big title, the search box, the muscle chips, a full-width equipment dropdown, card-style rows and a full-width Add button use the space. Adi asked for "a new page to select exercises. It should be multi select and user can select multiple and save."

## Goals

- A full-height page for picking exercises, opened over the tabs so the tab bar is not behind it.
- Multi-select: tick several exercises, then one button adds them all in tick order.
- About 5 to 6 exercises visible while typing on a phone (today about 1).
- Keep the calm style of the UX simplify and Edit program work.

## Non-goals

- No change to search matching, the catalogue, materialising catalogue exercises, or what gets stored.
- No new exercise creation from the picker.
- The Swap sheet's own suggestion list is unchanged; only its "Pick any exercise" step uses the new page.

## Anti-goals

- Hidden filters that people miss (option B was turned down for this).
- A second Save next to the workout page's Save that sounds like it saves the workout.

## Approaches

- **A (chosen by Adi): slim page, filters in one row.** Equipment becomes a chip at the start of the muscle chip row; slim rows; "Add n" in the top bar. About 5 to 6 rows while typing; every filter is one tap away.
- **B: filters fold into the search box.** One more row visible, but filtering needs an extra tap and is easy to miss.
- Keep the sheet and only shrink parts: still loses space to the sheet's top gap and the tab bar behind it; rejected.

## Design

- **Opening.** `showExercisesPicker` and `showExercisePicker` keep their signatures and results, so callers barely change. Both push a full-screen page on the root navigator (a pageless route, like a dialog, so the tab bar is hidden) through a new kit helper `pushNsFullPage` in `core/design/dialogs.dart`. go_router keeps owning the named routes.
- **Top bar.** Back button (leaves without adding; multi returns an empty list, single returns null), the title, and in multi mode a filled button on the right: disabled "Add" with nothing ticked, "Add 2" once two are ticked. It says Add, not Save, because the workout page behind it already has a Save that writes the workout (my call; Adi said "save").
- **Search.** The kit text field with a search icon, directly under the bar. Not autofocused.
- **Filters.** One horizontally scrolling row: an equipment chip first ("Equipment ▾", or the chosen name such as "Dumbbell ▾"), then All, Chest, Back, Legs, Shoulders, Arms, Core. Tapping the equipment chip opens the kit action sheet with "All equipment" and the equipment names. This is the shared `ExerciseFilterBar`, so the Exercise library page gets the same single row (my call, for consistency).
- **Rows.** A new kit row `NsListRow`: small glyph (32), name, "Muscle · Equipment" subtitle, trailing tick, thin divider, at least 56 dp tall. Replaces the card rows in the picker only.
- **Ticks.** Ticks survive search and filter changes, as today. Scrolling the list hides the keyboard.
- **Single mode** (Swap "Pick any exercise"): same page, no Add button, tapping a row returns it.
- **Active workout "Add exercise"** becomes multi-select too, titled "Add exercises", and adds each picked exercise in tick order (my call, since Adi asked for multi-select).
- **States kept:** loading, library error, catalogue not downloaded note with Retry, "No matching exercises".
- **Layout:** light and dark, text scaling (rows grow, no fixed heights that clip), safe areas, and on tablets the page content is limited to a readable width.

## Data, privacy, sync

No change. Picking still copies a catalogue exercise into the account's library at the moment of adding, exactly as today. Nothing new is stored or sent.

## Left to the builder

Exact paddings, the readable width on tablets, and the equipment chip's icon.
