# Reorder exercises in an active workout

Owner request (Dec 13): move an exercise in a running workout, for example the
third to the top. Hold and drag was suggested; a better option was welcome.

## Choice

A **Reorder exercises** action in each exercise card's ⋯ menu (shown when the
workout has two or more exercises) opens a sheet with a compact, numbered list
of the workout's exercises. Rows move by long-press drag anywhere on the row or
by an immediate drag on the trailing drag handle; screen readers and switch
access use the list's own Move up, Move down, Move to the start and Move to
the end actions. **Done** saves
the new order in one local commit; closing the sheet any other way changes
nothing.

Why not drag the cards in place: each card is tall (a set table with text
fields), so a long press inside it competes with text selection and field
focus, and dragging a 400 dp card past others needs slow auto-scroll. Strong
and Hevy collapse to a short list for the same reason. The collapsed list
matches the existing reorder pattern on the workout and program pages
(`ReorderableDelayedDragStartListener` plus Move up and Move down).

Templates and program workouts already reorder (`workout_edit_page.dart`,
`program_edit_page.dart`); this change only covers the active workout.

## Data owner, sync, watch

- Data owner: ObjectBox on the phone. `WorkoutExerciseEntity.position` is
  rewritten 0..n-1; sets point at their exercise by UUID, so set data moves
  with its exercise without being touched.
- In-progress sessions are never backed up. A finished workout's outbox
  payload and history already sort exercises by position, so the order carries
  into history and the Supabase backup with no format change.
- The revision bump makes the phone's live session state to the Apple Watch
  resend exercises in the new order (it sorts by position). No contract change.
- No migration, no new permission, no new dependency.

## Steps (test first; each names its check)

1. **Repository** `WorkoutRepository.reorderExercises({sessionUuid,
   orderedExerciseUuids, expectedRevision})` in
   `objectbox_workout_repository.dart`, one write transaction:
   - `expectedRevision < 1` throws `ArgumentError`.
   - Missing or deleted session throws `StateError`.
   - The list must be exactly the session's exercise UUIDs (same count, no
     duplicates, no strangers), else `StateError` and nothing changes.
   - Already in that order: return without a write (exact retry or no change).
   - Not in progress or paused: `StateError`. Stale revision:
     `WorkoutRevisionConflict`.
   - Positions become 0..n-1 in the given order; sets untouched; session
     revision +1; checkpoint revision and savedAtMs updated as
     `removeExercise` does.
   Check: new `group('reorderExercises')` in
   `test/workouts/objectbox_workout_repository_test.dart`.
2. **Action** `WorkoutActions.reorderExercises(session, orderedExerciseUuids)`
   in `active_workout_state.dart`: refuses an activity or a session that is
   not in progress or paused (`StateError('Workout is not editable')`), then
   calls the repository. Check: `test/train/reorder_exercises_actions_test.dart`
   (passes through; refuses activity; a finished workout keeps the new order
   in its completed history).
3. **Sheet** `lib/features/train/reorder_exercises_sheet.dart`:
   `Future<List<String>?> showReorderExercisesSheet(BuildContext, List<WorkoutExerciseRecord>)`
   built on `showNsSheet`; title "Reorder exercises", one muted line "Hold and
   drag to move an exercise.", `ReorderableListView.builder`
   (`buildDefaultDragHandles: false`) of `NsListRow`s (number badge as
   `leading`, `NsExerciseImage` 40 dp thumbnail, name as title, equipment or
   empty subtitle, trailing `ReorderableDragStartListener` drag-handle icon
   with tooltip "Drag to move <name>", kept out of the row's semantics), each
   row wrapped in `ReorderableDelayedDragStartListener`, and a full-width
   copper `Done` returning the UUIDs in order. Screen readers use the Move
   actions `ReorderableListView` gives each row; the row adds none of its own.
   Check: widget test drags the third row to the top and Done returns the new
   order; closing without Done returns null; the list's Move actions appear
   once per row and move it.
4. **Page** `active_workout_page.dart`: `_ExerciseCard` gets
   `VoidCallback? onReorder` (null with fewer than two exercises); its ⋯ menu
   shows `Reorder exercises` (icon `Icons.swap_vert`) after Swap. The page
   opens the sheet and, when the order changed, runs `_perform` with
   `reorderExercises` on the latest session from `activeWorkoutProvider`.
   Exercise cards keep themselves alive (`AutomaticKeepAliveClientMixin`), so
   a card moved beyond the list's cache extent keeps its typed set drafts and
   rest choice; opening a card's ⋯ menu unfocuses the set fields, so closing
   a sheet never returns focus to a field whose card has no layout position.
   Check: `test/train/active_workout_reorder_test.dart` — on a 390x844 phone
   with five exercises, scroll to the third, type a weight and set the rest,
   reorder it to first: the typed weight and rest stay with it; the same with
   the field still focused, and moving the first to the end with its field
   focused (no exception, draft kept); menu has no Reorder with one exercise;
   closing the sheet leaves the order.
5. **Program swap ordering** `programSwapsFor` picked the latest swap of a
   plan row by position, which a reorder breaks. `WorkoutExerciseRecord`
   gains a local-only `addedSequence` (the exercise's ObjectBox id, filled in
   `ObjectBoxWorkoutRepository.getSession`, 0 when unknown); the latest swap
   is picked by it when both are known and differ, else by position. No
   schema change. Check: `test/train/program_swaps_test.dart` and
   `test/train/swap_actions_test.dart` (a swap after a recorded set, an A to
   B to C chain and a swap back, each followed by a reorder).
6. **Watch mirror** The watch follows the phone's order: after a reorder the
   session state lists exercises in the new order and its current set is the
   first planned set of the new first exercise. Check: one test in
   `test/watch/phone_live_session_test.dart`.
7. `dart format`, `flutter analyze`, full `flutter test`; Opus review; PR.

Deferred: drag cards directly on the workout screen; a Reorder entry in the
workout's top ⋯ menu; scrolling the moved card into view after Done (a card
kept alive outside the laid-out range has no layout offset, so
`Scrollable.ensureVisible` on it throws or scrolls to a stale place).
