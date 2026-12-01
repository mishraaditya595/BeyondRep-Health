# Card refresh stage 5 (Train, programs, library, logger, live activity, watch mirror, account) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Bring the rest of the phone app onto the card refresh. Train gets two small shortcut cards, a program `SectionHeading` with ⋯, and routine cards built on `NsActionCard`. Today and Train share one set of unfinished, recovery-error, load-error, no-program and empty-program cards with the same words. The program, ready-made, library and detail pages, the logger and rest bar, the live activity, the watch mirror, Account and conflict review use the same cards, titles, rows and number style. Guard tests pin font weights, "Couldn't" wording, the icon family and one muted colour. Kit widgets that nothing uses any more are removed.

**Architecture:** Kit changes go first (Task 1). The shared state cards (Task 2) come before Train (Task 3), which deletes `NsStartCard`. Each later task owns one surface and its tests. Task 9 adds the guards and sweeps whatever is left, including the Health items that stage 4 deferred. Task 10 does the layout pass and the docs. This is presentation only: no provider, storage, sync, outbox, health, permission or contract change.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router. Kit after stages 1-4: `NsMetric`/`metricColor`, `NsMetricValue`/`NsMetricSize`, `NsCardTitle`, `NsCardChevron`, `NsActionCard`/`NsActionCardButton`, `NsFact`/`NsFactGrid`, `NsSessionRow`, `NsSkeletonCard`, `StatTile.trendTone`, `NsBarChart`, `NsLineChart(color)`, `NsScoreRing(showValue)`, `NsTrendLabel`, `InsightCard`, `NsTag`, `NsListCard`, `NsListRow`, `SectionHeading`, `NsBackButton`, `NsResponsiveGrid`, `NsSplitColumns`, `navClearedBottomPadding`; `lib/core/formats.dart`; `paceParts` in `lib/features/progress/finished_workout_format.dart`.

**Spec:** `docs/superpowers/specs/2026-12-01-visual-refresh-design.md` (sections "The visual language", "Same situation, same look", "Smaller fixes", "Screens > Train, programs and the logger", "Screens > Account and sync", "Stages", "Accessibility", "Left to the builder").

## Global Constraints

- Builds on stage 4 (`visual-refresh-stage-4` at `9b23ebf`). One PR. Kit only. Features never use raw `TextField`, `AlertDialog`, `showDialog`, `showModalBottomSheet`, `SnackBar` or `ChoiceChip`/`FilterChip`. If a widget is missing, extend the kit first.
- `lib/features` has no literal colours, font sizes or letter spacing (existing guards). After Task 9 it also has no `fontWeight:`. Remove every `fontWeight` override on the titles and values you touch.
- No user-visible "plan", "readiness" or weekday-program wording (the wording guards). Fix the code, not the guard.
- **Presentation only.** No change to providers, ObjectBox entities or repositories, the sync outbox, durable write paths, health reads or writes, permissions or `contracts/`. Do not touch `activity_route_map.dart`, `route_map_tiles.dart`, `prototypes/`, `apps/watch_os/` or `apps/wear_os/`.
- **The logger keeps saved-only-after-commit exactly.** A set shows done, filled or ticked only from the committed `WorkoutSetRecord.status`. `_perform`, `saveSet`, `confirmDismiss` and `NsCheckButton.onPressed` wiring are unchanged.
- **Never show missing as zero.** A missing value is `NsMetricValue(null)`: a muted "—" with no unit and no metric colour.
- Cards are filled with no border: radius 22, padding 16, a gap of 10 between cards and grid tiles. Inner tiles have radius 14. Card and sheet titles are `titleMedium` (17 w700). Section headings are `SectionHeading` (20 w800). Labels above numbers are `labelMedium` muted.
- **Numbers.** Use `NsMetricValue` with value and unit apart. Workout time, rest and elapsed take time. Distance, pace and speed take distance. Volume and sets take training. Set numbers, counts and dates stay ink. Values are tabular.
- **States.** Errors use `InsightCard`, one sentence starting "Couldn't …", with the action "Try again". Named retries keep their words ("Retry restore", "Retry this device", "Retry local data removal", "Reload latest"). Tab pages never show a strip or padded spinner while loading. Full-page pushes keep a centred spinner. An empty state is a card with one sentence and its one action, if there is one.
- Read muted colour only with `theme.mutedColor`. Use outlined Material icons. Sub-pages use `NsBackButton`.
- Every task runs `dart format --output=none --set-exit-if-changed lib test` and `flutter analyze` clean, then the touched tests plus `test/design/` and the guards. Check light and dark, 2x text at 320 dp, and two columns from 840 dp.
- Commits end with the session trailer lines given in the dispatch.

### Rulings (spec gaps, proposed)

1. **Routine Start:** a round lime Start on Next, a round outlined Start on the other cards, and no Start on any card while a workout is open (spec: "none while a workout is open"; before this stage they were outlined). Resume is then the one filled button.
2. **Same cards on Today and Train:** the recovery error's action is "Try again" on both. It invalidates `activeWorkoutProvider`; Today used to say "Open Train". The unfinished card's tag is "Paused" when paused, otherwise "Unfinished". Train's no-program card leaves out the Quick workout button because Train shows a Quick workout card above it.
3. **Long-press menu:** the routine card's ⋯ becomes a long press with Edit and Remove from program. Screen readers get the same actions as custom semantics actions. The workout page keeps its own Remove workout.
4. **Rest bar:** a filled card with no border and no shadow. The clock is a medium value in the time colour, with "Rest", "Rest paused" or "Rest done" under it.
5. **Watch mirror current set:** the lime border goes. An `NsTag('On your watch')` sits above that row, and the "Current set on your Apple Watch" label stays.
6. **Live activity:** moving time (time) and distance (distance) are large, as the spec says ("large size"). Elapsed (time), pace and average pace (distance) are medium.
7. **Wording:** "Couldn't"/"couldn't" replaces "Could not"/"could not" in every user-visible string, including the account controller messages (string literals only). A bare "Retry" becomes "Try again". `activity_route_map.dart` is exempt because the route map thread owns it, and the PR reports it.
8. **Kit removal:** delete `NsHeroFrame`/`NsHeroAction` (spec "Left to the builder"), `NsStartCard`/`nsStartButtonStyle`, `StatTile.onTap/icon/iconColor/onInfo/infoLabel/minHeight` and `TodayTile.icon/usual`. `NsSwitchRow` stays because `design_kit_guard_test.dart` names it as the only switch.
9. **Detail page names** (program, ready-made workout, exercise) are `Semantics(header: true, child: SectionHeading(name))`, as on exercise detail today.
10. **Emphasis and fills come from the theme:** `ThemeData.strongSpan` (w700) for inline bold spans, `ThemeData.cautionColor` for warm-up and watch notices, and `ThemeData.accentSoftColor` for the done set fill. They keep today's values.
11. **Icon family:** the guard bans `_rounded`, `_sharp`, `favorite_outline`, bare `Icons.sync` and bare `Icons.bolt`. Filled glyphs that mark a state (a done `check_circle`, a favourite `star`, the selected nav item) stay.
12. **Health items deferred by stage 4:** `WorkoutRowCard` becomes `NsSessionRow`. The metric info sheet, the export row, `HealthConnectCard` and the log weight sheet only change their titles, weights and emphasis spans.

## Review Focus

1. Saved-only-after-commit: if a set save fails or is refused, the row stays unfilled and unticked, and the badge keeps its number. Only a committed record turns it done (Task 5).
2. A workout open on Train: no routine card shows a Start, Resume is the one `FilledButton`, and long-press still offers Remove from program (Task 3).
3. Live values before the first GPS fix: distance, pace and average pace show a muted "—", never "0.00 km" and never in the distance colour (Task 6).
4. Account errors after the "Couldn't" rewording: `account_sync_page.dart` still finds the words "deletion" and "session expired" in `auth.error`, so the deletion block still shows the error (Task 8).
5. 2x text at 320 dp: a routine card with a long name, the Next tag and a primary; the stacked shortcut cards; the program heading with ⋯; and the logger set row with a warm-up badge all fit without overflow (Tasks 3, 5 and 10).

---

### Task 1: Kit: action card options, shortcut card, heading trailing, list row leading, theme getters, sheet titles, removals

**Files:**
- Modify: `apps/mobile/lib/core/design/action_card.dart`, `section.dart`, `page_header.dart` (`NsListRow`), `inputs.dart` (`NsTextField`), `beyondrep_theme.dart` (extension), `dialogs.dart` (sheet titles), `stats.dart` (`StatTile`)
- Delete: `apps/mobile/lib/core/design/hero_frame.dart`, `apps/mobile/test/core/design/hero_frame_test.dart`; drop `NsHeroFrame` imports and `findsNothing` lines from `test/today/today_page_test.dart`, `test/today/today_program_card_test.dart`, `test/health/readiness_card_test.dart`
- Test: `apps/mobile/test/design/action_card_test.dart`, create `apps/mobile/test/design/shortcut_card_test.dart`, create `apps/mobile/test/design/section_heading_test.dart`, `apps/mobile/test/core/design/ns_list_row_test.dart`, `ns_text_field_test.dart`, `input_sheet_test.dart`, `action_sheet_test.dart`, `apps/mobile/test/stats_widgets_test.dart`

**Interfaces:**
- Produces:
  - `NsActionCardButton(label, onPressed, {icon, semanticsLabel, bool filled = true})`. With `filled: false` the round primary is an `OutlinedButton` circle (48 dp), and the full-width primary from 1.6x text is `OutlinedButton.icon`.
  - `NsActionCard({..., String? tapHint, List<NsAction<String>> moreActions = const [], ValueChanged<String>? onMore})`. A long press on the card opens `showNsActionSheet(title: title, actions: moreActions)`. Each action is also a `CustomSemanticsAction(label: action.label)`. `tapHint` is the body's semantics hint.
  - `NsShortcutCard({required IconData icon, required NsMetric metric, required String label, required VoidCallback onTap})` in `action_card.dart`: a `Card` with padding 16 and minimum height 64. It holds Row[ a 36 dp circle with the metric colour at 16% and a 20 dp icon in that colour, 12, Expanded `titleMedium` label ]. One button semantics node named `label`.
  - `SectionHeading(title, {action, onAction, Widget? trailing})`: `trailing` sits at the row end, centred; it may not be combined with `action`.
  - `NsListRow({IconData? icon, Widget? leading, ...})`: one of `icon`/`leading` is required, and `leading` replaces the glyph box.
  - `NsTextField({..., bool tabular = false})` adds `FontFeature.tabularFigures()` to the input style.
  - On `ThemeData`: `Color get cautionColor` (`amberDark`/`amberLight`), `Color get accentSoftColor` (`forestSoftDark`/`forestSoftLight`), `TextStyle get strongSpan` (`TextStyle(fontWeight: FontWeight.w700)`).
  - `NsInputSheet` and `showNsActionSheet` titles are `titleMedium` with no override.
  - `StatTile({label, value, unit, metric, trend, trendLabel, trendTone, caption})`: the dead parameters are gone.

- [ ] **Step 1: Failing tests:**
  - `outlined primary is a round OutlinedButton`: an `NsActionCard` with `primary: NsActionCardButton('Start', f, filled: false)` finds one `OutlinedButton`, no `FilledButton`, and a size of 48x48. At 1.6x text it is an `OutlinedButton.icon` across the full width.
  - `long press opens the more sheet and screen readers get the actions`: long-press the title, and the sheet shows 'Edit' and 'Remove from program'. Tapping 'Edit' calls `onMore('edit')`. `tester.getSemantics(...)` has the custom action 'Remove from program'.
  - `shortcut card`: the icon colour equals `metricColor(distance)`, the label style is `titleMedium`, the height is at least 64, there is one button node named 'Start activity', and a tap calls `onTap`. There is no overflow at 2x and 160 dp width.
  - `heading trailing sits at the end`: `SectionHeading('PPL', trailing: NsMoreButton(...))`. The more button's right edge is at least the heading's right edge minus 1. The title style is `titleLarge`.
  - `leading replaces the glyph box`: `NsListRow(leading: Text('1'), ...)` shows no `Icon`.
  - `tabular field`: `NsTextField(tabular: true)` gives an `EditableText.style.fontFeatures` that contains tabular figures.
  - Input and action sheet titles: `fontSize == 17` and `fontWeight == FontWeight.w700`.
  - `theme getters`: in dark, `cautionColor == BeyondRepPalette.amberDark` and `accentSoftColor == forestSoftDark`; in light, the light values.
  - In `stats_widgets_test.dart`, delete the tests for `onTap` and `minHeight`. The trend and metric tests still pass.
- [ ] **Step 2:** Run the files above; expect FAIL.
- [ ] **Step 3:** Implement. Delete `hero_frame.dart` and its test. Remove the dead `StatTile` fields.
- [ ] **Step 4:** Run `test/design/ test/core/ test/today/ test/health/ test/stats_widgets_test.dart`; expect PASS.
- [ ] **Step 5:** Update the DESIGN_SYSTEM.md kit rows (`NsActionCard` options, `NsShortcutCard`, `SectionHeading.trailing`, `NsListRow.leading`, `NsTextField.tabular`, the theme getters; remove the `NsHeroFrame` row; shorten the `StatTile` row). Commit.

---

### Task 2: Shared workout-state cards for Today and Train

**Files:**
- Create: `apps/mobile/lib/features/train/workout_state_cards.dart`
- Modify: `apps/mobile/lib/features/today/today_page.dart`, `apps/mobile/lib/features/today/today_program_card.dart` (empty branch)
- Test: create `apps/mobile/test/train/workout_state_cards_test.dart`; `apps/mobile/test/today/today_page_test.dart`, `today_program_card_test.dart`

**Interfaces:**
- Consumes: `NsActionCard`, `InsightCard`.
- Produces:
  - `UnfinishedWorkoutCard({required WorkoutSessionRecord session, required VoidCallback onResume})` is today's Today card. Its icon is `directions_run` for an activity and `fitness_center` otherwise. The tag is "Paused" when `session.status == WorkoutStatus.paused`, otherwise "Unfinished". The subtitle is the same text as now, and the primary is `Resume` with `play_arrow`. Tapping it calls `onResume`.
  - `WorkoutRecoveryErrorCard({required VoidCallback onRetry})` is an `InsightCard(icon: Icons.warning_amber_outlined, text: "Couldn't recover your unfinished workout. No local data was deleted.", actionLabel: 'Try again')`.
  - `ProgramLoadErrorCard({required VoidCallback onRetry})` reads "Couldn't load your program. Your local workouts were not changed." with 'Try again'.
  - `NoProgramCard({required VoidCallback onPick, required VoidCallback onBuild, VoidCallback? onQuick})` is today's Today card. The Quick workout secondary appears only with `onQuick`.
  - `EmptyProgramCard({required String programName, required VoidCallback onAdd})` is today's empty `TodayProgramHero` branch.
  - Today uses all five. Its recovery `onRetry` is `ref.invalidate(activeWorkoutProvider)` (ruling 2).

- [ ] **Step 1: Failing tests** (`workout_state_cards_test.dart`):
  - `unfinished card tags Paused or Unfinished`: a paused session shows `NsTag` 'Paused'. A live one shows 'Unfinished'. Resume calls `onResume`.
  - `recovery and load errors say Couldn't with Try again`: each is an `InsightCard` whose text starts "Couldn't", and tapping 'Try again' calls `onRetry`.
  - `no-program card offers Quick workout only when given`: without `onQuick`, `find.text('Quick workout')` finds nothing. Both versions have 'Pick a program' and 'Build your own'.
  - In `today_page_test.dart`, change `Open Train` to `recovery failure retries in place`: tap 'Try again', and the active-workout provider builds again (a counting fake). `find.text('Open Train')` finds nothing.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement and switch Today over.
- [ ] **Step 4:** Run `test/today/ test/train/workout_state_cards_test.dart` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 3: Train page

**Files:**
- Modify: `apps/mobile/lib/features/train/train_page.dart`, `apps/mobile/lib/features/train/plan_fit_widgets.dart` (`BetterFitCard`)
- Delete: `apps/mobile/lib/core/design/start_card.dart`, `apps/mobile/test/design/ns_start_card_test.dart`
- Test: `apps/mobile/test/train/train_routine_list_test.dart`, `train_wide_layout_test.dart`, `train_header_text_scale_test.dart`, `train_plan_fit_test.dart`

**Interfaces:**
- Consumes: Task 1 (`NsShortcutCard`, `NsActionCard` options, `SectionHeading.trailing`) and Task 2 (all five cards).
- The order is: `PageHeader('Train')`, 16, then a Row of two `NsShortcutCard`s 10 apart ('Quick workout', `Icons.play_arrow`, training; 'Start activity', `Icons.directions_run`, distance), which stack at 1.3x text and keep the `train-top-actions` key. Then 10, `LiveWatchWorkoutCard`, then the unfinished card or the recovery error card (nothing while loading: the strip spinner goes), then the body.
- Program header: `SectionHeading(name, trailing: NsMoreButton(tooltip: 'Program options'))`, then the New program and Explore outlined buttons, unchanged.
- Routine card: `NsActionCard(icon: Icons.fitness_center, metric: training, tag: isNext ? 'Next' : null, title: name, subtitle: preview, semanticsLabel: '<Next, >name. preview', tapHint: 'Edit', onTap: edit, primary: resumeShown ? null : NsActionCardButton('Start', start, filled: card.isNext), moreActions: [Edit, Remove from program], onMore: <today's handler>)`. The grid is `NsResponsiveGrid(spacing: 10)`.
- `BetterFitCard`: `NsActionCard(icon: Icons.bolt_outlined, metric: training, tag: 'Better fit today', title: name, subtitle: reason, primary: NsActionCardButton('Start', onStart, filled: false))`.
- The load error, no program (no `onQuick`) and empty program states use Task 2. The `showNsMessage` texts become "Couldn't remove this workout." The `fontWeight` and `ListTile` uses go.

- [ ] **Step 1: Failing tests** (update `train_routine_list_test.dart`):
  - `Quick workout and Start activity are two equal shortcut cards`: there are two `NsShortcutCard`s with equal widths (±1), and no `OutlinedButton` named 'Quick workout'.
  - `only Next is lime and the page has exactly one FilledButton`: still passes. Non-Next cards each have one round `OutlinedButton`.
  - Replace `with a workout in progress no Start is lime` with `with a workout open no card has a Start`: `find.bySemanticsLabel(RegExp('^Start '))` finds nothing, 'Resume' is the only `FilledButton`, and long-pressing a card still lists 'Remove from program' (Review Focus 2).
  - `Remove from program asks, then the list shrinks`: the flow is now long press, then the sheet, then confirm.
  - `program heading is a SectionHeading with ⋯`: `find.widgetWithText(SectionHeading, 'PPL')` is found and so is `NsMoreButton` 'Program options'. The Edit program and Switch program navigation test passes.
  - `the load failure is the kit InsightCard with Try again` (in `train_header_text_scale_test.dart`): the text is now "Couldn't load your program. Your local workouts were not changed." `find.text('Could not load your program.')` finds nothing.
  - `recovery failure on Train says Couldn't and Try again`: no 'Retry recovery', and no `ListTile` on the page.
  - `2x text at 320 dp, long name, Next tag`: no overflow in light and dark (Review Focus 5). The existing 360, 390 and 840 dp tests pass with new finders.
  - `train_plan_fit_test.dart`: the better-fit card is an `NsActionCard` with the tag 'Better fit today' and an outlined Start.
- [ ] **Step 2:** Run `test/train/train_*`; expect FAIL.
- [ ] **Step 3:** Implement. Delete `start_card.dart` and its test.
- [ ] **Step 4:** Run `test/train/ test/today/ test/design/` and the guards. `grep -rn "NsStartCard\|nsStartButtonStyle" lib test` finds nothing. Expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 4: Programs, ready-made workouts, exercise library and detail pages

**Files:**
- Modify: `apps/mobile/lib/features/train/programs_page.dart`, `program_detail_page.dart`, `program_edit_page.dart` (`_workoutRow`), `workout_templates_page.dart`, `template_detail_page.dart`, `workout_edit_page.dart` (exercise row), `exercise_catalog_page.dart`, `exercise_detail_page.dart`, `exercise_picker_sheet.dart`
- Test: `apps/mobile/test/train/programs_pages_test.dart`, `program_edit_page_test.dart`, `workout_edit_page_test.dart`, `template_detail_page_test.dart`, `workout_templates_page_test.dart`, `exercise_catalog_page_test.dart`, `exercise_detail_page_test.dart`, `exercise_picker_sheet_test.dart`, `apps/mobile/test/design/nav_clearance_test.dart`

**Interfaces:**
- Consumes: `NsListRow(leading:)`, `ThemeData.strongSpan` (Task 1).
- Page names on program and template detail: `Semantics(header: true, child: SectionHeading(name))` (ruling 9).
- `program_edit_page` workout row: `NsListRow(icon: Icons.fitness_center, title: name, subtitle: routineCountLabel(n), trailing: Row[ if next NsTag('Next'), Icon(Icons.chevron_right) ], onTap:)` inside the existing reorder `Semantics`.
- `workout_edit_page` exercise row: `NsListRow(leading: <position circle with labelSmall ink, no weight>, title:, subtitle: rowTargetsLabel(row), onTap:)`.
- The catalogue "unavailable" retry is `TextButton('Try again')`. Library and exercise detail load errors: `InsightCard(text: "Couldn't load exercises." / "Couldn't load this exercise.", actionLabel: 'Try again', onAction: invalidate trainLibraryProvider)`. Empty results are a `Card` with padding 16 and the same sentence. Picker sheet 'Retry' becomes 'Try again'. Every `showNsMessage` "Could not" becomes "Couldn't".
- Library row custom actions: `NsMoreButton(tooltip: 'Exercise actions for <name>')` with `showNsActionSheet` (Edit, Archive), in place of the `PopupMenuButton`.
- Muscle list labels on exercise detail are `labelMedium` muted. Program detail exercise names are `titleSmall`. The 'How to use this program' span is `theme.strongSpan`.

- [ ] **Step 1: Failing tests:**
  - `programs_pages_test`: the program and template detail names are `SectionHeading`s. `find.byType(ListTile)` finds nothing on the program builder. The Next tag is still on the Next row, and Move up/Move down semantics actions are still there.
  - `workout_edit_page_test`: the exercise rows are `NsListRow`s with the position number, and tapping a row opens its targets sheet.
  - `exercise_catalog_page_test`: `a library load failure is an InsightCard with Try again`, `no results is a card`, and `custom exercise actions open the kit sheet` (no `PopupMenuButton`).
  - `exercise_detail_page_test`: the load error text is "Couldn't load this exercise." with 'Try again', and Try again re-reads.
  - `nav_clearance_test`: add `the library add button sits above the floating nav`: pump `/train/exercises` in `AdaptiveShell` at 390x844. The FAB rect's bottom is at most the `FloatingNavBar` top, and the gap is under 60 dp. Then scroll to the end: the last row's bottom is at most the FAB top.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/train/ test/design/` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 5: Logger and rest bar

**Files:**
- Modify: `apps/mobile/lib/features/train/active_workout_page.dart` (error and empty states, `_ExerciseCard`, `SetEditorTile` look, new public `AddSetButton`), `apps/mobile/lib/features/train/rest_bar.dart`
- Test: `apps/mobile/test/train/rest_bar_test.dart`, `active_workout_widget_test.dart`, `active_workout_layout_test.dart`, `set_editor_safety_widget_test.dart` (unchanged, must pass)

**Interfaces:**
- Consumes: `NsTextField(tabular:)`, `cautionColor`, `accentSoftColor` (Task 1).
- Produces: `AddSetButton({required VoidCallback? onPressed})` is a full-width `OutlinedButton.icon(icon: Icons.add, label: 'Add set')` with minimum height 48. Task 7 uses it.
- Exercise card: the name is `titleMedium` (no override), the equipment is `bodySmall` muted, and the column heads are `labelMedium` muted. The card padding stays 16 (8 below 360 dp, as today).
- Set row: the done fill is `accentSoftColor`, keyed on the committed status as today. The badge has radius 14, and its number is `titleMedium` ink, in `cautionColor` for a warm-up and muted with a strike for skipped. The weight, reps and seconds fields use `tabular: true`. The previous column is `bodySmall` muted.
- Page states: recovery failure is a centred `InsightCard("Couldn't recover your workout. No local data was deleted.", 'Try again')`. No unfinished workout is a `Card` saying "No unfinished workout." with a `TextButton('Return to Train')`. The `_error` banner is an `InsightCard` with the same text ("Could not" becomes "Couldn't") and 'Reload latest'. Loading keeps the centred spinner.
- Rest bar (ruling 4): `Material(color: surface, borderRadius: 22, elevation: 0)` with no side and no shadow, padding `16,8,8,8`. The clock is `NsMetricValue(clock, metric: time, size: medium)` under the existing outer `Semantics` (labels unchanged), and the state line is `bodySmall` muted.

- [ ] **Step 1: Failing tests:**
  - `rest_bar_test`: `rest is a borderless card with the clock in the time colour`. The `Material.shape` side is `BorderSide.none`, elevation is 0, and the '1:24' span colour equals `metricColor(time)` in light and dark with fontSize 24. `reads as one node "Rest 1:24"` still passes.
  - `active_workout_widget_test`: `Add set is the kit AddSetButton (outlined)`, with one `AddSetButton` per exercise containing an `OutlinedButton`. `a warm-up badge uses the caution colour`. `weight and reps are tabular`. `a recovery failure is an InsightCard with Try again`, and Try again rebuilds the provider.
  - `a refused save leaves the row unfilled and unticked` (Review Focus 1): make the fake engine throw on `saveSet`, tap the check, and the row's `BoxDecoration.color` is null, `NsCheckButton.checked` is false, and the error text is shown.
  - `set_editor_safety_widget_test.dart` and `timed_set_logging_test.dart` stay unchanged and pass.
  - `active_workout_layout_test`: `320 dp at 2x with a warm-up row has no overflow` in light and dark (Review Focus 5).
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement. Do not change `_perform`, `_record`, `_removeSet`, `confirmDismiss` or the provider calls.
- [ ] **Step 4:** Run `test/train/` and the guards. `git diff 9b23ebf -- apps/mobile/lib/features/train/active_workout_state.dart` is empty. Expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 6: Live activity

**Files:**
- Modify: `apps/mobile/lib/features/train/activity_session_body.dart`
- Test: `apps/mobile/test/train/activity_session_widget_test.dart`

**Interfaces:**
- Consumes: `paceParts(String?)` from `progress/finished_workout_format.dart`, `formatDistanceValue`, `formatElapsedClock`.
- Body (ruling 6): each stat is `MergeSemantics(Column[ label labelMedium muted, 2, NsMetricValue ])`, with the label above the value.
  - Moving time: `NsMetricValue(formatElapsedClock(moving), metric: time, size: large)`. Keep the key `activity-moving-clock` on it and the `FittedBox`.
  - Elapsed: medium, time, key `activity-elapsed-clock`.
  - Outdoor distance: `NsMetricValue(meters == null ? null : formatDistanceValue(meters), unit: 'km', metric: distance, size: large)`.
  - Pace and average pace: `paceParts(...)` split into value and unit, medium, distance. A null shows "—".
- Save sheet: the title is `titleMedium`. The GPS line is Row[ 'GPS distance' `labelMedium` muted, 6, `NsMetricValue(value, unit: 'km', metric: distance, size: small)` ] or the existing 'No GPS distance'.
- The `widget.error` card is an `InsightCard` with the same text and 'Reload latest'. `muted` comes from `theme.mutedColor`.

- [ ] **Step 1: Failing tests:**
  - `moving time and distance are large in their colours`: the moving clock's first span has fontSize 34 and the time colour. Distance '5.20' has 34 and the distance colour with the unit 'km'. Elapsed has 24 and the time colour.
  - `distance shows a dash before the first fix, never 0.00 km`: also, the dash is in `mutedColor` and there is no 'km' span. The pace and average pace dashes are muted too (Review Focus 3).
  - `cycle shows speed`: '18.4' with the unit 'km/h' in the distance colour.
  - `moving time reads as one phrase with its label`: `find.bySemanticsLabel(RegExp('Moving time'))` is one node.
  - `the sheet says when there is no GPS distance` and the cap and replace tests pass with split finders.
  - `outdoor screen at 200% text, dark mode and 860 dp width` and `indoor screen is unchanged` pass. Add 320 dp at 2x in light.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/train/` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 7: Watch mirror on the phone

**Files:**
- Modify: `apps/mobile/lib/features/watch/widgets/watch_workout_mirror_page.dart`
- Test: `apps/mobile/test/watch/watch_workout_mirror_page_test.dart`

**Interfaces:**
- Consumes: `AddSetButton` (Task 5), `SetEditorTile` (unchanged API).
- Header: the name is `titleLarge`, and the tags are unchanged. Then Row[ 'Elapsed' `labelMedium` muted, 6, `NsMetricValue(_clock(elapsed), metric: time, size: small)` ].
- Exercise card: the same card as the logger (padding 16, name `titleMedium`, `NsTag('$done/$n')`), then `AddSetButton(onPressed: enabled ? onAddSet : null)`. The tonal button goes.
- `_SetRow` (ruling 5): a Column[ `NsTag('On your watch')`, 4, child ] inside the existing `Semantics(label: 'Current set on your Apple Watch')`. The key `live-current-set` moves to the Column. There is no border.
- `_Rest` card: Row[ 'Rest' `labelMedium` muted, 6, `NsMetricValue(clock, metric: time, size: medium)` ] or 'No rest running' `bodyMedium` muted, then the same buttons.
- `_CommandNote` failed: 'Retry' becomes 'Try again'. `_Empty` is a `Card` with the sentence and 'Return to Train'.
- No change to `_save`, `_live.*` calls or `liveWatchWorkoutProvider` use.

- [ ] **Step 1: Failing tests:**
  - `Add set matches the phone logger`: one `AddSetButton` per exercise, no `FilledButton.tonalIcon` (`find.byWidgetPredicate` on the `FilledButton` style), and a tap sends `addSet` once.
  - `the current set is tagged, not bordered`: `find.text('On your watch')` is found once. The `live-current-set` widget has no `BoxDecoration.border`. `find.bySemanticsLabel(RegExp('Current set on your Apple Watch'))` is found.
  - `rest and elapsed use the time colour`: in light and dark.
  - `a failed command offers Try again`.
  - The existing tests (logging shows Saving, out of reach, discard, finish, rest seconds, tablet two columns, 200 percent text) pass.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run `test/watch/ test/train/` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 8: Account and sync review

**Files:**
- Modify: `apps/mobile/lib/features/account/account_sync_page.dart`, `account_gate.dart`, `account_sign_in_page.dart`, `account_auth_controller.dart` (string literals only), `privacy_policy_link.dart`, `apps/mobile/lib/features/watch/widgets/watch_account_section.dart`, `apps/mobile/lib/features/sync/workout_conflict_review_page.dart`, `workout_review_choices.dart` (string literals only)
- Test: `apps/mobile/test/account/account_sync_page_test.dart`, `account_deletion_ui_test.dart`, `account_auth_controller_test.dart`, `apps/mobile/test/sync/workout_review_choices_test.dart`; create `apps/mobile/test/sync/workout_conflict_review_page_test.dart`

**Interfaces:**
- Account: `AppBar(automaticallyImplyLeading: false, leading: NsBackButton(onPressed: <today's pop-or-go-/today>), title: 'Account')`. "Backup and privacy", "Workout backup status" and "Your data", and the watch section's platform name, become `SectionHeading`s with 24 above each after the first. The cloud card title stays `titleMedium`. `Icons.sync` becomes `Icons.sync_outlined`. The program restore 'Retry' becomes 'Try again'. "Could not check program backup." and "could not be backed up" become "Couldn't …".
- Conflict review: `AppBar(automaticallyImplyLeading: false, leading: const NsBackButton(), title: 'Sync conflicts')`. The paused card title "Cloud restore paused" is `titleMedium`. Candidate cards use padding 16. The empty card has padding 16 and the same sentence.
- Account gate: `Icons.storage_rounded` becomes `Icons.storage_outlined`, and 'Retry' becomes 'Try again'. Sign-in heading: `titleLarge` with no override.
- Controller and review choices: replace every "Could not" with "Couldn't" and leave the rest of each message. The messages that `account_sync_page.dart` matches must still contain "deletion" and "session expired" (Review Focus 4). Only quoted text changes in these two files.
- Watch section notice colour: `theme.cautionColor`.

- [ ] **Step 1: Failing tests:**
  - `Account uses the kit back button and section headings`: one `NsBackButton`, no plain `BackButton` outside it, and the three `SectionHeading`s. Tapping back with nothing to pop goes to `/today`.
  - `a failed deletion code still shows under the deletion block`: the fake controller error is "Couldn't send deletion code. Check your connection and retry." and it shows in the deletion section.
  - `account_auth_controller_test`: the expected strings move to "Couldn't …".
  - `workout_conflict_review_page_test`: `NsBackButton` is in the app bar, 'Cloud restore paused' has `titleMedium` with no `FontWeight.bold`, and the empty card text is shown.
  - `workout_review_choices_test`: "Couldn't verify the cloud workout. …".
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3:** Implement. `git diff -U0 9b23ebf -- lib/features/account/account_auth_controller.dart lib/features/sync/workout_review_choices.dart` shows only changed string literals.
- [ ] **Step 4:** Run `test/account/ test/sync/ test/watch/` and the guards; expect PASS.
- [ ] **Step 5:** Commit.

---

### Task 9: Guards and the remaining sweep

**Files:**
- Modify: `apps/mobile/test/design/literal_type_guard_test.dart` (add the weight test), `apps/mobile/test/design/literal_colour_guard_test.dart` (add the muted and palette test)
- Create: `apps/mobile/test/error_wording_guard_test.dart`, `apps/mobile/test/design/icon_family_guard_test.dart`
- Modify (whatever the guards still find): sheets in `lib/features/train/` (`exercise_sheet`, `workout_source_sheet`, `swap_exercise_sheet`, `catalog_filter_sheet`, `finish_reflection_fields`, `start_activity`, `outdoor_location_flow`, `exercise_picker_sheet`), `lib/features/health/widgets/` (`metric_info_sheet`, `health_export_row`, `health_connect_card`, `log_weight_sheet`, `outside_workout_ui`, `today_health_tiles`, `training_insight_line`), `lib/features/health/health_page.dart`, `lib/features/health/detail/activity_detail_page.dart`, `lib/features/watch/widgets/watch_status_banner.dart`, `watch_install_steps_sheet.dart`, `lib/features/progress/edit_reflection_sheet.dart`, `workout_history_detail_page.dart`, `lib/features/programs/presentation/start_program_workout.dart`, `lib/features/train/quick_workout.dart`, `program_edit_support.dart`, `lib/features/today/today_page.dart`
- Test: `apps/mobile/test/health/detail_pages_test.dart`, `metric_info_sheet_test.dart`, `health_export_row_test.dart`, `apps/mobile/test/today/today_health_tiles_test.dart`, plus each touched file's tests

**Interfaces:**
- Guards (each lists `file:line` hits; the exempt files are `lib/features/progress/activity_route_map.dart` and `route_map_tiles.dart`):
  - `features set no font weight`: `\bfontWeight:` in `lib/features`.
  - `features read muted one way`: `BeyondRepColors>\(\)|onSurfaceVariant|BeyondRepPalette\.` in `lib/features`.
  - `user-visible text says Couldn't`: string literals in `lib/` (the `readinessHits` approach: skip comments and imports, strip `${…}`) that match `\bcould not\b` (case-insensitive) or equal `Retry`. It has a self-test that `"Text('Could not save')"` hits and `"'Couldn\\'t save'"` does not.
  - `outlined icons only`: `Icons\.\w+_(rounded|sharp)\b|Icons\.(favorite_outline|sync|bolt)\b` in `lib/features` and `lib/app`.
- Sweep: sheet titles become `titleMedium` (the `titleLarge` w800 overrides go). Inline bold spans use `theme.strongSpan`. `labelLarge`/`labelSmall` w800 labels become `labelMedium` muted. `outside_workout_ui.dart` icons become their `_outlined` variants (`hiking_outlined`, `directions_bike_outlined`, `pool_outlined`, `rowing_outlined`, `self_improvement_outlined`, `sports_gymnastics_outlined`). `today_health_tiles.dart` uses `favorite_border`. `Icons.lock_open` becomes `lock_open_outlined`, and `warning_amber_rounded` becomes `warning_amber_outlined`.
- `TodayTile` loses `icon` and `usual` (ruling 8), along with their asserts in `today_health_tiles_test.dart`. `dailyAverageFrom` stays where it has other callers.
- Activity detail workouts: `WorkoutRowCard` becomes `NsSessionRow(icon:, metric: time, title:, value: '$minutes', unit: 'min', trailing: workoutDayLabel(..), subtitle: merged, tags: [if source 'From $source'], onTap:)`. Delete `WorkoutRowCard`. The row cap of 10, "See all in Progress" and "Reading your workouts…" are unchanged.

- [ ] **Step 1: Failing tests:** write the four guards and run them. They FAIL and list the remaining hits. Add `activity detail workouts are session rows` to `detail_pages_test.dart`: an `NsSessionRow` per workout, '48' with unit 'min' in the time colour, and 'From Strava' as a tag.
- [ ] **Step 2:** Fix every hit and convert the rows. Update the finders in the touched tests (for example `find.text('Retry')` becomes 'Try again').
- [ ] **Step 3:** Run `flutter test --no-pub`; expect PASS. The only guard exemptions are the two route map files, and the PR names them.
- [ ] **Step 4:** Commit.

---

### Task 10: Layout pass, docs and checks

**Files:**
- Modify: the Train, logger, mirror and account files (spacing only, if the tests below need it)
- Modify: `docs/DESIGN_SYSTEM.md`, `docs/RELEASE.md`, `docs/ROADMAP.md`
- Test: `apps/mobile/test/train/train_wide_layout_test.dart`, create `apps/mobile/test/train/stage5_narrow_text_test.dart`

**Interfaces:**
- DESIGN_SYSTEM.md:
  - Rewrite the "Routines" and "Train and Today anatomy" bullets for `NsShortcutCard`, the `SectionHeading` with ⋯, `NsActionCard` routine cards (round lime Start on Next, round outlined Start otherwise, none while a workout is open, long-press menu) and the shared state cards. Drop the "until card refresh stage 5" sentence and the `NsStartCard` row.
  - Line 67 becomes "font weights are guarded too".
  - Add a "Logger and live sessions (card refresh stage 5)" bullet: borderless cards, the rest card, `AddSetButton` on the logger and the mirror, the On your watch tag, and live activity sizes.
  - Record rulings 1-12, and list the four new guards.
- RELEASE.md: add a section "Card refresh stage 5 (Train, logger, live activity, watch mirror, account) device checks (none run)". Each row is "not run" for iOS and Android: light and dark; 2x text at 320 dp; tablet at 840 dp; Train with and without a program, with an empty program, and with a workout open; long-press Remove from program; log, edit and swipe-remove a set (saved only after it shows done); rest start, ±15 and skip; an outdoor walk before and after the first GPS fix; an Apple Watch workout mirrored, with Add set and the current set; Account back with nothing to pop; conflict review back. State "no deploy order: UI only".
- ROADMAP.md: add the paragraph "Card refresh, stage 5, Train, programs, library, logger, live activity, watch mirror and account (implemented in source, not released or device-verified, UI only)". It names what changed and the kit removals, and says that no provider, storage, sync, health, permission or contract changed. The stage 1 paragraph's pending list becomes stage 6 only. Never say released or deployed.

- [ ] **Step 1: Failing tests** (`stage5_narrow_text_test.dart`): whole-page 2x text at 320x640 with no overflow, in light and dark, for Train with a program, Train with no program, Train with a workout open, a program builder, the exercise library, exercise detail, the logger with a warm-up and a timed set plus the rest bar, the outdoor live activity and its save sheet, the watch mirror, Account and conflict review. Also `wide Train at 2x has two card columns without overflow` at 1200 dp. `wide Train puts workout cards side by side` still passes.
- [ ] **Step 2:** Run the tests and fix the layout until they PASS.
- [ ] **Step 3:** Run the full checks: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze` and `flutter test --no-pub`; then from the repository root `python3 -m unittest discover -s tool -p 'test_*.py'`. Confirm `git diff --stat 9b23ebf -- apps/mobile/lib/features/*/application apps/mobile/lib/features/*/data apps/mobile/lib/features/*/domain apps/mobile/lib/core/storage apps/mobile/lib/features/train/active_workout_state.dart apps/mobile/lib/features/progress/activity_route_map.dart apps/mobile/lib/features/progress/route_map_tiles.dart contracts prototypes apps/watch_os apps/wear_os supabase` is empty.
- [ ] **Step 4:** Update the docs and commit. The PR lists the device checks and the light, dark, tablet and 2x screenshots as not run unless they were taken. It states "no deploy order: UI only", names the guard exemptions for the route map files (including their "Could not" string and w800 weight), and says the spoken label changes (the routine card hint, the live stat labels).
