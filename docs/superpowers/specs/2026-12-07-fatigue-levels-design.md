# Fatigue levels on the muscle recovery map (short design)

Date: 2026-12-07. Requested by Adi. Option B chosen on the options image (`fatigue-colours/options.png` in the project files).

## Why

The body map shades trained muscles with one copper tone of varying strength, and the legend says only Recovered and Recently trained. Adi wants to see at a glance which muscles are heavily, moderately or lightly fatigued.

## Goals

- Four states with distinct colours: Recovered (unchanged grey), Light, Moderate, Heavy.
- The same levels and colours on every recovery surface: Progress card, iOS and Android home screen widgets, Apple Watch complication and detail page, Wear OS tile and detail page.
- Colour is never the only cue: text and screen-reader output name the level.

Non-goals: no change to how load is calculated (sets, reps, effort, 48 to 72 h fade) except walks (below), to the watch or widget JSON contracts, or to Train's "recovering" logic. Anti-goal: alarming colours (no warning amber or error red).

## Approaches

- A: three steps of the existing copper ramp. On-brand, but light and moderate are hard to tell apart.
- **B (chosen): sand, copper, brick.** Distinct, warm, calm, and not the semantic warning or error colours.
- C: green, amber, red. Familiar, but red reads as an error and green clashes with the activity colour.

## Design

- Levels from the existing 0..1 load: Recovered below 0.1 (`recoveredBelow`, unchanged), Light 0.1 to below 0.4, Moderate 0.4 to below 0.7, Heavy 0.7 and up. Ten hard sets on a muscle right after the session is 1.0, so a big leg day reads Heavy and a few sets read Light, then each steps down as it fades. Watches and widgets derive the level from `load_milli` with the same cut points (400, 700); no contract change.
- Colours (new palette tokens, documented in `docs/DESIGN_SYSTEM.md`):

  | Level | Dark | Light |
  | --- | --- | --- |
  | Light | `#E8C8A0` sand | `#E3BE8E` |
  | Moderate | `#E49160` copper | `#C0763F` |
  | Heavy | `#DF5A42` brick | `#A3361F` |

  Each level is one flat colour (no more alpha blend inside a level). Watches are dark only and use the dark values.
- Progress card: legend Recovered, Light, Moderate, Heavy. The muscle list groups by level, heaviest first, for example "Heavy: Quads, Glutes", "Moderate: Chest", "Light: Abs, Calves" (one line per level that has muscles). The screen-reader label reads "Body map. Heavy fatigue: Quads, Glutes. Moderate fatigue: Chest. Light fatigue: Abs, Calves." or "No muscle group trained recently". The footnote stays.
- Widgets and watches: each load bar takes its level's colour (tinted watch faces keep their monochrome accent). Spoken text adds the level word: "Chest, heavy fatigue, 70 percent load". Recovered rows are unchanged.

## Walks (Adi, 2026-12-07)

A walk is light fatigue at most and is recovered 12 hours after it ends. Its muscle load is worked out as today, then capped at 0.35 (inside Light) and faded over 12 hours instead of 48 to 72. Walks within the window add up only to that same cap, so several walks never reach Moderate; walk load still adds to strength and other activity load on the same muscle (capped at 1). Runs, rides, hikes, swims and sports are unchanged.

## Left to the builder

Exact token names, where the level helper lives on each platform, and test layout. Light-mode sand on white is low contrast as a fill (the outline and the text list carry it); acceptable because colour is not the only cue.
