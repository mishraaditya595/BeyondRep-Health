# BeyondRep Performance V2 — design system

**Source of truth:** `prototypes/performance-v2/`. The browser loads `styles.css`, then `performance-v2.css`, then `performance-v2-theme.css`; later overrides win. The older green-and-serif look is *not* the current reference.

## Character
A bold athletic performance instrument panel, not a bland clinical dashboard. Strong compact headlines, opaque warm charcoal surfaces, small but legible signal panels, a deep warm-brown workout hero, copper actions, and purposeful purple sleep signals. The copper palette (2026-12-07, implemented in source, not device-verified) replaced the lime accent and the cool blue-grey neutrals. Avoid generic Material defaults, universal glass blur, decorative gradients on every card, or invented readiness scores.

| Semantic token | Dark | Light |
| --- | --- | --- |
| Canvas | `#171513` | `#F5F0EA` |
| Surface | `#23211F` | `#FFFFFF` |
| Surface soft | `#2D2A27` | `#F4EEE7` |
| Ink | `#F5F3F0` | `#2A1F18` |
| Secondary ink | `#B5AA9F` | `#6F5F54` |
| Border | `#383431` | `#E6DACD` |
| Performance (copper) | `#E49160` (text on it `#171513`) | `#A05228` (white text) |
| Accent soft (tag fill, selected chip, done set) | `#382C25` | `#FAEBDF` (copper text on it `#8F4A24`) |
| Sleep | `#C1A9FF` | `#6650AB` |
| Caution | `#FFD18B` | `#896123` |
| Destructive | `#FF8587` | `#9F3041` |

**Warmth rule:** every dark neutral has red >= green >= blue and red > blue, so no dark surface reads grey or blue (`test/design/palette_warmth_test.dart`). Dark surface `#23211F` is the softest of three tints Adi compared; the reference image's `#2A241F` felt too brown. **Literal guard:** no `Color(0x` in `apps/mobile/lib` outside `beyondrep_theme.dart` and `charts/sleep_stages.dart`; every other colour comes from a token.

Copper is the CTA inside the **dark hero** in both modes; ordinary small text on light surfaces uses the deeper copper `#A05228`. There is no hero frame component any more (`NsHeroFrame` was removed). The two warm browns remain as tokens: `heroDark` (`#1E1713`) is the avatar letter colour on the copper avatar in dark mode, and `heroLight` (`#2A1F18`) is the snackbar background in light mode. Large headlines such as **SHOW UP. GET STRONG.** use system sans bold 850–950, tight tracking, uppercase; page headings 30–38sp, body 14–16sp, supporting labels 11–13sp with accessibility scaling. Do not copy the HTML's unreadable 9px UI labels.

Spacing uses 4px rhythm (8, 12, 16, 20, 24, 32), page gutters 16–24, cards 22 radius (borderless), inner tiles 14, heroes 28, controls 12–16. Numeric data is tabular, with visible units/source/date. Practical tap sizes >=48dp; honor dynamic text, focus, voice assist and reduced motion.

## Components to translate
- `.v2-hero`: workout call to action, copper accent on a warm brown, distinct hierarchy
- `.v2-stat`, `.v2-snapshot`: quantified daily metrics
- `.v2-week`: week session adherence
- `.v2-health-feature`: category-specific sleep block, no clinical inference
- `.v2-set`: set logger with explicit completed state
- `.bottom-nav`: Today / Train / Progress / Health on compact; rail on tablets
- `.theme-switch`: accessible appearance choice in both modes

## Metric colours

Each kind of number has one colour everywhere (phone, tablet and both watches; the watches are dark only and take the dark values from `WatchLook` in their core packages, see `docs/WEARABLES.md` "Watch look"). Light-mode shades are darkened so text passes 4.5:1 on the white card and on the light canvas; dark shades pass on the dark card. The palette lives in one place, `lib/core/design/metric_colors.dart` (`NsMetric`, `ThemeData.metricColor`), and `test/design/metric_colors_test.dart` checks each pair's contrast so a later edit cannot break it.

| Metric | Used for | Dark | Light | Contrast dark on `#23211F` / light on `#FFFFFF` |
|---|---|---|---|---|
| Training | Volume, working sets, workouts, streak, trained-day dots, best set | `#E49160` | `#A05228` | 6.5 / 5.6 |
| Time | Workout time, moving time, week time | `#FFD54A` | `#8A6400` | 11.4 / 5.4 |
| Distance | Walk, run, ride, swim distance; pace and speed | `#5CC8FF` | `#0B6BA8` | 8.5 / 5.7 |
| Heart | Heart rate, resting HR, HRV, walking HR, VO2 max | `#FF6B6B` | `#C0282D` | 5.8 / 5.9 |
| Energy | The energy score and its ring | `#4EE6B0` | `#0A7A58` | 10.1 / 5.3 |
| Sleep | Time asleep, sleep score, stages | `#C1A9FF` | `#6650AB` | (existing tokens kept) |
| Activity | Steps, active kcal | `#9BD27E` | `#3F7A22` | 9.1 / 5.2 |
| Body | Weight, body fat | `#FF8AC2` | `#A8327A` | 7.4 / 6.2 |

Rules:
- Numbers that are not a measurement (exercise count, set number, dates) stay ink.
- Labels above numbers stay ink or muted; only the number and its unit take the colour.
- Charts draw in the metric colour; "not today" or "outside range" bars use the same colour at 25% opacity. The exception is training, which uses the copper ramp below.
- **Training chart ramp (low, mid, high):** dark `#7A533C`, `#A76E4C`, `#E49160`; light `#E9CDB8`, `#C98A63`, `#A05228`. Calendar heat levels use it and calendar day numbers pick black or white, whichever has the higher contrast with the cell. The strength trend draws the latest bar in high and earlier bars in mid. Text never sits on a ramp step except those day numbers.
- **Fatigue levels (Light, Moderate, Heavy):** the Progress body map fills a muscle with one flat colour per level, read with `Theme.of(context).fatigueColor(level)`. Dark `#E8C8A0` sand, `#E49160` copper, `#DF5A42` brick; light `#E3BE8E`, `#C0763F`, `#A3361F`. A muscle is Light from load 0.1, Moderate from 0.4 and Heavy from 0.7 (`fatigueLevelOf`); below 0.1 it is Recovered and keeps the grey fill. They are not the warning or error colours. Colour is never the only cue: the card lists the muscles by level and names the level for screen readers. Light-mode sand on white is low contrast as a fill, so the outline and the text list carry it.
- Energy is always mint. The band ("Low", "Good") is a word beside the number; Low adds the existing amber `NsTag`, never a red number.
- Sleep stages are shades of the sleep colour (deep strongest, core, REM lighter, awake muted grey), not borrowed colours.
- Training copper is the same as the button colour in both modes (`#E49160` dark, `#A05228` light). That's accepted: copper already means "your training". Buttons are distinguished by shape. Activity (steps, active kcal) moved from orange to soft green (`#9BD27E` dark, `#3F7A22` light) so it is not mistaken for copper (was orange before the copper palette).
- Semantic colours are independent of the palette and unchanged: caution amber, destructive red, heart red, energy mint.
- **Route map (copper palette):** the route line is copper in dark and `#A05228` in light; the pace colour steady is sand `#E8C8A0` (was lime), fast, easy and slow are unchanged. The dark map style greys are warmed (land `#171513`) while water stays blue; the place label is 3.8:1 on the land, better than before.
- Warnings keep the existing caution amber and destructive red; heart red is its own token, not `destructive`.
- A missing value stays "—" in muted ink, never 0 and never in a metric colour.

### Numbers

`NsMetricValue` draws every headline number: value in the metric colour, unit after it at 0.55 of the value's size, same colour, same weight (700); tabular figures. Three sizes (`NsMetricSize`): large 34 (the one headline number on a page), medium 24 (card values), small 17 (inline values in rows). Value and unit are separate arguments; words like "today" or "avg" go on the label line.

### Cards and type

- One card: filled surface, **no border** in either mode, radius 22, padding 16, gap 10 between cards and between grid tiles. Inner tiles inside a card (factor boxes, set badges, icon circles) have radius 14. Light canvas is `#F5F0EA` so white borderless cards stand out.
- Card title: 17, w700, sentence case, ink. Section headings (`SectionHeading`): 20, w800. Page titles (`PageHeader`): 34, w800.
- The theme carries the whole type scale; features never set a literal font size, letter spacing or colour (`test/design/literal_type_guard_test.dart`, `test/design/literal_colour_guard_test.dart`). Font weights are guarded too (`literal_type_guard_test.dart`: no `fontWeight:` in `lib/features`).

| Role | Size | Weight |
|---|---|---|
| Page title | 34 | 800 |
| Section heading | 20 | 800 |
| Card title / sheet title | 17 | 700 |
| Body | 15 | 400 |
| Label above a number, secondary | 13 | 500, muted |
| Tag | 12 | 800 |
| Metric value L / M / S | 34 / 24 / 17 | 700, tabular |

### Formats

All in `lib/core/formats.dart`: a date is "Tue 24 Nov" (year only when not this year; "Today" and "Yesterday" when they apply); a time of day follows `MediaQuery.alwaysUse24HourFormatOf`; one session's elapsed time is "47:12" or "1:17:32"; totals and sleep are "1h 15m", "1h 3m", "45m", "2h"; distance is "5.20 km".

### Scrolling pages and the nav bar

The shell uses `extendBody`, so the floating nav bar overlays the page. Every scrolling page pads its bottom with `navClearedBottomPadding(context)` (28 plus the system bottom padding; the shell supplies the nav height), so the last card is never under the nav.

## Shared Flutter components
All of these live in `apps/mobile/lib/core/design/`. Look comes from `BeyondRepTheme` (input, dialog, sheet, chip, switch, snackbar, menu and button themes), so use the widget and do not restyle it per screen. **Do not invent new components in a feature**: extend the kit in its own PR, then use it. `test/design_kit_guard_test.dart` fails on raw Material controls in `lib/features`.

| Need | Use | File |
|---|---|---|
| Text input (forms, sheets, search). With `maxLength` the counter stays hidden until 20 or fewer characters remain; `clearable` (needs a controller) adds a 48 dp Clear button; `tabular` aligns digits (weights, reps) | `NsTextField` | `inputs.dart` |
| Single choice select | `NsDropdown<T>` + `NsOption` | `inputs.dart` |
| Selectable pill / filter / unit toggle | `NsChip` | `inputs.dart` |
| Single-choice pill row with a detail line (effort after a set), each pill a button | `NsChoicePills` / `NsPill` | `inputs.dart` |
| Equal-width text tabs with a copper underline for the selected one, 48 dp each (exercise page Summary and History) | `NsTabs` | `tabs.dart` |
| Menu chip that opens a choice list, shows the chosen value (button and selected semantics) | `NsMenuChip` | `inputs.dart` |
| Text input pop-up (one field) | `showNsTextInput` | `dialogs.dart` |
| Text input pop-up (several fields) | `showNsInputSheet` + `NsInputSheet` | `dialogs.dart` |
| Form dialog without text input (e.g. conflict review) | `showNsDialog` + `NsDialog` | `dialogs.dart` |
| Yes/no question (dismiss = no) | `showNsConfirm` | `dialogs.dart` |
| Other pickers as a bottom sheet (`enableDrag: false` while a save is running); not the exercise picker | `showNsSheet` | `dialogs.dart` |
| Full-screen page for long pick lists (root navigator, normal push with swipe back); the exercise picker uses it | `pushNsFullPage` | `dialogs.dart` |
| Small menu as a bottom sheet (`NsAction` rows, destructive in the error colour) and the three-dots button that opens it (`NsMoreButton`, 48 dp) | `showNsActionSheet`, `NsMoreButton` | `dialogs.dart` |
| Short message (optional one action) | `showNsMessage` | `dialogs.dart` |
| Short message on a messenger captured earlier (survives a closing sheet) | `showNsMessageOn(messenger, ...)` | `dialogs.dart` |
| Capture the messenger before opening a sheet | `nsMessengerOf(context)` | `dialogs.dart` |
| Tab/page title, theme switch, avatar | `PageHeader` | `page_header.dart` |
| Sub-page back control | `NsBackButton` (in `AppBar`) | `page_header.dart` |
| Free-standing 48 dp icon control on a map or canvas (surface fill, outline, 16 radius, tooltip is its label) | `NsFloatingIconButton` | `floating_icon_button.dart` |
| Row with glyph, title, subtitle (optional `action` replaces the glyph box with a 48 dp control, its own semantics node; a `trailing` is capped at 30% of the window width so large text cannot take the row from the title) | `NsListCard` | `page_header.dart` |
| Slim pick-list row (glyph, title, subtitle, trailing; min 56 dp, button semantics, optional `selected` state; optional `customSemanticsActions` on the row's own node, for example Move up and Move down; `leading` (a widget, for example a set number) replaces the glyph box and is used instead of `icon`; optional `action` replaces the glyph box with a 48 dp control, its own semantics node, for example a favourite star, while the rest of the row stays the tap target) | `NsListRow` | `page_header.dart` |
| Status pill (`warning: true` for attention states, prototype amber) | `NsTag` | `page_header.dart` |
| Tinted note or hint (optional second, quieter action under the text, optional whole-card tap with ink) | `InsightCard` | `page_header.dart` |
| Quiet one-line status with a dot, optional 48 dp tap | `NsStatusLine` | `status_line.dart` |
| Section title with right label, optional 48 dp action, or a centred `trailing` widget such as `NsMoreButton` (not with `action`) | `SectionHeading` | `section.dart` |
| Card title (17, w700) with optional leading and a muted chevron when the card is tappable; the card owns the tap | `NsCardTitle` | `card_title.dart` |
| One workout or next step: metric-coloured icon circle, tag, title, subtitle, a round 48 dp primary (full-width labelled button from 1.6x text) optional outlined secondary buttons, `filled: false` for an outlined primary (round or full width), `tapHint` for the body hint, and `moreActions` + `onMore`: a visible 48 dp ⋯ button opens the action sheet (long press also does) and screen readers get each action as a custom action | `NsActionCard`, `NsActionCardButton` | `action_card.dart` |
| Label over a medium value, two columns, one at large text | `NsFact`, `NsFactGrid` | `fact_grid.dart` |
| One finished session in a list: icon, name, one value, day | `NsSessionRow` | `session_row.dart` |
| Loading placeholder on tab pages (static, no shimmer) | `NsSkeletonCard` | `skeleton.dart` |
| Headline number card with optional trend (drawn with `NsTrendLabel`) and `metric` colour; optional `trendTone` (an `NsTrendTone`) overrides the default up-better, down-worse tone, and Progress passes `NsTrendTone.neutral` for week changes | `StatTile` + `NsTrend` | `stats.dart` |
| Short card that jumps to one place: 36 dp metric-coloured icon circle and a `titleMedium` label, min 64 dp, one button node | `NsShortcutCard` | `action_card.dart` |
| Theme getters: `cautionColor` (warm-up and watch notices), `accentSoftColor` (done set fill), `strongSpan` (inline w700 span) | `ThemeData` extension | `beyondrep_theme.dart` |
| Headline number with unit in a metric colour (34, 24 or 17 dp, tabular figures, unit at 0.55, muted "—" when missing, one spoken phrase) | `NsMetricValue` | `metric_value.dart` |
| Metric colour for a kind of number (`NsMetric`: training, time, distance, heart, energy, sleep, activity, body), read with `Theme.of(context).metricColor(metric)`. `HealthValue`, `DetailStat` and `DetailRow` take `metric` (`DetailStat` and `DetailRow` also a separate `unit`) and draw through `NsMetricValue` | `NsMetric`, `ThemeData.metricColor` | `metric_colors.dart` |
| Date ("Tue 24 Nov"), time of day (follows the 12 or 24 hour setting), elapsed clock ("47:12"), total duration ("1h 15m") and distance value ("5.20"): `formatDayLabel`, `formatTimeOfDay`, `formatElapsedClock`, `formatTotalDuration`, `formatDistanceValue`; never hand-format these in a feature | `formats.dart` | `lib/core/formats.dart` |
| Outlined "i" explain button (48 dp target) | `NsInfoButton` | `info_button.dart` |
| Usual-range bar with optional today marker | `NsRangeBar` | `charts/range_bar.dart` |
| Month grid filled with the training metric colour by `levels` (day to 1..3, lightness steps), `marked` days with a dot, today ring, one-line legend ("Less", "More", "from another app"), optional `onDay` for trained days and `dayLabel` for each cell's spoken label; day numbers keep one baseline in a row | `NsMonthCalendar` | `stats.dart` |
| Check control for a logged row | `NsCheckButton` | `inputs.dart` |
| On/off setting row (label, optional subtitle, 48 dp target, switch semantics; no raw `Switch`/`SwitchListTile` in features) | `NsSwitchRow` | `inputs.dart` |
| Whole-number target with minus and plus (sets, reps, seconds; 48 dp buttons, disabled at the bounds, increase/decrease semantics, optional `format` such as 1:30) | `NsStepper` | `inputs.dart` |
| Pick several exercises with ticks and an `Add n` button (tick order, empty list on dismiss) | `showExercisesPicker` | `features/train/exercise_picker_sheet.dart` |
| Floating bottom nav | `FloatingNavBar` | `app/floating_nav_bar.dart` |
| Trend arrow + words | `NsTrendLabel` | `charts/trend_label.dart` |
| Score ring | `NsScoreRing` | `charts/score_ring.dart` |
| Bars / lines / sparkline (`NsLineChart` takes the metric colour; the normal band is that colour at 0.12) | `NsBarChart`, `NsLineChart`, `NsSparkline` | `charts/bar_series.dart`, `charts/line_chart.dart` |
| Sleep stages (awake is the muted grey, in code) | `NsStageBar`, `NsStageTimeline` | `charts/sleep_stages.dart` |
| Wide-window check (width >= 840 dp) | `isWideWindow` | `layout.dart` |
| Equal-width card grid (fewer columns at large text: the minimum item width grows by half the text-scale growth, so 200% text widens it 1.5x) | `NsResponsiveGrid` | `layout.dart` |
| Main and side columns (stacked when not wide) | `NsSplitColumns` | `layout.dart` |
| List with detail pane (`openListItem` selects when wide, pushes when narrow) | `NsListDetail` | `layout.dart` |

Deliberate deviation from the prototype: the light-mode inactive nav label uses `BeyondRepPalette.lightMuted` (`#6F5F54`, 5.7:1 on the nav surface at 10 px) because the prototype's `#647674` is 4.39:1 and fails the 4.5:1 text contrast guideline (`test/accessibility/training_library_a11y_test.dart`).

Pop-ups where the user types text use the input sheet (`showNsTextInput`, or `showNsInputSheet` with `NsInputSheet` for several fields): a bottom sheet that sits on top of the keyboard, never an `AlertDialog`.

Exercise pictures (`NsExerciseImage` in `core/design/exercise_image.dart`): in dark mode the thumbnails have saturation kept at 70% and brightness at 85% so the photographs sit quietly. The white backing is dimmed with the photo, and a picture that fails to load (shown as the fallback tile) is dimmed too. The hero picture on the exercise page is shown as is.

Feature-level (not kit) widgets: `showDaySheet` in `features/train/workout_source_sheet.dart` is the Your program day sheet (rest, new workout, ready-made workout, one of my saved workouts, workouts already in the program, with search over 8 entries) built from `showNsSheet`, `NsListCard` and `NsTextField`; `BetterFitCard` in `features/train/plan_fit_widgets.dart` is an `InsightCard` suggesting the program workout that rests the tired muscles. `ActivityRouteMap` in `features/progress/activity_route_map.dart` draws a recorded route as a still, non-interactive map (one line per segment, start and finish markers, the tile credit as a 48 dp link) on OpenStreetMap tiles from `routeMapTilesProvider`; its dark mode uses `darkModeTileBuilder`. `ActivitySplitsCard` in `features/progress/activity_splits_card.dart` lists the per-kilometre splits of a GPS-measured activity with pace text from `lib/features/workouts/domain/activity_format.dart`. `MuscleMap` / `MuscleRecoveryCard` in `features/progress/muscle_map.dart` draw the body map from a `MuscleRecovery`, each muscle in the flat colour of its fatigue level (see Fatigue levels), with a legend of Recovered, Light, Moderate and Heavy and the muscle names grouped by level, heaviest first. Its values come from `muscleRecoveryProvider`, derived from finished workouts in the last 72 hours (catalog muscle group per exercise with a completed working set, fading linearly); walks count as Light at most and fade over 12 hours; custom groups that don't name a drawn muscle are not drawn but are still named on the card. The card names the logged groups ("Legs"), never individual muscles the log cannot support.

Primary actions are `FilledButton`, secondary `OutlinedButton`, tertiary `TextButton` (all themed). Dispose `TextEditingController`s you create for a dialog or an `NsInputSheet` with `disposeAfterDialog` (`core/ui/`); `showNsTextInput` owns its controller.

## Layout and acceptance
320–599: single-column, nav bottom, 2-column metric cards only if text fits. 600–839: side rail and constrained content. 840+: side rail, up to ~1120dp dashboard and optional secondary panel. Don't stretch content just because tablet width is available. Test 320, 390, 700, 1024, 1366 logical widths in light/dark, landscape, split screen and 200% text scale.

The HTML is a simulated **393×852 phone**, not a reference for tablet composition. Flutter must **adapt** the aesthetic, not copy absolute CSS positioning or unsupported tiny controls.

## Calm rules (2026-11-30)
These rules supersede `prototypes/performance-v2/` where they differ (the prototype itself is not modified). They come from [the UX simplify design](superpowers/specs/2026-11-30-ux-simplify-design.md), section 6.

- **Type minimums:** body text at least 15 and secondary text at least 13 at 1x scale; tags and small labels 12. The theme sets these (`bodyMedium` 15, `bodySmall` 13, `labelSmall` 12, `labelMedium` 13); use the tokens, not literal sizes. Below 13 by design: tags (`NsTag`, 12) and the bottom navigation labels (`labelSmall`, 12), which share a 5-way row that is about 56 dp wide per tab on a 320 dp phone.
- **Map credit:** the route map's attribution line is 9 pt by owner decision; features use `Theme.of(context).mapCreditStyle` (`beyondrep_theme.dart`), never a literal size.
- **One accent job:** copper (primary) marks the single primary action on a screen and the selected tab, and training data in both modes (the training metric colour equals the button colour, `#E49160` dark and `#A05228` light; buttons are told apart by shape). Every other number takes its metric colour (see Metric colours). Text links, outlined buttons and secondary buttons are neutral (`onSurface`). On Train the Next routine card's round Start (or `Pick a program` when there is no program) is the only `FilledButton`; the other routine cards have a round, neutral Start, and Quick workout and Start activity are equal `NsShortcutCard`s, not buttons (`test/train/train_routine_list_test.dart`).
- **No uppercase eyebrows** on page headers or cards. Sentence-case titles only; `test/calm_ui_guard_test.dart` fails on the word (any case, also inside identifiers) in `lib/`, and on all-caps words of four or more letters in visible strings (abbreviations HRV, SDNN, RMSSD, GPS, JSON and HIIT are allowed). Do not style labels with `toUpperCase()`.
- **Info (i) icons** only on the Health page and its detail pages, not on Today tiles or start cards.
- **Plain words:** no "locally", "in this phase", "calibrated" or "connection needed" in user-visible text (the account and sync pages are exempt), also enforced by the guard test.
- **Logger anatomy (UX simplify stage 2):** the top bar holds back, the workout name over a ticking clock ("Paused" while paused), a ⋯ workout menu (Pause or Resume, Open on Apple Watch when a paired watch has the app, Discard) and the one copper `Finish` button. Each exercise has a name, a muted equipment line and one ⋯ menu (Swap when it applies, Rest time, Remove exercise); the set table and its Add set outlined button follow. A rest bar (`RestBar`: `m:ss`, −15 s, +15 s, Skip; "Rest paused" while paused) sits at the bottom only while rest runs. Menus use `showNsActionSheet` and `NsMoreButton` from `lib/core/design/dialogs.dart`; no big heading, set count, Pause/Finish row, rest chips or per-exercise count pill. Pinned by `test/train/active_workout_layout_test.dart`. **Quick effort:** right after a working set is ticked, "How hard was that? (optional)" and `NsChoicePills` (Easy 4+ left RPE 6, Good 2-3 left 7.5, Hard 1 left 9, Max 0 left 10) sit under that set only; a tap saves the RPE and folds into a tag ("Hard · 1 left", or "RPE 8" for other values) that reopens the pills; ticking the next set moves the question (a second tap on the question folds reopened pills; timed sets show the words without "left" hints). The tile offers this only when `effortEditable` is set, which only the logger does: the watch mirror never asks and its tag is read-only. Both watches ask the same four words plus Skip after Log set.
- **Routines (UX simplify stages 4 and 5, card refresh stage 5):** a program has no weekdays. Train lists every routine workout as an `NsActionCard` in order: a metric-coloured icon, an optional tag, the name, a two-line exercise preview, a round 48 dp Start and a visible ⋯ (48 dp, its own screen-reader node) that opens Edit and Remove from program. A long press opens the same menu, and screen readers get the same actions as custom actions. Only the Next card's Start is copper and filled; the others are round and outlined; while a workout is open no card has a Start and Resume is the one filled button. Today shows only the Next workout, as described in the Today composition bullet below. An empty program shows `Add a workout to <program>` and an Add a workout button instead. Tapping a Train card body opens the program builder, not a read-only detail. The words "Today" and "Rest day" never describe a program workout; `test/routine_wording_guard_test.dart` pins that.
- **Program and workout page anatomy (Edit program redesign):** the program page (`program_edit_page.dart`) is titled with the program name and has one ⋯ (Rename, Description, Make active, Delete program) and no Save: one row per workout with its exercise count, the `Next` tag and a chevron, long-press drag reorder (`ReorderableDelayedDragStartListener`) with Move up and Move down as the assistive path, and an Add workout button that opens a sheet (Empty workout, Use a ready-made workout); every change saves straight away. The workout page (`workout_edit_page.dart`) is titled with the workout name, has one ⋯ (Rename, Duplicate, Remove workout) and the one copper Save in the top bar, numbered exercise rows showing targets (`rowTargetsLabel`) with no trailing icons, a tap that opens the exercise sheet, the same long-press reorder, and Add exercises; leaving with changes asks `Discard changes?`. The exercise sheet (`exercise_sheet.dart`, `showExerciseSheet`) holds `NsStepper` controls for sets, reps or seconds and rest, a Note field, Swap, Remove and the one copper Done.
- **Train and Today anatomy (UX simplify stage 5, card refresh stage 5):** Train, top to bottom: two `NsShortcutCard`s (Quick workout and Start activity), a `SectionHeading` with the program name and a ⋯ (Edit program and Switch program), New program and Explore, then one `NsActionCard` per routine workout in order, in a `NsResponsiveGrid` of at most two columns from 840 dp. The Next card carries the `Next` tag and the one copper Start. With no program the page shows one card, Start with a program, with Pick a program (copper) and Build your own; it leaves out Quick workout because Train shows that card above it. The shared state cards (`workout_state_cards.dart`: an unfinished workout with an `Unfinished` or `Paused` tag, an activity in progress, the recovery error) are the same on Today and Train; the recovery error says "Couldn't …" with Try again, and Try again re-reads the active workout. Today is described in the Today composition bullet below. There are three bottom items (Today, Train, Progress); Health is a pushed page from Today.
- **Today composition (card refresh stage 2):** top to bottom: header and date, optional watch and backup notices, one `NsActionCard` (Next workout, unfinished workout or Start with a program), a full-width outlined Start activity (hidden while a workout is unfinished or needs recovery), the `Health` heading with Open, then `TodayHealthRow` (one `TodayEnergyCard` only when a score is ready, then four tiles) and the This week card. Cards are 10 apart and the Health heading has 24 above it. From 840 dp `NsSplitColumns` puts the action card, Start activity and This week on the left and Health on the right. Health keeps its Open action because it is the only way into the Health overview when there is no energy card. A primary button whose label is already in the card title sets `NsActionCardButton.semanticsLabel` so it is not read twice.
- **Finished workout composition (card refresh stage 3):** top to bottom: a header with the kind icon for an activity, the name, one large headline value (loaded volume, kilometres, or elapsed time when there is no volume or the distance is 0), and a quiet line with day, times and source plus the Watch and sync tags; a Workout details card (for a strength workout Volume, Working sets and Exercises in one row, then Workout time, then a divider and a full-width Active energy row with a heart icon when health data has energy, with the Health source line; activities keep an `NsFactGrid` of their own facts); Route and Splits cards for outdoor activities with a recorded route; for a strength workout Muscles worked (`WorkoutMusclesCard`: front and back body map, legend Not worked, Light, Moderate, Heavy, muscle names by level) and, with at least two heart rate samples, Heart rate (`WorkoutHeartRateCard`: graph, Low, Avg, High); How it felt (rating and note, a pencil icon button "Edit how it felt" at the top right, or one "Add how it felt" line when empty, and blocked reasons); one card per exercise (`ExerciseNameLink` title, which opens the exercise page when the exercise has a library entry, equipment, set rows, and an `NsTag` PR badge (PR weight, PR 1RM, PR set or PR time) on a set that beats every earlier workout, see `setPrBadges`); then Delete. `ActivityRouteMap` is placed inside the Route card only; the map and `route_map_tiles.dart` belong to the vector map thread and are not changed here. Cards are 10 apart. The outside workout page uses the same header and details structure.
- **Progress composition (card refresh stage 3):** top to bottom: week tiles (`StatTile`, with `NsTrendTone.neutral` week-over-week changes so no amber sits next to the time colour), the calendar card (`NsMonthCalendar` in the training colour, facts as `NsFact`s), Muscle recovery (body map with Front and Back), Strength trend (`NsBarChart` and the best load), and Sessions with the period chips and one `NsSessionRow` per session or outside workout. Loading shows `NsSkeletonCard`s. Cards are 10 apart and section headings have 24 above. "Workouts from other apps go back 90 days. They are read from <Apple Health or Health Connect> and never saved." sits under the All time list.
- **Health composition (card refresh stage 4):** top to bottom: header, the Energy card (header with bolt icon, info and chevron; an 88 dp `NsScoreRing` without its own centre number beside one large score, the change line, reasons and three input tiles), then the Sleep, Heart, Activity and Body cards, each with a metric icon, values in the metric colour, a small chart, its own info button and the muted chevron. Loading shows `NsSkeletonCard`s and a failed read an `InsightCard` ("Couldn't …", Try again). Cards are 10 apart. From 840 dp the Energy card is full width and the four cards sit in two columns. Energy is always mint: the band is a word, and Low is a warning `NsTag`.
- **Health detail pages (card refresh stage 4):** each panel has one headline (the first panel's is large, later ones medium) with its label line, 7 and 30 day range chips, the chart in the metric colour with the normal band at 0.12 alpha and the rolling average muted, measurements as `DetailStat`s in `DetailPairs` (label over a medium value) and `DetailRow` only for lists that are not measurements ("Since you woke", "Why you started at", "What made the score"). Missing is a muted "—" with no chart. Detail pages keep the centred loading spinner.
- **Health rulings (stage 4):** (1) one large value per detail page; (3) facts are `DetailStat`s, non-measurement lists stay `DetailRow`s; (5) awake in sleep stages is the muted grey, deep, core and REM keep their sleep shades; (6) dates in Health keep `formatHealthDate` ("24 Nov") until a later sweep to `formatDayLabel`; (8) the metric info sheet, `health_export_row.dart`, `WorkoutRowCard` rows and `HealthConnectCard` were left to stage 5 (done there), and `NsHeroFrame` had no feature use left (removed in stage 5).
- **Logger and live sessions (card refresh stage 5):** logger cards are borderless; the exercise name is `titleMedium` and set numbers, counts and dates stay ink. A set shows done (soft accent fill from `accentSoftColor`, ticked check) only from the committed set status, never from a tap. The rest bar is a filled card with no border or shadow: the clock is a medium value in the time colour with "Rest", "Rest paused" or "Rest done" under it. `AddSetButton` (an outlined full-width button) is shared by the logger and the Apple Watch mirror. On the mirror the current set has no border: an `NsTag('On your watch')` (hidden from screen readers) sits above it and the label "Current set on your Apple Watch" is unchanged; Elapsed and Rest each read as one phrase. The live activity shows moving time (time colour) and distance (distance colour) at the large size, and elapsed, pace and average pace at the medium size; the finish sheet reads "GPS distance" with its value as one phrase. Narrow phones (under 360 dp) use an 8 dp page gutter and 8 dp card padding on the logger and the mirror so the set row fits at 2x text.
- **Stage 5 rulings:** (1) Start is a round copper button on Next, a round outlined button on the other cards, and absent while a workout is open; (2) Today and Train share the state cards, the recovery action is "Try again", and the no-program card on Train has no Quick workout; (3) the routine card keeps a visible ⋯ as well as the long press and the screen-reader actions (hidden-only actions are not discoverable); (4) the rest bar is a borderless filled card with a medium time-coloured clock; (5) the mirror marks the current set with a tag, not a border; (6) live activity: moving time and distance large, elapsed, pace and average pace medium; (7) "Couldn't" replaces "Could not" and a bare "Retry" becomes "Try again" in user-visible text, with named retries (Retry restore, Retry this device, Reload latest) kept; the route map files are exempt; (8) `NsHeroFrame`, `NsHeroAction`, `NsStartCard`, `nsStartButtonStyle`, the `StatTile` tap, icon and info arguments and `TodayTile.icon` and `usual` were removed (`NsSwitchRow` stays because `design_kit_guard_test.dart` names it the only switch); (9) program, ready-made workout and exercise detail names are `Semantics(header: true, child: SectionHeading(name))`; (10) `ThemeData.strongSpan` (w700) for inline bold, `cautionColor` for warm-up and watch notices and `accentSoftColor` for the done set fill; (11) the icon family guard bans `_rounded`, `_sharp`, `favorite_outline`, bare `Icons.sync` and bare `Icons.bolt`, while filled state glyphs (a done `check_circle`, a favourite `star`, the selected nav item) stay; (12) `WorkoutRowCard` became `NsSessionRow`, and the metric info sheet, export row, `HealthConnectCard` and log weight sheet only changed titles, weights and emphasis spans.
- **Stage 5 guards:** `test/error_wording_guard_test.dart` (no user-visible "could not" or bare "Retry"), `test/design/icon_family_guard_test.dart` (outlined icons only), the muted-colour test in `test/design/literal_colour_guard_test.dart` (read muted only through `theme.mutedColor`) and the font-weight test in `test/design/literal_type_guard_test.dart` (no `fontWeight:` in `lib/features`). The error wording and weight guards exempt `activity_route_map.dart` and `route_map_tiles.dart` (owned by the route map work, which still has a "Could not" string and a w800 weight); the muted-colour guard exempts the same two files.
- **Stage 6 rulings (watches):** (1) the energy band word is Good, Fair or Low from the wire band, Low is a warning tag, an unknown band shows no word, and the word is hidden from screen readers; (2) one `Palette.band` on both watches gives the band word's colour and the duplicated Apple Watch band switch is deleted, since the ring is always mint; (3) one title style, ink semibold, for Train, Rest, Done, End workout? and detail titles; (4) the Next tag is the phone `NsTag` look (accent-soft fill, copper text) and is hidden from screen readers; (5) the summary heart rate is labelled "Average heart rate" with the unit "bpm", spoken "Average heart rate N beats per minute", and Time takes the time colour; (6) the rest ring and countdown, the set and follower clocks and the Overview Time take the time colour, and live heart rate stays in the heart token `#FF6B6B`; (7) chart bars and lines use the metric colour, with bars that are not today at 0.25 alpha; (8) sleep stages use the phone's dark stage colours (deep `#5B48A8`, core `#8E7AE0`, REM `#C1A9FF`, awake `#B5AA9F`, warmed in the copper palette) and the sleep score caption takes the sleep colour; (9) cards stay at radius 12, inner boxes are 10 and buttons stay pills; (10) the copper fill is only for Log set, Start, Save workout and summary Done; (11) `SetPage.clock` and `formatClock` moved to `WatchLook.clock` with unchanged output.
- **Body map labels (ruling):** the Front and Back labels on the muscle recovery map are secondary labels (13, w500, muted: `labelMedium`), not tags (12). They stay as they are.
