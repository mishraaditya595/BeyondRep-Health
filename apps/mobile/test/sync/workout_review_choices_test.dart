import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/features/workouts/domain/workout_models.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/sync/objectbox_workout_restore_importer.dart';
import 'package:beyondrep/features/sync/workout_conflict_resolution.dart';
import 'package:beyondrep/features/sync/workout_conflict_review_page.dart';
import 'package:beyondrep/features/sync/workout_restore_feed.dart';
import 'package:beyondrep/features/sync/workout_review_choices.dart';
import 'package:beyondrep/features/workouts/domain/activity.dart';

import '../support/fake_account_auth.dart';

const workout = '00000000-0000-4000-8000-000000006701';
const epoch = '00000000-0000-4000-8000-000000006702';

WorkoutConflictCandidate candidate({
  bool localOnly = false,
  bool deleted = false,
  bool orphaned = false,
  bool skippedDeletion = false,
  int? feel,
  String? note,
}) => WorkoutConflictCandidate(
  workoutUuid: workout,
  name: deleted ? 'Deleted workout' : 'Row',
  localRevision: 1,
  deletedLocally: deleted,
  hasLocalWorkout: !orphaned,
  exerciseCount: deleted ? 0 : 1,
  setCount: deleted ? 0 : 2,
  canKeepLocalOnly: localOnly,
  canDismissMissing: orphaned,
  skippedDeletion: skippedDeletion,
  feel: feel,
  note: note,
);

WorkoutRemoteReview review({
  bool present = false,
  bool deleted = false,
  int? feel,
  String? note,
}) => WorkoutRemoteReview(
  cursorEpoch: epoch,
  change: !present
      ? null
      : RemoteWorkoutChange(
          workoutId: workout,
          serverRevision: 2,
          changeSeq: 3,
          deleted: deleted,
          snapshot: deleted
              ? null
              : RemoteWorkoutSnapshot(
                  origin: WorkoutOrigin.phone,
                  uuid: workout,
                  name: 'Cloud row',
                  startedAtUtc: DateTime.utc(2026, 10, 20),
                  completedAtUtc: DateTime.utc(2026, 10, 20, 1),
                  originalOffsetMinutes: 330,
                  exercises: const [],
                  sets: const [],
                  feel: feel,
                  note: note,
                ),
        ),
);

class _ReviewOnly implements WorkoutConflictResolutionService {
  _ReviewOnly(this.remote);
  final WorkoutRemoteReview remote;

  @override
  Future<WorkoutRemoteReview> review(String workoutUuid) async => remote;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('the review dialog on the page shows the note difference', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final bound = FakeBoundAccountStore()..saved = accountA;
    final auth = controller(api, bound);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutConflictCandidatesProvider.overrideWithValue([
            candidate(note: 'Knee felt tight'),
          ]),
          workoutRestoreCursorProvider.overrideWithValue(null),
          workoutConflictResolutionProvider.overrideWithValue(
            _ReviewOnly(review(present: true, note: 'Great session')),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const WorkoutConflictReviewPage(),
        ),
      ),
    );
    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Resolve workout conflict'), findsOneWidget);
    expect(find.textContaining('Knee felt tight'), findsOneWidget);
    expect(find.textContaining('Great session'), findsOneWidget);
  });

  Future<List<WorkoutResolutionAction>> showChoices(
    WidgetTester tester, {
    required WorkoutConflictCandidate local,
    required WorkoutRemoteReview cloud,
  }) async {
    final picked = <WorkoutResolutionAction>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkoutReviewChoices(
            candidate: local,
            remote: cloud,
            onSelect: picked.add,
          ),
        ),
      ),
    );
    return picked;
  }

  testWidgets('never-sent blocked workout offers local-only, not retry', (
    tester,
  ) async {
    final picked = await showChoices(
      tester,
      local: candidate(localOnly: true),
      cloud: review(),
    );
    expect(find.text('Keep on this device only'), findsOneWidget);
    expect(find.text('Retry this device'), findsNothing);
    expect(find.text('Use cloud copy'), findsNothing);
    await tester.tap(find.text('Keep on this device only'));
    expect(picked, [WorkoutResolutionAction.keepLocalOnly]);
  });

  testWidgets('skipped cloud deletion warns before reuploading a missing row', (
    tester,
  ) async {
    final local = candidate(skippedDeletion: true);
    final missing = review();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              WorkoutReviewDeletionHint(candidate: local, remote: missing),
              WorkoutReviewChoices(
                candidate: local,
                remote: missing,
                onSelect: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      find.textContaining('previously deleted in the cloud'),
      findsOneWidget,
    );
    expect(find.text('Retry this device'), findsOneWidget);
  });

  testWidgets('deletion hint hidden if no skipped tombstone or cloud exists', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              WorkoutReviewDeletionHint(
                candidate: candidate(),
                remote: review(),
              ),
              WorkoutReviewDeletionHint(
                candidate: candidate(skippedDeletion: true),
                remote: review(present: true),
              ),
            ],
          ),
        ),
      ),
    );
    expect(
      find.textContaining('previously deleted in the cloud'),
      findsNothing,
    );
  });

  testWidgets('review with live cloud copy offers explicit winner', (
    tester,
  ) async {
    await showChoices(tester, local: candidate(), cloud: review(present: true));
    expect(find.text('Use cloud copy'), findsOneWidget);
    expect(find.text('Retry this device'), findsOneWidget);
    expect(find.text('Keep on this device only'), findsNothing);
  });

  testWidgets('cloud deletion is permanent and cannot be retried locally', (
    tester,
  ) async {
    await showChoices(
      tester,
      local: candidate(),
      cloud: review(present: true, deleted: true),
    );
    expect(find.text('Accept permanent cloud deletion'), findsOneWidget);
    expect(find.text('Retry this device'), findsNothing);
  });

  testWidgets('local tombstone never offers cloud resurrection', (
    tester,
  ) async {
    await showChoices(
      tester,
      local: candidate(deleted: true),
      cloud: review(present: true),
    );
    expect(find.text('Use cloud copy'), findsNothing);
    expect(find.text('Complete deletion'), findsOneWidget);
  });

  testWidgets('orphaned skipped workout can be dismissed after lookup', (
    tester,
  ) async {
    final picked = await showChoices(
      tester,
      local: candidate(orphaned: true),
      cloud: review(),
    );
    expect(find.text('Dismiss unavailable workout'), findsOneWidget);
    expect(find.text('Retry this device'), findsNothing);
    expect(find.text('Keep on this device only'), findsNothing);
    await tester.tap(find.text('Dismiss unavailable workout'));
    expect(picked, [WorkoutResolutionAction.dismissMissing]);
  });

  testWidgets('orphan dismissal disappears when cloud workout is present', (
    tester,
  ) async {
    await showChoices(
      tester,
      local: candidate(orphaned: true),
      cloud: review(present: true),
    );
    expect(find.text('Dismiss unavailable workout'), findsNothing);
    expect(find.text('Use cloud copy'), findsOneWidget);
  });

  test('an unknown failure says it could not verify the cloud workout', () {
    expect(
      workoutReviewFailureMessage(StateError('network')),
      "Couldn't verify the cloud workout. No changes were made; check your "
      'sign-in and connection.',
    );
    expect(
      workoutReviewFailureMessage(const RestoreImportException('other')),
      "This conflict couldn't be resolved safely. Your workout was not "
      'changed.',
    );
  });

  test('contract failures have actionable explanations', () {
    expect(
      workoutReviewFailureMessage(
        const RestoreImportException('resolution_upload_pending'),
      ),
      contains('pending'),
    );
    expect(
      workoutReviewFailureMessage(
        const RestoreImportException('resolution_stale_skip'),
      ),
      contains('changed'),
    );
    expect(
      workoutReviewFailureMessage(
        const RestoreImportException('resolution_invalid_snapshot'),
      ),
      contains('cannot be uploaded'),
    );
    expect(
      workoutReviewFailureMessage(
        const RestoreImportException('resolution_epoch_changed'),
      ),
      contains('restore version'),
    );
  });

  testWidgets('review page survives sign-out without reading account store', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final bound = FakeBoundAccountStore()..saved = accountA;
    final auth = controller(api, bound);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutConflictCandidatesProvider.overrideWithValue(const []),
          workoutRestoreCursorProvider.overrideWithValue(null),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const WorkoutConflictReviewPage(),
        ),
      ),
    );
    expect(
      find.text('No workouts currently need conflict review.'),
      findsOneWidget,
    );
    await auth.signOut();
    await tester.pumpAndSettle();
    expect(find.textContaining('Signed out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('review page exposes blocked restore and no false clear', (
    tester,
  ) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final bound = FakeBoundAccountStore()..saved = accountA;
    final auth = controller(api, bound);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutConflictCandidatesProvider.overrideWithValue(const []),
          workoutRestoreCursorProvider.overrideWithValue(
            const WorkoutRestoreCursor(
              epoch: epoch,
              nextCursor: 3,
              blockedCode: 'duplicate_remote_sequence',
            ),
          ),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: const WorkoutConflictReviewPage(),
        ),
      ),
    );
    expect(find.text('Cloud restore paused'), findsOneWidget);
    expect(find.text('Retry restore'), findsOneWidget);
  });

  group('rating in conflict review', () {
    Future<void> pump(
      WidgetTester tester,
      WorkoutConflictCandidate local,
      WorkoutRemoteReview cloud,
    ) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WorkoutConflictRatings(candidate: local, remote: cloud),
        ),
      ),
    );

    testWidgets('review shows a note difference', (tester) async {
      await pump(
        tester,
        candidate(note: 'Knee felt tight'),
        review(present: true, note: 'Great session'),
      );
      expect(find.textContaining('Knee felt tight'), findsOneWidget);
      expect(find.textContaining('Great session'), findsOneWidget);
      expect(find.textContaining('This device'), findsOneWidget);
      expect(find.textContaining('Cloud'), findsOneWidget);
    });

    testWidgets('review shows feel per version', (tester) async {
      await pump(tester, candidate(feel: 7), review(present: true, feel: 9));
      expect(find.textContaining('Felt 7/10'), findsOneWidget);
      expect(find.textContaining('Felt 9/10'), findsOneWidget);
    });

    testWidgets('no feel or note shows nothing extra', (tester) async {
      await pump(tester, candidate(), review(present: true));
      expect(find.textContaining('Felt'), findsNothing);
      expect(find.textContaining('Note'), findsNothing);
      expect(find.textContaining('0/10'), findsNothing);
      expect(find.byType(Text), findsNothing);
    });

    testWidgets('only the version with a rating shows one', (tester) async {
      await pump(tester, candidate(feel: 4), review(present: true));
      expect(find.textContaining('Felt 4/10'), findsOneWidget);
      expect(find.textContaining('Cloud'), findsNothing);
    });
  });

  test('an activity copy is summarised without exercise or set counts', () {
    const run = ActivitySummary(
      kind: ActivityKind.run,
      indoor: false,
      distanceMeters: 5200,
      movingSeconds: 1800,
    );
    final text = activityConflictSummary('Outdoor run', run);
    expect(text, 'Outdoor run (Run, 5.20 km, 30:00)');
    expect(text, isNot(contains('exercises')));
    const sport = ActivitySummary(kind: ActivityKind.tennis, indoor: true);
    expect(activityConflictSummary('Tennis', sport), 'Tennis (Tennis, —, —)');
  });
}
