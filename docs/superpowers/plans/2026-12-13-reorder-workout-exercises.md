# Reorder exercises in an active workout

Owner request (Dec 13): move an exercise in a running workout, for example the
third to the top. Hold and drag was suggested; a better option was welcome.

## Choice

A **Reorder exercises** action in each exercise card's ⋯ menu (shown when the
workout has two or more exercises) opens a sheet with a compact, numbered list
of the workout's exercises. Rows move by long-press drag anywhere on the row or
by an immediate drag on the trailing drag handle; Move up and Move down are
custom semantics actions for screen readers and switch access. **Done** saves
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
   with tooltip/semantics "Drag to move <name>"), each row wrapped in
   `ReorderableDelayedDragStartListener`, Move up / Move down semantics
   actions, and a full-width copper `Done` returning the UUIDs in order.
   Check: widget test drags the third row to the top and Done returns the new
   order; closing without Done returns null; semantics actions move rows.
4. **Page** `active_workout_page.dart`: `_ExerciseCard` gets
   `VoidCallback? onReorder` (null with fewer than two exercises); its ⋯ menu
   shows `Reorder exercises` (icon `Icons.swap_vert`) after Swap. The page
   opens the sheet and, when the order changed, runs `_perform` with
   `reorderExercises` on the latest session from `activeWorkoutProvider`.
   Check: `test/train/active_workout_reorder_test.dart` — three exercises,
   reorder the third to first, cards render in the new order, a typed but
   unsaved weight and the chosen rest stay with their exercise, menu has no
   Reorder with one exercise, closing the sheet leaves the order.
5. **Watch mirror** Check: one test in `test/watch/phone_live_session_test.dart`
   that after a reorder the session state lists exercises in the new order.
6. `dart format`, `flutter analyze`, full `flutter test`; Opus review; PR.

Deferred: drag cards directly on the workout screen; a Reorder entry in the
workout's top ⋯ menu.
