# ADR-0029 — Glass and dot-matrix design

**Status: implemented in source (owner's review). Not released or device-verified.** Plan: [glass and dot-matrix redesign](../superpowers/plans/2026-12-17-glass-dot-redesign.md). Reference prototype: [`docs/design/glass-dot/`](../design/glass-dot/README.md). Issue #218.

**Amends:** the calm rules in [`DESIGN_SYSTEM.md`](../DESIGN_SYSTEM.md): the numbers people read stay plain text, with the four dot-matrix exceptions below. Does not alter the copper palette, data ownership, sync or health rules.

## Context

The app looks calm but plain. The owner wants a more distinctive look from two styles used in separate places: frosted glass surfaces and a dot-matrix look, without making workout screens harder to read.

## Decision

1. **Glass (`NsGlass`)** on five surfaces only: the tab bar, bottom sheets, the rest bar and the logger stats strip (the Energy hero was dropped: nothing scrolls behind it). Blur with a copper-tinted fill and a thin border. It is solid (opaque tinted fill, same border) with reduce motion, high contrast, or when `NsGlass.blurEnabled` is false, which is the one switch for a low-end device. Never over a scrolling list.
2. **Dot-matrix numbers (`NsDotNumber`)** on four values only: the rest countdown, the Energy score, the PR badge and the brand mark. Drawn by a painter from a 5x7 glyph table, not a font file (no asset, no licence). Screen readers get the real value. Above text scale 1.3, or for a character with no glyph, it shows plain text.
3. **Dot textures** for data decoration. `NsDotGrid` is the kit primitive; the Muscle recovery map has its own lattice (it needs per-muscle shapes). The app has no goal rows, and chart backdrops were left out (stage 4). Hidden from screen readers; the caller supplies the semantics of what the dots show.
4. **Unchanged:** set rows, weights, reps, volume, time, Settings, Health values and all other numbers stay plain text. The Today top (Next card, Start activity) is not redesigned. Watches and widgets are out of scope.

## Consequences

- UI only: no Supabase, Codemagic or store step, and no deploy order.
- Blur costs frame time on low-end Android. Device checks in `docs/RELEASE.md` decide whether `blurEnabled` defaults off there.
- Status: implemented in source (kit, glass tab bar, sheets, rest bar and logger stats strip, dot numbers, dot muscle map; #218 stages 1 to 5). Not released or device-verified. The Energy hero is not on glass: nothing scrolls behind it. Combined device gate: [RELEASE.md](../RELEASE.md#glass-and-dot-matrix-combined-device-gate-adr-0029-218-none-run).
