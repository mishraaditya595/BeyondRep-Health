# Quick effort after each set Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** After ticking a working set, offer four optional effort chips (Easy, Good, Hard, Max) under it on the phone logger, show the chosen effort as a small tag, and use the same four words on both watches' "How hard was it?" screen.

**Architecture:** One effort table per platform (Dart domain file, watch cores' `WatchLook`) maps word, hint and RPE. A new generic kit widget `NsChoicePills` draws the chips on the phone. `SetEditorTile` gains an `askEffort` flag set by the logger page for the most recently completed, unrated working set; a chip tap saves the committed set with the new `rpe` through the existing `onSave` path (local commit + outbox). Watches only relabel their existing picker; the RPE values sent are unchanged.

**Tech Stack:** Flutter 3.47.7 (Riverpod), SwiftUI (watchOS), Wear Compose.

**Spec:** `docs/superpowers/specs/2026-12-07-quick-effort-design.md`

## Global Constraints

- Choices, in order: Easy "4+ left" RPE 6; Good "2-3 left" RPE 7.5; Hard "1 left" RPE 9; Max "0 left" RPE 10.
- Phone question: "How hard was that? (optional)". Watch question stays "How hard was it?" with the subtitle "Optional" (was "RPE, optional"); Skip stays; 5 s auto close stays.
- Tag text: "<Word> · <hint>" for an RPE equal to one of the four values, else "RPE <n>" with `n` as `rpe.toString()` without a trailing ".0" (8.0 → "RPE 8", 8.5 → "RPE 8.5").
- Screen readers: chip "Set N effort: Hard, 1 rep left" ("4 or more reps left", "2 to 3 reps left", "1 rep left", "0 reps left"), selected state; tag "Set N effort Hard, change" (or "Set N effort RPE 8, change"). Watch buttons: "Hard, 1 rep left".
- Chips only for working sets (never warm-up), only when the set is completed, and only on the logger page (`askEffort` false on the watch mirror page).
- Fatigue maths, sync, backup and watch contracts unchanged. Features must not use raw `ChoiceChip`/`FilterChip` (kit guard).
- Swift and Wear `:app` build only on GitHub CI; Wear `:core` and Flutter run locally.

## Review Focus

- A chip tapped while the set's reps field holds an unsaved edit: the commit uses the committed record, and the draft is replaced by committed values (pin with a widget test).
- Undo/edit after rating: re-ticking a rated set keeps its RPE (the RPE field still feeds `_record`).
- Ticking the next set folds the previous set's chips; the previous set stays unrated.
- Large text 2x on a 320 dp phone: four chips wrap, no overflow.
- Paused workout or busy page (`enabled == false`): chips and tag are disabled.

---

### Task 1: Effort choices and the kit pill row

**Files:**
- Create: `apps/mobile/lib/features/workouts/domain/effort_choice.dart`, `apps/mobile/test/workouts/effort_choice_test.dart` (or the folder the domain tests use)
- Modify: `apps/mobile/lib/core/design/inputs.dart` (new `NsChoicePills`), `docs/DESIGN_SYSTEM.md` (kit table row)
- Test: `apps/mobile/test/design/` (new `choice_pills_test.dart`), `design_kit_guard_test.dart` stays green

**Interfaces:**
- Produces: `enum EffortChoice { easy, good, hard, max }` with `String word`, `String hint`, `String spokenHint` ("4 or more reps left" …), `double rpe`; `static EffortChoice? fromRpe(double? rpe)` (exact match only); top-level `String effortTagText(double rpe)`.
- Produces: `class NsPill<T> { const NsPill(this.value, this.label, {this.detail, this.semanticsLabel}); }` and `class NsChoicePills<T> extends StatelessWidget { const NsChoicePills({required List<NsPill<T>> options, required T? selected, required ValueChanged<T>? onSelected}) }` — a `Wrap` (spacing 6) of pills, label over a smaller muted detail line, min height 48, each its own button node with `selected` and the option's semantics label; null `onSelected` disables. Selected uses the theme's selected chip colours (copper fill), like `NsChip`.

- [ ] Step 1: Failing tests: `fromRpe(9) == hard`, `fromRpe(8) == null`, `fromRpe(null) == null`; `effortTagText(9) == 'Hard · 1 left'`, `effortTagText(8) == 'RPE 8'`, `effortTagText(8.5) == 'RPE 8.5'`, `effortTagText(7.5) == 'Good · 2-3 left'`; pills: renders labels and details, tap calls `onSelected` with the value, selected semantics flag on the chosen one, disabled when `onSelected` is null, four pills wrap at textScaler 2 in a 320 wide box without overflow.
- [ ] Step 2: Run `flutter test` on the new files → FAIL.
- [ ] Step 3: Implement.
- [ ] Step 4: Run them plus `test/design` and `test/design_kit_guard_test.dart` → PASS.
- [ ] Step 5: Commit `feat(design): choice pills and effort choices`.

### Task 2: Ask for effort under the ticked set

**Files:**
- Modify: `apps/mobile/lib/features/train/active_workout_page.dart` (`SetEditorTile`, `_ExerciseCard`, the page that builds cards)
- Test: `apps/mobile/test/train/active_workout_widget_test.dart` (or a new `set_effort_widget_test.dart` beside it)

**Interfaces:**
- Consumes: `EffortChoice`, `effortTagText`, `NsChoicePills`, `NsPill` (Task 1).
- Produces: `SetEditorTile({... bool askEffort = false})`; `_ExerciseCard` takes `String? askEffortSetUuid`.

- [ ] Step 1: Failing tests:
  - `ticking a working set asks how hard it was`: after tick, "How hard was that? (optional)" and Easy/Good/Hard/Max appear under that set.
  - `tapping Hard saves RPE 9 and shows the tag`: `onSave` receives the same uuid with `rpe == 9`, `status` completed, other fields unchanged and rest `null`; after the new record arrives the chips are gone and "Hard · 1 left" shows.
  - `ticking the next set moves the question`: set 1 unrated, tick set 2 → chips only under set 2.
  - `warm-up sets are never asked`; `a set with RPE shows its tag and no question`; `a typed RPE 8 shows "RPE 8"`.
  - `tapping the tag reopens the chips` with the current one selected.
  - `the watch mirror never asks` (mirror page passes `askEffort: false`; assert no question text on the mirror test fixture if one exists, else a `SetEditorTile` default test).
  - Semantics: chip label `Set 2 effort: Hard, 1 rep left`; tag `Set 2 effort Hard, change`.
  - Disabled (`enabled: false`): chips do not call `onSave`.
- [ ] Step 2: Run → FAIL.
- [ ] Step 3: Implement. The page sets `askEffortSetUuid` to the uuid of the session's completed working set with the latest `completedAtUtc` when its `rpe` is null (ties: higher position wins), else null, and passes it to every `_ExerciseCard`; the card passes `askEffort: set.uuid == askEffortSetUuid`. In the tile, chips show when `askEffort` or the local `_effortOpen` (opened by the tag) is true and the set is a completed working set; the tag shows when `rpe != null` and the chips are closed. A chip tap builds a copy of `widget.record` with `rpe` replaced and calls `widget.onSave(copy, null)`, then closes `_effortOpen`.
- [ ] Step 4: `flutter test test/train test/watch` → PASS.
- [ ] Step 5: Commit `feat(train): ask how hard a set was right after ticking it`.

### Task 3: Apple Watch effort words

**Files:**
- Modify: `apps/watch_os/Packages/BeyondRepWatchCore/Sources/BeyondRepWatchCore/Look/WatchLook.swift`, `apps/watch_os/Sources/Features/Workout/RpeSheet.swift`
- Test: `apps/watch_os/Packages/BeyondRepWatchCore/Tests/BeyondRepWatchCoreTests/WatchLookTests.swift`

**Interfaces:**
- Produces: `public enum EffortChoice: CaseIterable { case easy, good, hard, max }` with `word`, `hint`, `spoken` ("Hard, 1 rep left"), `rpe: Double`.

- [ ] Step 1: Failing tests: `allCases` order and values (6, 7.5, 9, 10), words, hints, spoken.
- [ ] Step 2: CI only.
- [ ] Step 3: `RpeSheet`: title "How hard was it?", subtitle "Optional", a 2 × 2 `LazyVGrid` of buttons (word over hint, min height 44, accessibility label `spoken`) calling `onChoose(choice.rpe)`, then a full-width Skip; keep the 5 s auto close and the preview.
- [ ] Step 4: Commit `feat(watch): effort words after each set`.

### Task 4: Wear OS effort words

**Files:**
- Modify: `apps/wear_os/core/src/main/kotlin/in/beyondrep/wear/core/look/WatchLook.kt`, `apps/wear_os/app/src/main/java/in/beyondrep/wear/ui/workout/RpePicker.kt`
- Test: `apps/wear_os/core/src/test/kotlin/in/beyondrep/wear/core/look/WatchLookTest.kt`; `apps/wear_os/app/src/test/java/in/beyondrep/wear/ui/WorkoutScreensTest.kt` (add: after Log set, "Hard" exists and tapping it closes the question)

**Interfaces:**
- Produces: `enum class EffortChoice(val word: String, val hint: String, val spoken: String, val rpe: Double)` in the order of Global Constraints.

- [ ] Step 1: Failing core test for the table; run `cd apps/wear_os && ./gradlew :core:test -Pbeyondrep.coreOnly=true` → FAIL.
- [ ] Step 2: Implement the enum → PASS. `RpePicker`: subtitle "Optional", two rows of two `BrButton`s (word, hint as a second line if `BrButton` allows, else "Hard · 1 left"), description `spoken`, then Skip; timeout unchanged.
- [ ] Step 3: Commit `feat(wear): effort words after each set`.

### Task 5: Docs

`docs/DESIGN_SYSTEM.md` logger anatomy bullet: the effort question under the ticked set and the tag. `docs/RELEASE.md`: new "Quick effort (device checks, none run)" table (phone chips light/dark and 2x text, tag change, VoiceOver/TalkBack, Apple Watch and Wear OS picker words, effort shown in history detail as before; UI only, no DB job). Run `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`, `python3 -m unittest discover -s tool -p 'test_*.py'`, Wear `:core:test`. Commit `docs: quick effort release checks`.
