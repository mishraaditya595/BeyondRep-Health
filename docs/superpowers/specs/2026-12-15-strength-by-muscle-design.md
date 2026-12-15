# Strength by muscle in Trends: design

Adi's request (2026-12-15): merge the Progress tab's "Strength trend" card (one exercise, last 30 days, kg/lb toggle) into the "Trends" card and show strength gains per muscle. Mockups in project files `strength-trends/` (chosen: option A, `v3-*` and `v4-*`).

## Decisions (Adi)

- Strength change moves into Trends and is **monthly only**, always last 6 months, whichever Weekly/Monthly tab is open. Strength barely moves week to week.
- **All 17 muscles** the library and body map track (`muscleDisplayOrder`), not broad groups.
- A graph, like the rest of Trends: one multi-line chart, up to **4** muscles at once, chips to pick, "All 17 muscles" sheet.
- Under the chart, each shown muscle lists its exercises: first load to latest load and % change.
- Gaps: a month with no workout for a muscle is not drawn as zero; the line bridges it dotted. A muscle needs best loads in **at least 2 months** of the window (and a comparable change) to show a line; otherwise it gets no chip, and the "All 17 muscles" sheet lists it dimmed as "not enough data". With no muscle eligible the section shows one empty-state message.
- An exercise counts toward its **primary** muscles (secondary muscles ignored). Exercises without a muscle snapshot fall back to their logged group (as the body map does).
- Percent = change of the best working-set load per month against the muscle's exercises' first month in the window (same rule as the old weekly "Strength change" line).
- The old card, exercise dropdown and kg/lb chips go away. The load unit follows the unit of the latest loaded set.
- Light and dark, copper palette. UI only: no database, no watch, no deploy order.
