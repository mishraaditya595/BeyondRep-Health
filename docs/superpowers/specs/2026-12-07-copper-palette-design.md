# Copper palette design

Date: 2026-12-07. Owner: Adi. Status: approved by Adi 2026-12-07.

## Why

Adi wants BeyondRep to look warmer and more its own: warm dark surfaces and a copper-orange brand colour instead of the lime and cool blue-grey of the card refresh (#143 to #151). The palette came from a reference image Adi supplied:

| Role | Colour |
| --- | --- |
| Background | `#171513` |
| Surface | `#2A241F` |
| Primary accent (copper) | `#E49160` |
| Muted copper | `#A76E4C` |
| Deep terracotta | `#7A533C` |
| Primary text | `#F5F3F0` |

Principles (Adi's): (1) dark, warm surfaces, no pure grey or blue-tinted darks; (2) copper for buttons, active states, highlights and brand; (3) charts use shades of copper rather than all bright orange; (4) minimal gradients, solid colours and subtle tonal steps; (5) the logo uses the same copper; (6) semantic colours (recovery, warning, error, success) stay independent.

## Decisions

- **Metric colours, option A (Adi, 2026-12-07):** training becomes copper. Time, distance, heart, energy, sleep and body keep their colours. Activity (steps, active kcal) moves off orange, which would sit too close to copper, to a soft green. Screenshots of A and B: `copper-palette/` in the project files.
- **Card tint (Adi, 2026-12-07):** cards use the softest of three tints, `#23211F`, a near-neutral warm charcoal, instead of the image's `#2A241F`; soft fill, border and accent soft were calmed to match. Screenshots `copper-palette/tint_*.png`.
- **Light mode (proposed, not objected to):** the app keeps following the system setting. Light mode becomes a warm cream theme with a deeper copper so white text on buttons passes AA.
- **Scope (proposed):** phone (all screens via tokens), Apple Watch, Wear OS (app, tiles, complications), iOS and Android home screen widgets. Not in this PR: the website and the app icon or logo (a separate logo thread owns that), and the prototype (never modified).

## Approach

One sensible way: every platform already keeps its colours in one place (phone `BeyondRepPalette` plus a few literals in `page_header.dart` and `sleep_stages.dart`; Apple Watch `Palette.swift` and `WatchLook.swift`; Wear `Palette.kt`, `WatchLook.kt`, tile preview drawables; widgets `Theme.swift`, `Theme.kt`, `widget_colors.xml`). The change swaps those values and moves the few literals into tokens. Screen-by-screen recomposition is not needed: layout, type and components stay as they are. A per-screen restyle was rejected because the card refresh is a week old and Adi asked for colours, not new layouts.

## Tokens

### Phone, dark

| Token | Now | New |
| --- | --- | --- |
| accent (`lime`, rename to `copper`) | `#D6FF60` | `#E49160` |
| canvas | `#0B0F13` | `#171513` |
| surface | `#171E24` | `#23211F` (Adi, softest tint; the image's `#2A241F` felt too brown) |
| soft (fields, inner boxes) | `#202932` | `#2D2A27` |
| ink | `#F5F7F6` | `#F5F3F0` |
| muted | `#A5B0B8` | `#B5AA9F` |
| border | `#34404A` | `#383431` |
| accent soft (tag fill, selected chip, done set) | `#303F26` | `#382C25` |
| on accent (text on copper buttons) | canvas | `#171513` (7.4:1) |

Nav bar, hero and map land take warm equivalents of their current values.

### Phone, light (warm cream)

| Token | Now | New |
| --- | --- | --- |
| primary | `#316946` | `#A05228` (white text 5.6:1; was #A4552A, darkened so training text passes 4.5:1 on the light soft fill) |
| canvas | `#F2F4F2` | `#F5F0EA` |
| surface | `#FFFFFF` | `#FFFFFF` |
| soft | `#EAF0EA` | `#F4EEE7` |
| ink | `#172B22` | `#2A1F18` |
| muted | `#586E62` | `#6F5F54` |
| border | `#D7E2D8` | `#E6DACD` |
| accent soft | `#E2EEDC` | `#FAEBDF` (`#8F4A24` text on it 5.7:1) |

### Metric colours

| Metric | Dark | Light |
| --- | --- | --- |
| training | `#E49160` (was lime) | `#A05228` (was `#3D7A12`) |
| activity | `#9BD27E` (was `#FFA24A`) | `#3F7A22` (was `#A84E00`) |
| time, distance, heart, energy, sleep, body | unchanged | unchanged |

All pass 4.5:1 on the new surfaces; `metric_colors_test.dart` keeps checking it.

### Charts (principle 3)

Training charts use the copper ramp instead of bright copper at 25% alpha: dark deep terracotta `#7A533C` for low or "not today", muted copper `#A76E4C` for middle, copper `#E49160` for today, the latest or the highest level. Light uses the same three steps tuned for cream (builder picks values that keep bars distinguishable; text never sits in these). This covers the training calendar heat levels and the strength trend bars; week dots are the single training copper. Other metrics' charts keep the current 25% alpha rule.

### Semantic colours (principle 6)

Caution amber, destructive red, heart red, energy mint and the recovery band colours stay as they are. Pace colours on the route map: fast green stays, steady moves from lime to sand `#E8C8A0` (my call: copper next to the orange "slow" would read as one colour), easy yellow and slow orange stay. The route line itself is copper in dark and `#A05228` in light.

### Watches and widgets

The watches are dark only and take the phone's dark values: canvas `#171513`, surface `#23211F`, ink `#F5F3F0`, secondary `#B5AA9F`, accent (`performance`) `#E49160` with dark text, accent soft `#382C25`, `WatchLook` training `#E49160` and activity `#9BD27E`. Widgets take both the dark and the light pairs.

## Guards and tests (TDD)

- Extend `metric_colors_test.dart` to the new values (fails first).
- New design test: every dark neutral (canvas, surface, soft, border, muted, nav) is warm, meaning red ≥ green ≥ blue and red > blue. This pins principle 1.
- Contrast tests for on-accent text on copper (dark and light) and accent text on accent soft.
- `literal_colour_guard_test.dart`: the `page_header.dart` and `sleep_stages.dart` literals move into tokens.
- Watch core tests (`WatchLookTests.swift`, `WatchLookTest.kt`) and `tool/test_widget_embedding.py` updated to the new values.

## Not changing

Layouts, type, spacing, components, copy, data, sync, permissions. No database job, no deploy order, no watch build level change (colours are not part of the link protocol).

## Docs

`docs/DESIGN_SYSTEM.md` (palette, metric table, the "one accent job" and training rules that name lime), `docs/WEARABLES.md` watch look, and a "Copper palette" device-check section in `docs/RELEASE.md` (phone light and dark, tablet, Apple Watch, Wear OS, widgets, complications).

## Left to the builder

Exact warm values for nav, hero and map land; the light chart ramp; the dark route map style JSON greys (warm them only where they are pure or blue grey, keep water blue).
