# Readable watch complications (short design)

**Why.** On a real Apple Watch face (owner photos, 2026-12-07) the Energy circular complication clipped its "Energy" label under the ring, and Sleep, Steps, HRV, Resting HR and Active kcal showed bare numbers, so nobody could tell what a number meant. Wear OS short-text and ranged complications had the same bare-number problem.

**Goal.** Every round complication says what its number is, on both watches, at every size and text setting. **Non-goals:** new kinds, new data, changes to corner, inline or rectangular families (they already carry a word), Wear Tiles (every line is already labelled), the watch link contract. **Anti-goal:** a smaller, harder-to-read number.

## Approaches

- **A, chosen by the owner (2026-12-07):** a coloured symbol above the value, as the system's own complications do (Sleep's bed). Gauges keep their ring and put the symbol, not a word, in the label slot.
- B: a small word under the value ("STEPS"). Plainest wording, but the number shrinks and long words ("REST HR") are tight on a 41 mm watch and at large text sizes.

## Design

- Swift core: `WatchWidgetKind.symbol` is the single symbol table (bolt, dumbbell, calendar, bed, heart, ECG waveform, walking figure, flame, cool-down figure), unit-tested for distinct health symbols.
- Apple Watch circular without a gauge: symbol (kind colour, footnote) over the value; Train stays the symbol alone. While a locked watch redacts health values the symbol still shows.
- Apple Watch circular with a gauge (Energy, Weekly, Recovery): `.accessoryCircular` open ring, value in the middle, symbol in the label slot. Weekly and Recovery move from the closed capacity ring to the same open ring so all gauges look alike.
- Wear OS: `ComplicationIcons` gains one monochrome vector per kind (Material icons, Apache 2.0); `SHORT_TEXT`, `LONG_TEXT` and `RANGED_VALUE` data, and their no-data placeholders, carry it. The face decides whether to draw it.

Left to the builder: exact symbol sizes, verified on device (RELEASE.md "Readable watch complications").
