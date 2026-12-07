import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/page_header.dart';
import 'package:beyondrep/features/account/account_auth_provider.dart';
import 'package:beyondrep/features/sync/workout_conflict_resolution.dart';
import 'package:beyondrep/features/sync/workout_conflict_review_page.dart';
import 'package:beyondrep/features/sync/objectbox_workout_restore_importer.dart';

import '../support/fake_account_auth.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    WorkoutRestoreCursor? cursor,
    Brightness brightness = Brightness.light,
    double textScale = 1,
  }) async {
    final api = FakeAuthApi()..sessionId = accountA;
    final auth = controller(api, FakeBoundAccountStore()..saved = accountA);
    addTearDown(auth.dispose);
    addTearDown(api.dispose);
    await auth.restore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountAuthControllerProvider.overrideWithValue(auth),
          workoutConflictCandidatesProvider.overrideWithValue(const []),
          workoutRestoreCursorProvider.overrideWithValue(cursor),
        ],
        child: MaterialApp(
          theme: BeyondRepTheme.build(brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const WorkoutConflictReviewPage(),
        ),
      ),
    );
  }

  testWidgets('the app bar carries the kit back button', (tester) async {
    await pump(tester);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(NsBackButton),
      ),
      findsOneWidget,
    );
    expect(find.text('Sync conflicts'), findsOneWidget);
  });

  testWidgets('the paused card title is titleMedium without bold', (
    tester,
  ) async {
    await pump(
      tester,
      cursor: const WorkoutRestoreCursor(
        epoch: '00000000-0000-4000-8000-000000006702',
        nextCursor: 3,
        blockedCode: 'duplicate_remote_sequence',
      ),
    );
    final title = tester.widget<Text>(find.text('Cloud restore paused'));
    final theme = Theme.of(tester.element(find.text('Cloud restore paused')));
    expect(title.style, theme.textTheme.titleMedium);
  });

  testWidgets('the paused card says an older build may be the cause', (
    tester,
  ) async {
    await pump(
      tester,
      cursor: const WorkoutRestoreCursor(
        epoch: '00000000-0000-4000-8000-000000006702',
        nextCursor: 3,
        blockedCode: 'invalid_activity',
      ),
    );
    expect(find.textContaining('Update BeyondRep'), findsOneWidget);
  });

  testWidgets('the empty card says nothing needs review', (tester) async {
    await pump(tester);
    expect(
      find.text('No workouts currently need conflict review.'),
      findsOneWidget,
    );
  });

  for (final brightness in Brightness.values) {
    testWidgets('conflict review fits 2x text at 320x640, ${brightness.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        cursor: const WorkoutRestoreCursor(
          epoch: '00000000-0000-4000-8000-000000006702',
          nextCursor: 3,
          blockedCode: 'duplicate_remote_sequence',
        ),
        brightness: brightness,
        textScale: 2,
      );
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  }
}
