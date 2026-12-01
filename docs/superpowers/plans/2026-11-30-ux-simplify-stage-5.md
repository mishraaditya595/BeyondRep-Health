# UX simplify stage 5: Train as a routine list, three tabs

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (one implementer, strict superpowers:test-driven-development), then superpowers:requesting-code-review. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Train look like Hevy's Workout screen. The program's workouts become the page: one card each with its exercises and its own Start. Health moves off the tab bar and into Today, leaving three tabs: Today, Train and Progress.

**Architecture:** This is a UI-only stage. Train is rebuilt from a new kit card (`NsStartCard`) and a small provider that adds exercise names to the routine. Today swaps the full energy hero for a one-line summary and gets the no-program onboarding card. The shell drops the Health tab; `/health` and its detail routes stay as pushed pages.

Nothing changes in ObjectBox, sync, contracts, Supabase or the watch.

**Tech Stack:** Flutter 3.47.7 (`~/sdk/flutter/bin`), Riverpod, go_router.

**Spec:** `docs/superpowers/specs/2026-11-30-ux-simplify-design.md`, sections 1, 2 and 6. Read it with Adi's 2026-11-30 Train decision, recorded below.

## Global Constraints

**Train layout** (Adi, 2026-11-30, from Hevy screenshots)
- From top to bottom:
  - Quick workout and Start activity
  - a program header: the program name, a ⋯ menu, then **New program** and **Explore**
  - one card per routine workout
- Removed from Train: the date heading, the week strip, the "Start training" card, the "Your program" card, "Choose another workout" and "More ways to move".
- Lime is only on the **Next** card's Start (and the selected tab). Every other Start is a secondary button.

**Navigation and Health**
- Three bottom items: Today, Train, Progress. `/health/...` routes stay and are pushed from Today; on them the Today item is selected.
- The energy score shows in full only on the Health page. Today shows one line.

**Guard tests**
- Kit only (`design_kit_guard_test.dart`). New visual components go into `lib/core/design/` first and are listed in `docs/DESIGN_SYSTEM.md`.
- No user-visible "plan" (`plan_wording_guard_test.dart`).
- No all-caps words, eyebrows or engineering words (`calm_ui_guard_test.dart`). "Next" is sentence case.
- `routine_wording_guard_test.dart` and `energy_wording_guard_test.dart` (no "readiness") still pass.

**Layout support:** light and dark, 2× text, tablet at 840 dp or wider, reduced motion, safe areas.

**Repository rules**
- Synthetic test data only. This is a public repo: no keys, `.env`, `supabase.local.json` or hosted refs.
- Commit trailers come from the session; no model names in commits or PRs.

## Review Focus

1. **A program with one workout.** One card that is Next, with a lime Start. Its ⋯ "Remove from program" asks first, and after removal the empty state shows. Test in Task 3.
2. **Long names at 2× text.** Workout names and exercise lists wrap or ellipsize, and Start stays at least 48 dp tall and fully visible on a 360 dp phone. Tests in Tasks 1 and 3.
3. **A Health detail page opened from Today.** Back returns to Today. The bottom bar shows Today selected. A cold `go('/health/sleep')` falls back to `/health`, and back from `/health` goes to `/today`. Test in Task 5.
4. **A workout already in progress.** Train and Today show Resume first. A card's Start goes through `startProgramWorkoutFlow`, which already refuses a second workout. Test in Task 3.
5. **The routine changes while Train is open.** A builder save, a restore or a finished workout must move the Next tag and refresh the card list. Train watches `programRoutineProvider` and is invalidated by `invalidatePrograms`. Test in Task 3.

---

### Task 1: Kit `NsStartCard`

**Files:**
- Create: `apps/mobile/lib/core/design/start_card.dart`
- Test: `apps/mobile/test/design/ns_start_card_test.dart`
- Modify: `docs/DESIGN_SYSTEM.md` (catalog entry)

**Interfaces:**
- Produces `NsStartCard`:

```dart
NsStartCard({
  required String title,
  String? preview,          // one line of exercise names, max 2 lines, ellipsis
  String? tag,              // e.g. 'Next', shown as NsTag beside the title
  required bool primary,    // lime FilledButton when true, else OutlinedButton
  required String startLabel, // 'Start'
  required VoidCallback? onStart,
  List<NsAction<String>> moreActions = const [],
  ValueChanged<String>? onMore,
  VoidCallback? onTap,      // tapping the card body
})
```

- Layout and behaviour:
  - Card padding and radius come from the existing card style (match `NsListCard`).
  - The title uses body 17 semibold. The preview is secondary 13 muted, max 2 lines.
  - The full-width Start is at least 48 dp tall, with the same style as Train's current `_startButtonStyle` (move that style into the kit).
  - `NsMoreButton` sits at the top right when `moreActions` is not empty and opens `showNsActionSheet`.
  - The card's semantics label is `"<tag>, <title>"` when a tag is set, otherwise `<title>`.

- [ ] **Step 1: Write the failing tests.**
  - "primary uses a FilledButton, secondary an OutlinedButton"
  - "preview is capped at two lines"
  - "⋯ shows the actions and reports the chosen value"
  - "at 2× text on 360 dp the Start button is fully visible and ≥ 48 dp"
  - "semantics reads 'Next, Legs'"
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/design/ns_start_card_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement the widget and the DESIGN_SYSTEM.md entry.**
- [ ] **Step 4: Run the tests again.** The same command should PASS.
- [ ] **Step 5: Commit.** Message: `feat(design): NsStartCard for workouts with one Start`

### Task 2: Routine cards provider

**Files:**
- Create: `apps/mobile/lib/features/train/routine_cards.dart`
- Test: `apps/mobile/test/train/routine_cards_test.dart`

**Interfaces:**
- Consumes:
  - `programRoutineProvider` (`ProgramRoutineView{program, plans, nextPlanUuid}`)
  - `workoutLibraryRepositoryProvider.listExercises(includeArchived: true)`
- Produces:
  - `class RoutineCardData { final String planUuid; final String name; final String preview; final int exerciseCount; final bool isNext; }`
  - `final routineCardsProvider`: an autoDispose provider of `({TrainingProgramRecord program, List<RoutineCardData> cards})?`.
    - Cards come in routine order.
    - `preview` is the exercise names in position order, joined with `", "`. An unknown exercise is skipped.
    - The provider is null when there is no active program.
- Also produces `String routineCountLabel(int n)`, which gives `"1 exercise"` or `"<n> exercises"`.

- [ ] **Step 1: Write the failing tests.**
  - "cards follow routine order with exercise names"
  - "exactly one card isNext"
  - "empty routine gives no cards"
  - "no active program gives null"
  - "an archived exercise still shows its name"
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/train/routine_cards_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** The same command should PASS.
- [ ] **Step 5: Commit.** Message: `feat(train): routine cards with exercise previews`

### Task 3: Train as a routine list

**Files:**
- Modify: `apps/mobile/lib/features/train/train_page.dart`. Delete `_WeekStrip`, the date heading, `startSection`/`_programStart`/`_chooseWorkout`, `programSection` and the "More ways to move" cards.
- Test:
  - Rewrite `test/train/train_start_card_test.dart` as `test/train/train_routine_list_test.dart`.
  - Update `train_plan_fit_test.dart`, `train_wide_layout_test.dart`, `train_header_text_scale_test.dart`, `readiness_start_note_test.dart`, `active_workout_widget_test.dart`, `training_library_wide_test.dart`, `training_library_layout_test.dart` and `programs_pages_test.dart` (only the assertions about removed sections).

**Interfaces:**
- Consumes:
  - `NsStartCard` and `routineCardsProvider`
  - `startProgramWorkoutFlow(context, ref, programUuid:, planUuid:, onFailed:)`
  - `planFitProvider` and `BetterFitCard`
  - `programRepositoryProvider.removeWorkout(programUuid, planUuid)`, then `invalidatePrograms(ref)`
- The page, top to bottom, with this exact copy:
  1. `PageHeader('Train')`, then `_TopActions` (unchanged), then `LiveWatchWorkoutCard`, then the existing Resume / recovery card when a workout is open.
  2. **Program header:**
     - A row with the program name (title style) and `NsMoreButton` offering `Edit program` (→ `/train/programs/<uuid>/edit`) and `Switch program` (→ `/train/programs`).
     - Below it, two equal `OutlinedButton`s: `New program` (→ `/train/programs/new`) and `Explore`.
     - Explore opens `showNsActionSheet` titled `Explore` with `Ready-made programs` (→ `/train/programs`), `Workouts` (→ `/train/workouts`) and `Exercise library` (→ `/train/exercises`).
  3. `BetterFitCard` when `planFitProvider.suggestion` is not Next (behaviour unchanged).
  4. **One `NsStartCard` per routine workout:**
     - title: the workout name
     - preview: the exercise list
     - `tag: 'Next'` and `primary: true` only on Next
     - `startLabel: 'Start'`
     - ⋯ offers `Edit` (→ the builder) and `Remove from program`. Remove confirms with `showNsConfirm`: title `Remove <name>?`, body `It leaves <program>. Past workouts stay in your history.`, confirm `Remove`.
     - Tapping the body opens the builder.
  5. **Empty routine:** one card, `Add a workout to <program>`, with a primary `Add a workout` button (→ builder).
  6. **No program:** one card, `Start with a program`, with primary `Pick a program` (→ `/train/programs`) and secondary `Build your own` (→ `/train/programs/new`). There is no program header. Quick workout is already at the top.
- **Wide (≥ 840 dp):** cards in `NsResponsiveGrid(minItemWidth: 320)`. The header and top actions span the width.
- Removed copy: `Start training`, `Your training week`, `Your program`, `Choose another workout`, `More ways to move`.

- [ ] **Step 1: Write the failing tests** in `train_routine_list_test.dart`.
  - "cards in routine order with previews"
  - "only Next is lime and the page has exactly one FilledButton"
  - "Start on a non-Next card starts that workout"
  - "Remove from program asks, then the list shrinks"
  - "one workout: Remove leaves the empty-routine card"
  - "no program shows Pick a program and Build your own"
  - "Explore lists three destinations"
  - "Edit program and Switch program navigate"
  - "Resume shows above the program when a workout is open"
  - "Next moves after a finished workout": use `invalidatePrograms` and a completed session.
  - "removed sections are gone": no `Start training`, `Your training week`, `Choose another workout`, `More ways to move`.
  - "2× text at 360 dp: no overflow"
  - "840 dp: cards in a grid"
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/train/train_routine_list_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Then fix the listed older tests only where they assert removed sections.
- [ ] **Step 4: Run the tests again.** Run `flutter test test/train test/calm_ui_guard_test.dart test/plan_wording_guard_test.dart test/routine_wording_guard_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit.** Message: `feat(train): workouts as cards with their own Start`

### Task 4: Today with Next, one energy line and onboarding

**Files:**
- Modify:
  - `apps/mobile/lib/features/today/today_page.dart`
  - `today_program_card.dart`
  - `lib/features/health/widgets/today_health_row.dart`
- Test:
  - `test/today/today_page_test.dart`, `today_program_card_test.dart`, `today_health_row_test.dart`, `today_wide_layout_test.dart`
  - `test/accessibility/training_library_a11y_test.dart`

**Interfaces:**
- Consumes `routineCardsProvider`, `NsStartCard` and the existing health overview providers.
- **Next card:** `NsStartCard` with title `Next: <workout>`, preview `<program> · <n exercises>`, primary Start (through `startProgramWorkoutFlow`) and body tap → `/train`. It replaces `TodayProgramHero`. The empty-routine and load-failure states keep their current copy.
- **No program:** one card, `Start with a program`, with primary `Pick a program`, then secondary `Build your own` and `Quick workout`. It replaces `_Hero` "No program yet".
- **Energy line:** `TodayHealthRow` no longer shows `ReadinessHero`.
  - With a score, a single `NsStatusLine` reads `Energy <score> · <label>` (the label the hero used), and tapping it pushes `/health`.
  - With no score yet, nothing shows (the Health page explains it).
  - The connect card and the four tiles stay. Tiles still open their detail pages.
- **Section heading:** `SectionHeading('Health', action: 'Open')` pushes `/health`. It replaces `Recent health`.

- [ ] **Step 1: Write the failing tests.**
  - "Next card shows program and exercise count and starts"
  - "no program shows Pick a program, Build your own, Quick workout with one lime button"
  - "energy line reads 'Energy 74 · Good to train' and opens /health"
  - "no energy score shows no line"
  - "Health heading Open pushes /health"
  - "Today shows no full energy hero"
  - Wide layout: the Next card is in the main column and Health on the side.
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/today`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** Run `flutter test test/today test/accessibility/training_library_a11y_test.dart test/energy_wording_guard_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit.** Message: `feat(today): Next card, one energy line, onboarding card`

### Task 5: Three tabs, Health as a pushed page

**Files:**
- Modify:
  - `apps/mobile/lib/app/beyondrep_app.dart`: `_routes` and `_destinations` become 3, and the `AdaptiveShell` index puts `/health` and `/health/...` on 0.
  - `lib/features/health/health_page.dart`: add `NsBackButton` (pop, or `go('/today')` when it can't pop).
  - `detail_layout.dart` and `health_terms_page.dart`: keep the `/health` fallback.
- Test:
  - `test/app_test.dart`
  - `test/health/health_cards_test.dart` (selectedIndex 3 → 0)
  - `health_page_test.dart`, `health_wide_layout_test.dart`
  - `test/accessibility/wide_layout_sweep_test.dart`
  - `test/account/account_auth_controller_test.dart` (only if it breaks)

**Interfaces:**
- The bottom bar and the tablet rail have exactly Today, Train and Progress. `/health`, its detail routes and the terms page stay inside the shell, so the bar still shows, with Today selected.

- [ ] **Step 1: Write the failing tests.**
  - "bottom bar has Today, Train, Progress"
  - "tablet rail has three destinations"
  - "/health/sleep selects Today"
  - "Health page back returns to Today"
  - "cold /health back goes to /today"
- [ ] **Step 2: Run them and see them fail.** Run `flutter test test/app_test.dart test/health/health_cards_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the tests again.** Run `flutter test test/app_test.dart test/health test/accessibility`. Expected: PASS.
- [ ] **Step 5: Commit.** Message: `feat(app): three tabs, Health opens from Today`

### Task 6: Docs and the full gate

**Files:**
- `CLAUDE.md`: a stage 5 line.
- `docs/ROADMAP.md`.
- `docs/RELEASE.md`: "UX simplify stage 5" device checks:
  - Train cards at 2× text
  - VoiceOver on cards and the ⋯ menus
  - iPad grid
  - Health reached from Today and back
  - light and dark
- `docs/DESIGN_SYSTEM.md`: the Train and Today anatomy.

- [ ] **Step 1: Write the docs.**
- [ ] **Step 2: Run the gate.**
  - From `apps/mobile`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`.
  - From the repo root: `python3 -m unittest discover -s tool -p 'test_*.py'`.
  - Expected: all clean. Record the counts.
- [ ] **Step 3: Commit.** Message: `docs: UX simplify stage 5`
