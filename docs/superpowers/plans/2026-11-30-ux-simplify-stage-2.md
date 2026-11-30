# UX simplify stage 2: the logger — implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The workout logger starts with the exercises. Time, ⋯ and Finish sit in the top bar, each exercise has one ⋯ menu, and rest is a bar at the bottom.

**Architecture:** The UI is rearranged on top of the existing `WorkoutActions` and `LiveWorkoutEngine`. Two new things come in. The kit gets a small action-sheet menu (`showNsActionSheet` + `NsMoreButton`), and the workout repository gets one new local write, `removeExercise`. Rest stays the existing durable checkpoint: −15 / +15 restart it with the new remaining time, and Skip clears it.

**Tech Stack:** Flutter 3.47.7, Riverpod, ObjectBox, `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-11-30-ux-simplify-design.md` section 5 (logger) and section 6 (style rules). Executors read both.

**Prerequisite:** PR #128 (#122 exercise swap) is merged into `main` first, and this branch starts from that `main`. #128 adds `_swap(session, exercise, subject)` to `active_workout_page.dart`, `SwapExerciseButton` on the exercise header and `showFinishWithSwapsSheet` in `_confirmEnd`. This plan moves the swap entry point into the exercise ⋯ menu and keeps `_confirmEnd` as #128 left it. If #128 is not merged, stop and report back.

## Global Constraints

- **Durable writes and watch behaviour do not change,** with one exception: the new `removeExercise` write.
  - The outbox, `saveSet`, finish, discard, watch `session_state` and `session_command` stay as they are.
  - In-progress sessions are never backed up (AGENTS.md), so `removeExercise` touches ObjectBox only.
- **Design kit only** (AGENTS.md rule 4 and `test/design_kit_guard_test.dart`). Do not use raw `PopupMenuButton`, `MenuAnchor`, `showModalBottomSheet` or `showDialog` in features. The menus use the new kit `showNsActionSheet`.
- **Calm rules** (`docs/DESIGN_SYSTEM.md`, `test/calm_ui_guard_test.dart`):
  - lime only on the one primary action (Finish)
  - sentence case only
  - body text 15 or more, secondary text 13 or more, through theme tokens
  - plain words
  - no user-visible "plan" (`test/plan_wording_guard_test.dart`)
- **Removed from the logger:**
  - the big name heading in the body
  - the "N completed of M sets" line
  - the Pause / Finish / delete row
  - the "Open on Apple Watch" button
  - the inline Rest timer card with its 60/90/120 chips
  - the per-exercise "Rest: 90s" chip
  - the `done/N` tag
  - the app bar "Reload workout" icon. The error card keeps "Reload latest".
- **Exercise ⋯ menu:**
  - **Swap**, only when #128's swap applies to that exercise, with the same condition #128 used to show `SwapExerciseButton`.
  - **Rest time**, which opens the existing rest sheet.
  - **Remove exercise**, with a confirmation.
  - **Note is deferred.** The session exercise has no note field, and adding one would change what is stored and backed up. Record this in the ROADMAP.
- **Workout ⋯ menu:** Pause or Resume, then "Open on Apple Watch" (only when `_watchAppInstalled`), then Discard workout.
- **Rest bar:**
  - It shows only when the checkpoint's rest is running or paused.
  - It shows `m:ss` and "−15 s", "+15 s" and "Skip".
  - −15 and +15 call `startRest(session, checkpoint, max(remaining ± 15, 0))`. A result of 0 calls `clearRest`. Skip calls `clearRest`.
  - Paused workout: the bar shows "Rest paused" and its buttons are disabled.
  - The phone fires no rest haptic or notification today, and this stage adds none.
- **Elapsed time** in the top bar is wall-clock time since `session.startedAtUtc`, formatted with `formatDurationClock`, ticking each second from `workoutClockProvider`. It reads "Paused" while paused.
- Keys for tests: `Key('logger-finish')`, `Key('logger-more')`, `Key('logger-elapsed')`, `ValueKey('exercise-more-<exerciseUuid>')`, `Key('rest-bar')`.
- Phone 320 dp and 390 dp at text scale 2.0 must not overflow. Wide layouts (840 dp and up) keep the 860 max width.

## Review Focus

1. **Rest changes mid-countdown.** Tapping +15 when 0:05 is left shows 0:20, survives process death (it is the checkpoint), and the watch sees the new deadline. Pin the 0:05 → 0:20 and 0:10 → −15 → cleared cases in Task 2.
2. **Removing an exercise with completed sets.** The confirmation names the number of recorded sets. Removal is one transaction with a revision compare-and-set, and a stale revision changes nothing. Pin it in Task 3.
3. **Paused workout.** Finish stays enabled, as it is today. Exercise menus and set rows are disabled, the rest bar shows "Rest paused", and the top bar shows "Paused". Pin it in Task 4.
4. **Large text.** At 2.0 scale and 320 dp, the top bar (back, name, time, ⋯, Finish) does not overflow. The name truncates with an ellipsis and Finish stays tappable. Pin it in Task 4.
5. **Screen readers.** The ⋯ buttons have the tooltips "Workout options" and "Options for <exercise name>". The rest bar reads as one node, "Rest 1:24". Pin it in Tasks 1, 2 and 4.

---

### Task 1: Kit action sheet

**Files:**
- Modify: `apps/mobile/lib/core/design/dialogs.dart`
- Test: `apps/mobile/test/core/design/action_sheet_test.dart`
- Modify: `docs/DESIGN_SYSTEM.md` (component catalogue)

**Interfaces:**
- Produces:
  - `class NsAction<T> { const NsAction({required this.value, required this.label, this.icon, this.destructive = false, this.enabled = true}); }`
  - `Future<T?> showNsActionSheet<T>(BuildContext context, {String? title, required List<NsAction<T>> actions})`. It is built on `showNsSheet`, with one row per action. A destructive row uses `colorScheme.error`, and a disabled row cannot be tapped. It returns the tapped value, or null when dismissed.
  - `class NsMoreButton extends StatelessWidget { const NsMoreButton({required this.tooltip, required this.onPressed, super.key}); }`. This is an `IconButton` with `Icons.more_horiz`, a 48 dp target and `onPressed: null` when disabled.

- [ ] **Step 1: Write failing tests**
  - `showNsActionSheet returns the tapped value`: tap "Rest time" and get `'rest'`.
  - `dismissing returns null`.
  - `a disabled action does nothing`.
  - `a destructive action uses the error colour`.
  - `NsMoreButton has its tooltip and a 48 dp target`.
- [ ] **Step 2:** Run `flutter test test/core/design/action_sheet_test.dart`. Expected: FAIL (undefined names).
- [ ] **Step 3:** Implement in `dialogs.dart`.
- [ ] **Step 4:** Run it again. Expected: PASS. Also run `flutter test test/design_kit_guard_test.dart`.
- [ ] **Step 5:** Add both to the `docs/DESIGN_SYSTEM.md` catalogue, then commit `feat(design): action sheet menu and more button`.

### Task 2: Rest bar

**Files:**
- Create: `apps/mobile/lib/features/train/rest_bar.dart`
- Delete: `apps/mobile/lib/features/train/rest_timer_card.dart`, `apps/mobile/test/train/rest_timer_card_widget_test.dart`
- Test: `apps/mobile/test/train/rest_bar_test.dart`

**Interfaces:**
- Produces: `class RestBar extends StatefulWidget { const RestBar({required this.checkpoint, required this.enabled, required this.onSetRemaining, required this.onSkip, this.nowUtc, super.key}); }`
  - `onSetRemaining` has the type `void Function(int seconds)`. The page maps it to `seconds > 0 ? startRest(...) : clearRest(...)`.
  - `RestBar` builds `SizedBox.shrink()` unless the rest is running or paused.
  - It keeps the ticker, lifecycle observer and stale-deadline handling from `_RestTimerCardState`. Move that code and do not rewrite it.
  - It shows `Rest done` at 0 while running, and `Rest paused` when paused.

- [ ] **Step 1: Write failing tests**, using a fake clock through `nowUtc`:
  - `hidden when no rest is running`
  - `shows the countdown as m:ss and reads as one node "Rest 1:24"`
  - `+15 at 0:05 asks for 20 seconds`
  - `−15 at 0:10 asks for 0 seconds`
  - `Skip calls onSkip`
  - `paused rest says Rest paused and its buttons are disabled`
  - `enabled false disables the buttons`
  - `ticks down each second and stops at Rest done`
  - Bring over any `rest_timer_card_widget_test` cases about a replaced checkpoint or a stale deadline as RestBar cases.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement `RestBar`, then delete `RestTimerCard` and its test. The page wiring is in Task 4, so for now keep the page compiling by temporarily using `RestBar` where the floating card was.
- [ ] **Step 4:** Run `flutter test test/train/rest_bar_test.dart`. Expected: PASS. Then run `flutter analyze`.
- [ ] **Step 5:** Commit `feat(train): rest bar with −15, +15 and Skip`.

### Task 3: Remove an exercise from a workout in progress

**Files:**
- Modify: `apps/mobile/lib/features/workouts/domain/workout_repository.dart`
- Modify: `apps/mobile/lib/features/workouts/data/objectbox_workout_repository.dart`
- Modify: `apps/mobile/lib/features/train/active_workout_state.dart` (the `WorkoutActions` interface and its implementation)
- Test: `apps/mobile/test/workouts/objectbox_workout_repository_test.dart`, `apps/mobile/test/train/active_workout_state_test.dart` (or the existing actions test file)

**Interfaces:**
- Produces:
  - `void removeExercise({required String sessionUuid, required String exerciseUuid, required int expectedRevision})` on `WorkoutRepository`. In one ObjectBox transaction it:
    - checks that the session is in progress or paused
    - checks `expectedRevision` and throws `WorkoutRevisionConflict` on a mismatch
    - removes the exercise and all its sets
    - bumps the session revision the same way `removeSet` does
  - Positions of the other exercises are unchanged. Order still comes from `position`.
  - Removing an unknown exercise throws `StateError` and writes nothing.
  - `void removeExercise(WorkoutSessionRecord session, WorkoutExerciseRecord exercise)` on `WorkoutActions`, mirroring `removeSet`.
  - Any fake `WorkoutActions` or `WorkoutRepository` used in tests gains a no-op or recording implementation.

- [ ] **Step 1: Write failing repository tests:**
  - `removeExercise deletes the exercise and its planned and completed sets`
  - `a stale revision throws WorkoutRevisionConflict and changes nothing`
  - `a finished session is refused`
  - `an unknown exercise throws and writes nothing`
  - `other exercises keep their sets and order`
  - `no outbox entry is written`
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement it, following `removeSet` for the transaction and revision handling.
- [ ] **Step 4:** Run the repository and actions tests. Expected: PASS.
  - If `test/watch/phone_live_session*_test.dart` has a helper that applies an action and reads the next `session_state`, add `removing an exercise drops it from session_state`.
  - Otherwise, write in the report that this was not tested.
- [ ] **Step 5:** Commit `feat(workouts): remove an exercise from a workout in progress`.

### Task 4: Logger top bar and exercise menus

**Files:**
- Modify: `apps/mobile/lib/features/train/active_workout_page.dart`
- Modify: `apps/mobile/lib/features/train/activity_session_body.dart`
- Test: `apps/mobile/test/train/active_workout_layout_test.dart` (new), plus updates to the existing logger, swap (`active_workout_swap_test.dart`), activity and watch-button tests that find the removed widgets

**Interfaces:**
- Consumes:
  - `showNsActionSheet`, `NsAction` and `NsMoreButton` (Task 1)
  - `RestBar` (Task 2)
  - `WorkoutActions.removeExercise` (Task 3)
  - #128's `_swap(session, exercise, subject)` and its "can swap" condition
- Produces: no new public API. Extract the activity Pause, Finish and Discard handlers from `_ActivitySessionBodyState` into functions the page's top bar can call. Choose the shape, for example a top-level `Future<void> finishActivityFlow(BuildContext, WidgetRef, WorkoutSessionRecord, ActivityPerform)`. The finish sheet and its validation stay as they are.

**Top bar**, from left to right:
- `NsBackButton`
- title: the session name, one line with an ellipsis
- under the title, the elapsed clock (`Key('logger-elapsed')`) at `bodySmall`, muted, or "Paused"
- `NsMoreButton(key: Key('logger-more'), tooltip: 'Workout options')`
- a small `FilledButton(key: Key('logger-finish'), child: Text('Finish'))`. It opens the existing `_confirmEnd(session, false)`. For an activity it opens the activity finish flow.

**Body**, strength:
- the error card, if any
- the exercise cards
- "Add exercise"
- the empty hint
- bottom padding that leaves room for the rest bar when it is visible

`RestBar` sits in a `Positioned` at the bottom, where the floating card used to be.

**Exercise header:**
- the name, at `titleMedium` weight 800
- the muted equipment line
- `NsMoreButton(key: ValueKey('exercise-more-${exercise.uuid}'), tooltip: 'Options for ${exercise.nameSnapshot}')`, which opens:
  - Swap, when it applies
  - `Rest time · 90 s`, which reuses `_chooseRest`
  - Remove exercise (destructive). It confirms with `showNsConfirm`, using the title "Remove <name>?" and the message "Its N recorded sets will be removed too." (or "It has no recorded sets." when there are none), and then calls `removeExercise`.

Remove `SwapExerciseButton` from the header.

**Activity:**
- The body loses its name heading and its Pause / Finish / Discard row.
- It keeps the clocks, the GPS block, and the "Paused" or "Recording your route" line.
- Its workout ⋯ menu has Pause or Resume and Discard.

- [ ] **Step 1: Write failing widget tests** in `active_workout_layout_test.dart`:
  - `the first exercise is the first thing under the app bar`. There is no "completed of" text, no "Open on Apple Watch" button and no 60s/90s/120s chips.
  - `Finish in the top bar opens the finish confirmation`
  - `workout options has Pause and Discard, plus Open on Apple Watch only with a paired watch that has the app`
  - `Pause from the menu shows Paused in the top bar, disables set rows and exercise menus, and keeps Finish enabled`
  - `exercise options has Rest time and Remove exercise`
  - `Swap appears when the swap applies and opens the swap sheet`
  - `Remove exercise confirms with the recorded-set count and removes it`
  - `ticking a set with rest 90 shows the rest bar at 1:30`
  - `+15 in the rest bar restarts rest with 15 more seconds`
  - `no overflow at text scale 2.0 on 320 and 390 dp, with Finish hit-testable`
  - `exactly one FilledButton on the logger`
  - An activity case: `activity top bar has Finish and options (Pause, Discard), and the body has no Pause/Finish row`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement. Update the existing tests that found the removed widgets so they use the new paths (menu, then item). Do not delete coverage: each old assertion either moves to the new UI or is replaced by an equivalent one.
- [ ] **Step 4:** Run `flutter test test/train test/watch test/workouts`. Expected: PASS.
- [ ] **Step 5:** Commit `feat(train): logger top bar, exercise menus and rest bar`.

### Task 5: Docs and full checks

**Files:**
- Modify: `docs/DESIGN_SYSTEM.md` (logger anatomy under the Calm rules)
- Modify: `docs/ROADMAP.md` (stage 2 status, Note deferred)
- Modify: `CLAUDE.md` (Project state: one line for stage 2, matching the stage 1 line)
- Modify: `docs/RELEASE.md` (a "UX simplify stage 2 (logger, device checks, none run)" list)

The RELEASE.md list covers:
- light and dark
- phone, iPad and 2x text
- VoiceOver and TalkBack on both ⋯ menus and the rest bar
- rest −15 / +15 / Skip surviving the app being killed
- Remove exercise
- an Apple Watch following a phone workout while an exercise is removed and rest is adjusted
- the activity top bar indoors and outdoors

- [ ] **Step 1:** Write the docs.
- [ ] **Step 2:** From `apps/mobile`, run `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze` and `flutter test`. From the repository root, run `python3 -m unittest discover -s tool -p 'test_*.py'`. All must pass.
- [ ] **Step 3:** Run `git status` and confirm there are no stray files. Commit `docs: UX simplify stage 2 status and device checks`.
