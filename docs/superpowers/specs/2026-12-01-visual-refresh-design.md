# Card refresh: design

Status: draft for Adi's review, 1 Dec 2026.
Inputs: Adi's Apple Fitness screenshots (presentation reference only), the mockups at https://claude.ai/artifact/XF8oFXWqvsrnHJm9dnCZ3R (copy in project files `visual-refresh/mockups-v1.html`, real "before" renders in `visual-refresh/before/`), and the audit `visual-refresh/2026-12-01-ui-audit.md`.

## Why

Adi finds every BeyondRep screen dated and boring: the font sizes and weights, the cards and containers, the colours and how they combine. The Apple Fitness app shows the feeling he wants: the same rounded card everywhere, each number in the colour of what it measures, a big number with a small unit, a short plain title on each card, and little else. Information looks friendly instead of intimidating. We are not copying it: no Apple names, rings, icons or layouts one to one.

Success: someone new can glance at any screen and read it in a second; any two screens look like the same app; the phone and both watches use the same colour for the same thing.

## Goals

1. One card style across the phone app: filled, no outline, one radius, one inner padding, one title style.
2. Every number about a measurement is shown in its metric colour, big, with its unit small beside it in the same colour.
3. A documented metric colour palette, light and dark, that passes contrast, and lives in one place in the kit.
4. Fix the inconsistencies the audit found (formats, headings, loading and error states, nav padding, literal colours, icons).
5. Recompose Today, the finished workout, Progress, Health and Train so each leads with a summary and leaves out clutter.
6. Bring the Apple Watch and Wear OS apps onto the same colours, number style and card shape.

## Non-goals

- New features or changed behaviour. Data, sync, backup, permissions and what each screen can do stay the same.
- The route map itself. The "Explore vector map tiles for routes" thread owns `ActivityRouteMap`, its style, the pace-coloured line and the full-screen map. This design only places the map's card on the finished-activity page.
- A bundled typeface. We keep the platform font (SF Pro on iOS, Roboto on Android).
- Exercise thumbnails or illustrations.
- Changing which tabs exist or how navigation works (UX simplify decided that).
- Watch behaviour differences that are not visual (for example Wear OS puts Start on every Train card while Apple Watch opens a preview first). Listed under "Left for later".

## Anti-goals

- A rainbow. Colour marks data, never decoration: no tinted backgrounds on every card, no gradients, no colour on words that are not numbers or data marks.
- Losing information Adi asked to keep. The muscle recovery body map stays.
- Colours that fail contrast in light mode, or meaning carried by colour alone.
- Showing missing data as zero or as a coloured dash that looks like a value.
- Undoing the calm rules from UX simplify (one primary button per screen, sentence case, plain words, info icons only on Health).

## Approaches considered

- **A. Restyle the kit only.** Theme and shared widgets change, layouts stay. Cheap and instant everywhere, but busy screens stay busy.
- **B. Restyle the kit, then recompose screen by screen.** A first, then one stage per screen. **Adi picked B** ("Restyle first, then recompose screen by screen").
- **C. New identity.** B plus a bundled font, new nav and hero. Risks undoing UX simplify and adds size and licensing questions.

Adi also decided to change the calm rule "lime only for the primary action": buttons keep lime, and each metric owns a fixed colour, documented well.

## The visual language

### Metric colours

Each kind of number has one colour everywhere (phone, tablet, both watches). Light-mode shades are darkened so text passes 4.5:1 on the white card and on the light canvas; dark shades pass on the dark card.

| Metric | Used for | Dark | Light | Contrast dark on `#171E24` / light on `#FFFFFF` |
|---|---|---|---|---|
| Training | Volume, working sets, workouts, streak, trained-day dots, best set | `#D6FF60` | `#3D7A12` | 14.7 / 5.3 |
| Time | Workout time, moving time, week time | `#FFD54A` | `#8A6400` | 11.9 / 5.4 |
| Distance | Walk, run, ride, swim distance; pace and speed | `#5CC8FF` | `#0B6BA8` | 9.0 / 5.7 |
| Heart | Heart rate, resting HR, HRV, walking HR, VO2 max | `#FF6B6B` | `#C0282D` | 6.1 / 5.9 |
| Energy | The energy score and its ring | `#4EE6B0` | `#0A7A58` | 10.6 / 5.3 |
| Sleep | Time asleep, sleep score, stages | `#C1A9FF` | `#6650AB` | (existing tokens kept) |
| Activity | Steps, active kcal | `#FFA24A` | `#A84E00` | 8.4 / 5.6 |
| Body | Weight, body fat | `#FF8AC2` | `#A8327A` | 7.8 / 6.2 |

Rules:
- Numbers that are not a measurement (exercise count, set number, dates) stay ink.
- Labels above numbers stay ink or muted; only the number and its unit take the colour.
- Charts draw in the metric colour; "not today" or "outside range" bars use the same colour at 25% opacity.
- Energy is always mint. The band ("Low", "Good") is a word beside the number; Low adds the existing amber `NsTag`, never a red number.
- Sleep stages are shades of the sleep colour (deep strongest, core, REM lighter, awake muted grey), not borrowed colours.
- Training lime in dark mode is the same lime as buttons. That's accepted: in dark mode, lime already means "your training". Buttons are distinguished by shape.
- Warnings keep the existing caution amber and destructive red; heart red is its own token, not `destructive`.
- `DESIGN_SYSTEM.md` gets a "Metric colours" section with this table, the rules, and the contrast figures. A test checks each pair's contrast so a later edit cannot break it.

### Numbers

One component draws every headline number (working name `NsMetricValue`): value in the metric colour, unit after it at 55% of the value's size, same colour, same weight; tabular figures. Three sizes:
- Large (34): the one headline number on a page (finished workout title value, Health detail value).
- Medium (24): card values (tiles, workout details grid, session rows).
- Small (17): inline values in rows (sets, splits, factor rows).

Value and unit are separate arguments everywhere; formatting functions return the number and the unit separately instead of one string. Words like "today" or "avg" move to the label line ("Today", "Average").

### Cards

- One card: filled surface, **no border** in either mode, radius 22, padding 16, gap 10 between cards and between grid tiles.
- Inner tiles inside a card (factor boxes, set badges, icon circles): radius 14.
- Card title: 17, w700, sentence case, ink. A tappable card has a small chevron in a muted circle on the right of its title, never an arrow or a "View details" link.
- Section headings (above cards): 20, w800, `SectionHeading`, optional right action.
- Page titles keep `PageHeader` (34, w800).
- Light canvas moves to `#F2F4F2` so white borderless cards still stand out; dark canvas and surface stay.
- The hero frame (dark green gradient) is retired from Today. It stays only where a screen needs one strong call to action with no other content (none after this refresh; the widget remains in the kit for now and is removed in the last stage if unused).

### Type

The theme carries the whole scale; features never set a literal font size, weight or letter spacing (a guard test enforces it in `lib/features`):

| Role | Size | Weight |
|---|---|---|
| Page title | 34 | 800 |
| Section heading | 20 | 800 |
| Card title / sheet title | 17 | 700 |
| Body | 15 | 400 |
| Label above a number, secondary | 13 | 500, muted |
| Tag | 12 | 800 |
| Metric value L / M / S | 34 / 24 / 17 | 700, tabular |

### Formats (one set of functions, in `lib/core/`)

- A date in a list or detail line: "Tue 24 Nov" (adds the year only when not this year). "Today" and "Yesterday" replace it when they apply. The Today page header keeps "Tuesday, 24 November".
- A time of day follows the phone's 12 or 24 hour setting. No "(UTC+05:30)" suffix unless the workout was in a different time zone from the phone now.
- One session's elapsed time is a clock: "47:12", "1:17:32". A total across days or a sleep length is "1h 15m" (no leading zero on minutes: "1h 3m").
- Rest and step counts keep their current wording ("1 min 30 s", "1,200").
- Distance always has two decimals: "5.20 km".

### Same situation, same look

- Loading: skeleton cards in the shape of what's coming on tab pages; a centred spinner only on full-page pushes.
- Error: `InsightCard` with one sentence and "Try again". Wording "Couldn't …" everywhere.
- Empty: a card with one sentence and, when there is one, the one action that fixes it.
- Today and Train show the unfinished workout, failed program load, no program and empty program states with the same card and the same button words.

### Smaller fixes

- Every scrolling page pads its bottom by `navClearedBottomPadding`, so nothing sits under the floating nav. The exercise library's add button sits above the nav.
- `NsBackButton` everywhere (Account and conflict review included).
- One icon family: Material outlined. `favorite_border`, `sync_outlined`, `bolt_outlined`, no rounded or filled strays.
- Raw `ListTile`s become `NsListRow`.
- `_RecentLoadBars` is replaced by `NsBarChart`.
- One trend style: `NsTrendLabel` (▲▼ plus words, coloured by whether it's better). `StatTile`'s literal green and red go.
- No literal colours in `lib/features` (guard test); warm-up amber becomes the caution token; nav bar literals move into the palette.
- The muted colour is read one way (`theme.mutedColor`).
- "Muscle Recovery" becomes "Muscle recovery".
- The info button on the outside-workout page goes (info only on Health).
- Add set is the same outlined button on the phone logger and the watch mirror.

## Screens

Mockups for each are in the artifact above. "Now" shots are real renders from the app at 390 dp.

### Today
1. Header: "Today", date line, avatar.
2. Next workout card: training icon circle, workout name, "Next in <program> · <n> exercises", round lime Start (48 dp). Unfinished workout replaces it with the same card shape and a Resume button. No hero frame.
3. Start activity, full-width outlined (unchanged rule).
4. Energy card: mint ring, score, band word, one line of advice; opens Health. Replaces the `Energy <score> · <label>` status line.
5. Two-by-two health tiles, each a card with title + chevron, label ("Last night", "Today", date), medium value in its colour and a tiny picture: sleep stage bar, steps by hour, resting HR 30-day line, weight (latest and 30-day change). Missing data: the tile says what's missing in words, no picture.
6. This week card: Workouts as a plain count ("2", training colour; no "of N", since programs have no weekly target and adding one would be new stored data), Time (time colour), seven day dots with trained days filled in training colour and today ringed. *(My call; the mockup's "2 of 4" is dropped.)*

### Finished workout (BeyondRep strength, activity and outside workouts)
1. Title (workout name), one large headline value (volume for strength, distance for an activity with distance, time otherwise), one quiet line "Tue 24 Nov · 18:05–18:52 · iPhone". The existing tags stay beside the quiet line: the sync flag `NsTag` (not backed up, conflict) and the Apple Watch / Watch tag. An activity's kind shows as its icon beside the title.
2. "Workout details" card: two-column grid of label over medium value: Workout time, Volume, Working sets, Exercises, Avg heart rate, Max heart rate, Active energy (Health values only when Health has them; on Android the label stays "Calories" as today; a line under the grid names the source). Activities show Time, Distance, Pace or speed, Heart rate, Effort. Nothing shown on today's page is dropped except the "started at" pill (folded into the quiet line) and the read-only note. *(My call.)*
3. Route card (activity, from the route map thread) and splits card.
4. One card per exercise: name, muted equipment line, set rows with small values, the best set in the training colour with a "Best" tag. Warm-up rows say "Warm-up" in muted text.
5. Delete stays at the bottom. The "started at" pill and the read-only note go.
6. An outside workout (from another app) uses the same page and cards, with the source in the quiet line.

### Progress
1. Two tiles: Volume and Time this week.
2. Calendar card: month with trained days filled; under it Sessions and Week streak values.
3. Muscle recovery card (kept, body map recoloured: recently trained in the training colour, fading to the muted fill).
4. Strength trend card: exercise picker, best load as a medium value, bar chart in training colour.
5. Sessions list: the existing 30 days / 90 days / All time chips stay as the Sessions section's filter, with the same behaviour as today (they filter the list, the strength trend's exercises and outside workouts). Under them, one row-card per session with a kind icon, the name, one medium value (volume for strength, distance or time for activities and outside workouts) and the day on the right; the list is not capped and there is no new "all sessions" page. This replaces the three summary tiles and the training summary card. The strength trend keeps its kg/lb chips. *(My call; the mockup's "All ›" is dropped.)*
6. The "Only finished BeyondRep workouts appear here…" footnote goes; the empty state explains instead.

### Health and its detail pages
1. Energy card at the top as on Today, bigger ring.
2. Sleep, Heart, Activity, Body cards in the new card style, values in metric colours, mini charts in metric colours. Info buttons stay (Health only).
3. Detail pages: one large value with its unit, the range chips, the chart in the metric colour, the "your normal" band as a soft fill of the same colour, then facts as label-over-value pairs. `DetailStat`, `DetailRow` and `HealthValue` all render through `NsMetricValue`.

### Train, programs and the logger
1. Quick workout and Start activity as two equal small cards with an icon.
2. Program header as a `SectionHeading` with ⋯ (Edit program, Switch program). New program and Explore stay as two compact outlined buttons under it, since Explore is the only way into ready-made programs, workouts and the exercise library. *(My call; the mockup left them out.)*
3. Routine cards: icon circle, name, preview line, round Start on the right (lime only on Next; outlined otherwise; none while a workout is open). The card's ⋯ moves to a long-press menu and to the workout page. The card body still opens the workout page.
4. Programs, ready-made programs and workouts, exercise library and exercise detail pages use the same cards, titles and rows.
5. Logger: cards borderless, set badges radius 14, weight and reps values tabular; the rest bar becomes a filled card with the time in the time colour. No layout change (UX simplify stage 2 anatomy is kept).
6. Live activity: moving time in the time colour, distance in the distance colour, large size.
7. Watch mirror page: same card and set row as the logger.

### Account and sync
Same card and title styles, `SectionHeading`s, `NsBackButton`. No layout change.

## Watches

Both watch apps get the same metric palette and number style; layouts and behaviour stay.

- Palettes (`Palette.swift`, `Palette.kt`) gain the eight metric colours (dark values) and a separate `heart` token (`#FF6B6B`) distinct from `destructive`.
- Numbers and their units take the metric colour; units are smaller than the number. Labels go ink.
- Energy ring and score are mint; the band word says Low/Good. Sleep stages are shades of the sleep colour.
- One title style on both watches (ink, semibold) for "Train", "Rest", "Next", "Done"; the Next card loses its lime border and gets a small "Next" tag like the phone.
- Cards radius 12, inner boxes 10 on both watches.
- Primary button: lime fill on both for the one primary action per screen (Log set, Start, Save workout, summary Done). Apple Watch's plain Save and Done become prominent to match Wear OS.
- The workout summary's heart rate takes the heart colour; time takes the time colour.
- Apple Watch's duplicated band colour switch becomes one function.
- `docs/WEARABLES.md` gets a short "Watch look" section pointing at the metric colour table.

## Stages

Each stage is one PR that ships and verifies on its own. Every stage records before/after screenshots in light, dark, tablet and 2x text.

1. **Kit and tokens.** Metric colour tokens (theme extension), `NsMetricValue`, borderless card theme, type scale in the theme, one trend style, formats module, nav padding helper applied to every page, literal-colour and literal-type guard tests, contrast test, `DESIGN_SYSTEM.md` "Metric colours" and updated calm rules. Existing widgets (`StatTile`, `HealthValue`, `DetailStat`, `DetailRow`, `_Fact`, `_SummaryCard`) render through `NsMetricValue`. Every screen changes look; no layout changes.
2. **Today.**
3. **Finished workout and Progress** (coordinate the activity page with the route map thread).
4. **Health and detail pages.**
5. **Train, programs, library, logger, live activity, watch mirror, account.** Also the remaining small fixes and removal of unused kit widgets.
6. **Watches** (Apple Watch and Wear OS in one PR).

Stage 1 is the riskiest for tests: many widget tests find text like "62.5 kg" as one string. Those tests change to find the value and unit separately, or use the semantics label, which stays "62.5 kilograms" style for screen readers.

## Accessibility

- Contrast: every metric colour pair passes 4.5:1 on its card (test).
- Colour never carries meaning alone: every coloured number has a label; trends have ▲▼ and words; the Best set has a tag.
- A value and unit read as one phrase to screen readers ("6,420 kilograms"), not as two.
- Large text: metric values wrap under their label at 2x; grids drop to one column via `NsResponsiveGrid`.
- Tablet: two columns from 840 dp stay as today.

## Left to the builder

- Exact sizes of icons and mini charts, and the skeleton shapes.
- Which Material outlined icon represents each workout kind.
- How `NsMetricValue` exposes semantics (one `Semantics` label vs merge).
- Whether the hero frame widget is deleted in stage 5 or kept for a future need.

## Left for later

- Watch behaviour alignment (Start on every Wear OS card vs Apple Watch preview).
- Exercise thumbnails.
- A light theme for watches (both are dark only).
