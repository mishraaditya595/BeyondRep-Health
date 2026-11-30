# UX simplify, stage 1 (calm and copy) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every existing screen calmer and plainer: readable type sizes, one accent job, no uppercase eyebrows, no engineering words, energy shown once instead of on Train, and a Train page with fewer start choices. Navigation, logger layout and the program model are untouched.

**Architecture:** Kit first (`lib/core/design/`): theme type scale, neutral text buttons, eyebrow-free `PageHeader` and `NsHeroFrame`. Then feature copy and Train/Today edits that use the kit. Two guard tests keep the rules from creeping back.

**Tech Stack:** Flutter 3.47.7, Riverpod, go_router, flutter_test.

**Spec:** `docs/superpowers/specs/2026-11-30-ux-simplify-design.md` (sections 6 and "Stages" item 1; section 2 for the Train top buttons).

## Global Constraints

- Run everything from `apps/mobile/`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`. If Flutter is missing in the container, install the 3.47.7 stable tarball from storage.googleapis.com/flutter_infra_release and libobjectbox.so as in `.github/workflows/mobile_ci.yml`.
- Lime (primary) is for the single primary action on a screen, the selected tab and state pills. Text links and secondary buttons are neutral (`colorScheme.onSurface`).
- No uppercase eyebrows anywhere in `lib/`. Sentence-case titles only.
- Body text ≥ 15, secondary text ≥ 13 at 1× text scale.
- Info (i) icons only on the Health page and its detail pages, not on Today tiles or start cards.
- Banned user-visible words: "locally", "in this phase", "calibrated", "connection needed".
- Keep `test/design_kit_guard_test.dart`, `plan_wording_guard_test.dart` and `energy_wording_guard_test.dart` passing ("plan" and "readiness" stay out of user-visible text).
- Do not modify `prototypes/performance-v2/`. No changes to storage, sync, contracts or durable write paths.
- Commit messages end with the session's Co-Authored-By and Claude-Session lines.

## Review Focus

1. Text scale 2.0 on a 390 dp wide phone: Train's new top button row and the start card must not overflow (two buttons wrap or stack).
2. Light mode: neutral text buttons must stay readable on cards and on the dark-green hero (hero keeps its own dark theme).
3. A paused workout must still tell the user it is paused once the status line is gone.
4. Screen reader labels that used eyebrow text (e.g. the energy hero's label) must keep the information they had (band, program name).
5. Energy still learning: the learning line disappears from Today but must still appear on the Health page energy card and the energy detail page with the new wording.

---

### Task 1: Kit type scale and neutral text buttons

**Files:**
- Modify: `lib/core/design/beyondrep_theme.dart` (the `textTheme:` and `textButtonTheme` in `BeyondRepTheme.build`)
- Modify: `lib/core/design/page_header.dart` (`NsTag` font size 11 → 12)
- Test: `test/core/design/type_scale_test.dart` (create)

**Interfaces:**
- Produces: `BeyondRepTheme.build(Brightness)` whose `textTheme.bodyMedium.fontSize == 15`, `bodySmall == 13`, `labelSmall == 12`, `labelMedium == 13`; `textButtonTheme` foreground = `colorScheme.onSurface`.

- [ ] **Step 1: Write the failing test** `type_scale_test.dart`:
  - `test('body and secondary text meet the minimum sizes', ...)`: for both brightnesses, `expect(t.textTheme.bodyMedium!.fontSize, 15)`, `bodySmall 13`, `labelSmall 12`, `labelMedium 13`.
  - `testWidgets('text buttons are neutral', ...)`: pump a `TextButton(child: Text('x'))` under each theme, and expect the resolved `foregroundColor` for `{}` states to equal `theme.colorScheme.onSurface`.
  - `testWidgets('NsTag uses 12', ...)`: find the `Text` inside `NsTag('Next')` and expect `style.fontSize == 12`.
- [ ] **Step 2: Run** `flutter test test/core/design/type_scale_test.dart`. Expected: FAIL (14/12/11 and lime foreground).
- [ ] **Step 3: Implement.** Set the four sizes in `TextTheme(...)` before `.apply(...)`, set `textButtonTheme` with `foregroundColor: ink`, and change `NsTag` to `fontSize: 12`.
- [ ] **Step 4: Run** the new test, then the full `flutter test`. Fix golden-free widget tests that assert old sizes or colours only where they assert the old values. Expected: PASS.
- [ ] **Step 5: Commit** `feat(design): readable type scale and neutral text buttons`.

### Task 2: Remove eyebrows from the kit and every caller

**Files:**
- Modify: `lib/core/design/page_header.dart` (`PageHeader`: delete the `eyebrow` field and its Text)
- Modify: `lib/core/design/hero_frame.dart` (`NsHeroFrame`: delete the required `eyebrow` field and its Text)
- Modify every caller found by `grep -rn "eyebrow" lib` (16 today): `progress_page.dart:401`, `train_page.dart:126`, `readiness_card.dart`, `readiness_hero.dart:61`, `workout_conflict_review_page.dart:181`, `today_page.dart` (134, 148, 164, 187, 337), `today_program_card.dart` (53, 62, 69, 78), and any helper like `todayEyebrow`.
- Create: `test/support/visible_strings.dart`; modify `test/plan_wording_guard_test.dart` to use it.
- Test: `test/calm_ui_guard_test.dart` (create)

**Interfaces:**
- Produces: `PageHeader({required String title, List<Widget> actions})`; `NsHeroFrame({String? title, String? subtitle, List<NsHeroAction> actions, Widget? leading, Widget? child, String loadingLabel})`.
- Produces: `List<String> visibleStringHits(String path, String source, RegExp pattern)` in `test/support/visible_strings.dart`. This is the tokenizer and `_internal` filter moved out of `plan_wording_guard_test.dart` unchanged, generalised to a pattern; it returns `file:line: text` hits.

- [ ] **Step 1: Write the failing guard** `calm_ui_guard_test.dart`:
  - `test('no eyebrows in lib', ...)`: walks `lib/**.dart` and expects no file to contain the identifier `eyebrow` (regex `\beyebrow\b`, comments included). Hits are listed in the failure message.
- [ ] **Step 2: Run** it. Expected: FAIL listing the 16 call sites and the two kit fields.
- [ ] **Step 3: Implement.** Delete the fields and their Text widgets. At each caller, drop the argument. Where the eyebrow carried facts not shown elsewhere on the card, move them into the subtitle in sentence case:
  - Today program card `TODAY · <PROGRAM>` → subtitle starts with `<Program name> · `.
  - Unfinished workout and activity heroes → the title already names the session, so drop it.
  - Energy hero `ENERGY NOW · <BAND>` → drop it, since the title already says the band words. Keep the band in the Semantics label.
  - `MANUAL RECOVERY` → drop it.
  - Remove `todayEyebrow` if it becomes unused.
- [ ] **Step 4: Extract** `visibleStringHits` into `test/support/visible_strings.dart` and make `plan_wording_guard_test.dart` call it with its `\bplans?\b` pattern and wire literals. Run `flutter test test/plan_wording_guard_test.dart test/calm_ui_guard_test.dart`. Expected: PASS.
- [ ] **Step 5: Run** `flutter test`. Update widget tests that `find.text(...)` an eyebrow string to find the new subtitle text or drop that expectation. Expected: PASS.
- [ ] **Step 6: Commit** `feat(design): drop uppercase eyebrows`.

### Task 3: Plain words and a calmer logger status

**Files:**
- Modify: `lib/features/train/active_workout_page.dart` (status line ~305, footer ~408, `_record` validation ~818, the blocked-backup message ~80)
- Modify: `lib/features/train/activity_session_body.dart` (~214)
- Modify: `lib/features/train/train_page.dart` (resume subtitle ~88, `SAVED ON THIS DEVICE FIRST` ~289)
- Modify: `lib/features/progress/workout_history_detail_page.dart` (~510)
- Modify: `lib/features/health/widgets/energy_text.dart` (`energyLearningText`)
- Modify: `lib/features/health/widgets/readiness_hero.dart` (no learning line on Today)
- Test: extend `test/calm_ui_guard_test.dart`; add cases to existing tests for the logger and energy text (`test/train/active_workout_page_test.dart` or the file that covers `_record`, and `test/health/energy_text_test.dart` or its equivalent).

**Interfaces:**
- Produces: `String? energyLearningText(EnergyLearning l)`, returning `Gets more accurate after 12 more workouts.`, `Gets more accurate after 3 more days of data.` or `Gets more accurate after 12 more workouts and 3 more days of data.`, and null when nothing is left. `energyWatchReason` is unchanged (watch wire text).

- [ ] **Step 1: Write the failing tests.**
  - Guard `test('no engineering words in visible text', ...)`: uses `visibleStringHits` with `RegExp(r'\blocally\b|in this phase|calibrated|connection needed|saved on this device first', caseSensitive: false)` over `lib/features/**` **excluding** `lib/features/account/` and `lib/features/sync/`. Those pages explain storage on purpose and are out of scope.
  - `energyLearningText` tests for the three wordings above and the null case.
  - Logger `_record` tests:
    - blank reps → `Enter the reps.`
    - reps `abc` → `Reps must be a whole number.`
    - weight `x` → `Weight must be a number.`
    - RPE `x` → `Effort (RPE) must be a number.`
  - Logger header tests:
    - a running session shows no `RECORDING` text.
    - a paused session shows the text `Paused`.
    - an outdoor activity shows `Recording your route`.
  - `testWidgets('Today energy hero has no learning line', ...)`: a learning state shows no `Gets more accurate` on `ReadinessHero`. The Health page `ReadinessCard` still shows it.
- [ ] **Step 2: Run** those tests. Expected: FAIL.
- [ ] **Step 3: Implement** the copy:
  - Logger status: running shows nothing (remove the Text and its spacing); paused shows `Paused`; outdoor shows `Recording your route`. Sentence case, `bodySmall` muted, no letterSpacing.
  - Delete the footer `Saved sets survive app restarts. Cloud backup is not enabled in this phase.`
  - Blocked backup message → `Workout saved. It could not be prepared for backup and won't be uploaded.`
  - Train resume subtitle → `Paused workout · pick up where you left off`, `Unfinished workout · pick up where you left off`, or the same with `activity`.
  - Delete the `SAVED ON THIS DEVICE FIRST` Text.
  - History delete messages → `Workout deleted. It will be removed from your backup too.` and `Workout deleted.`
  - `energyLearningText` gets the new wording.
  - `ReadinessHero` stops rendering `learningText`, and its semantics label drops it too.
  - Fix any other guard hits the same way: plain, short, true.
- [ ] **Step 4: Run** the tests, then `flutter test`. Expected: PASS.
- [ ] **Step 5: Commit** `fix(copy): plain words in the logger, Train and energy`.

### Task 4: Train shows fewer ways to start, and no energy card

**Files:**
- Modify: `lib/features/train/train_page.dart` (`build`, `_quickStart`, `_programStart`)
- Modify: `lib/features/health/widgets/today_health_row.dart` (`_tile`: no `onInfo` and no `infoLabel`)
- Test: `test/train/train_page_test.dart` (or the existing start-card test file under `test/train/`), `test/today/` health row test

**Interfaces:**
- Consumes: `startQuickWorkout(context, ref)` and `startActivity(context, ref)` (existing).
- Produces: a widget key `Key('train-top-actions')` on the new button row. Stage 5 relies on it.

- [ ] **Step 1: Write the failing tests.**
  - `testWidgets('Train has Quick workout and Start activity at the top', ...)`:
    - `find.byKey(Key('train-top-actions'))` contains two equal neutral `OutlinedButton`s, `Quick workout` and `Start activity`. The start card's `Start <workout>` or `Pick a program` is the only `FilledButton` on the page; rest day, done and unavailable cards have none.
    - Both appear above the `Start training` heading (compare `tester.getTopLeft(...).dy`).
  - `testWidgets('program start card has one Start and no energy strip', ...)`:
    - With an active program day: `find.byType(ReadinessStrip)` finds nothing.
    - `find.text('Quick workout')` and `find.text('Start activity')` each find exactly one widget (the top row).
    - `Do a different workout` is still present when choices exist. It stays until stage 4.
  - `testWidgets('no program card offers Pick a program', ...)`:
    - With no program, the start card shows title `No program yet`, the body `Follow a program to get a workout each time you train.` and a `FilledButton` `Pick a program` that pushes `/train/programs`.
    - No `NsTag('Strength')` and no `Build the work.`
  - `testWidgets('Today health tiles have no info buttons', ...)`: `find.byType(NsInfoButton)` inside `TodayHealthRow` finds nothing.
  - Text scale 2.0 at 390×844: pump Train with an active program and expect no overflow exception (`tester.takeException()` is null).
- [ ] **Step 2: Run** those tests. Expected: FAIL.
- [ ] **Step 3: Implement.**
  - Add the top row (Quick workout and Start activity, both neutral `OutlinedButton`s of equal width; the theme's outlined buttons use the ink colour) under `PageHeader`. At text scale ≥ 1.3, or when it doesn't fit, it stacks vertically.
  - Remove `ReadinessStrip` from both cards. The `readiness_strip.dart` file stays if other code uses it; otherwise delete it and its test.
  - In `_programStart`, keep the title, the `<Program name>` subtitle, the filled Start, and a single neutral `TextButton('Do a different workout')` when choices exist.
  - Replace `_quickStart` with the no-program card from the test.
  - Today tiles: pass `onInfo: null` and `infoLabel: null`.
  - The low-energy pre-workout note and "Better fit today" are not touched.
- [ ] **Step 4: Run** the tests, then `flutter test`, `flutter analyze` and `dart format --output=none --set-exit-if-changed lib test`. Expected: all PASS.
- [ ] **Step 5: Commit** `feat(train): one way to start per card, energy off Train`.

### Task 5: Docs

**Files:**
- Modify: `docs/DESIGN_SYSTEM.md`. Add a "Calm rules (2026-11-30)" section: the type minimums, one accent job, no eyebrows, info icons only on Health, and a note that it supersedes `prototypes/performance-v2/` where they differ.
- Modify: `docs/ROADMAP.md`. Add one line: UX simplify stage 1, implemented in source, not released or device-verified.
- Modify: `CLAUDE.md` "Project state". Add one bullet in the same style.

- [ ] **Step 1:** Write the three doc edits.
- [ ] **Step 2: Run** `python3 -m unittest discover -s tool -p 'test_*.py'` from the repo root. Expected: PASS.
- [ ] **Step 3: Commit** `docs: calm UI rules and stage 1 status`.
