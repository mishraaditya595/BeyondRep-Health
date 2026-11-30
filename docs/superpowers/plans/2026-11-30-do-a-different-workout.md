# Do a different workout from your program — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Strict TDD. Steps use checkbox (`- [ ]`) syntax.

**Goal:** On a training day of the active program, let the person start any other workout of that program instead of today's, counted as today's program session, without changing the schedule.

**Decided by Adi (2026-11-30):** training days only. On a rest day nothing new appears (Quick workout stays the way to train).

**Architecture:** Reuse the existing swap start (`WorkoutActions.startProgramDay(..., swapPlanUuid:)` in `apps/mobile/lib/features/train/active_workout_state.dart` and `startProgramDay(...)` in `apps/mobile/lib/features/programs/presentation/start_program_day.dart`, already used by "Better fit today"). Add one kit-based picker sheet and two entry points. No storage, sync, model, contract or watch change.

## Global Constraints

- Kit components only (`showNsSheet`, `NsListCard`, buttons); `test/design_kit_guard_test.dart` and `test/plan_wording_guard_test.dart` must pass.
- Copy (exact): button "Do a different workout"; sheet title "Do a different workout"; sheet subtitle "It counts as today's workout. Your schedule stays the same."; each row title is the workout name, subtitle "<n> exercise(s)" plus " · <weekday>" for the first weekday it is scheduled on, when it is scheduled.
- The sheet lists the active program's live workouts (`programWeekProvider`'s `plans`) except today's, ordered by first scheduled day then name. The button is hidden on rest days, when today's workout is already done, when there is no other workout, and, on Your program only, while a start or the sheet is in progress (Train has no busy flag; the engine already blocks a second session).
- Picking a row starts through `startProgramDay(context, ref, program, swapPlanUuid: uuid, onFailed: ...)`, so the readiness note, live-watch check, unfinished-workout check and `ProgramDayChanged` handling stay the same.
- Gate at the end, from `apps/mobile/`: `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`.

## Review Focus

1. Today's day changes (midnight, or the schedule was edited) between opening the sheet and picking: the existing `ProgramDayChanged` message shows, nothing starts (test in Task 2).
2. An unfinished workout exists: the usual "Could not start…" message, no second session (Task 2).
3. Large text (200%) and tablet two-column Train: the button and sheet stay usable (Task 2 widget test at textScaler 2.0, wide layout test).

---

### Task 1: The picker sheet

**Files:** Create `apps/mobile/lib/features/train/different_workout_sheet.dart`; test `apps/mobile/test/train/different_workout_sheet_test.dart`.

**Produces:** `Future<String?> showDifferentWorkoutSheet(BuildContext context, {required ProgramWeek week})` returning the picked plan UUID, and `List<WorkoutPlanRecord> differentWorkoutChoices(ProgramWeek week)` (pure, used by both entry points to decide visibility).

- [ ] Failing tests: choices exclude today's workout and archived ones and follow the order rule; empty on a rest day or when today is done; the sheet shows title, subtitle and rows with the exact copy; tapping a row pops its UUID.
- [ ] Run `flutter test test/train/different_workout_sheet_test.dart` → FAIL. Implement. Run → PASS.
- [ ] Commit `feat(train): sheet to pick a different program workout for today`.

### Task 2: Entry points on Train and Your program

**Files:** Modify `apps/mobile/lib/features/train/train_page.dart` (`_programStart`: a `TextButton` "Do a different workout" in the row with "Quick workout" and "Start activity") and `apps/mobile/lib/features/train/my_program_page.dart` (an `OutlinedButton` under "Start today's workout"); tests in `apps/mobile/test/train/train_start_card_test.dart` and `apps/mobile/test/train/programs_pages_test.dart`.

- [ ] Failing widget tests (both screens): button shown on a training day with another workout; hidden on a rest day, when today is done, and with only one workout; picking starts a session whose plan is the picked workout and whose `programDayLocalDate` is today, so today shows done and the schedule is unchanged; `ProgramDayChanged` and unfinished-workout paths show the existing messages; 2.0 text scale and the wide Train layout render without overflow.
- [ ] Run those files → FAIL. Implement. Run → PASS.
- [ ] Commit `feat(train): do a different workout from your program today`.

### Task 3: Docs and gate

- [ ] `docs/RELEASE.md`: under "Programs replace plans, stage 1" add device checks for the button on Train and Your program, rest-day hidden, today marked done after a swap. `docs/ROADMAP.md` and `CLAUDE.md` stage 1 bullet: one clause "and a "Do a different workout" picker on training days".
- [ ] Full gate → pass. Commit `docs: do a different workout`.
