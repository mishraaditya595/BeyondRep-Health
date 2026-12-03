import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/features/watch/application/live_watch_workout.dart';
import 'package:beyondrep/features/watch/domain/live_watch_workout.dart';
import 'package:beyondrep/features/watch/widgets/live_watch_workout_card.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Fixed extends LiveWatchWorkoutController {
  @override
  LiveWatchState build() => LiveWatchState(
    stale: true,
    workout: LiveWatchWorkout(
      sessionId: 's',
      messageId: 'm',
      sentAt: DateTime.utc(2026, 11, 24, 8),
      name: 'Synthetic push day',
      status: 'in_progress',
      startedAt: DateTime.utc(2026, 11, 24, 8),
      lastSequence: 1,
      exercises: const [],
    ),
  );
}

void main() {
  testWidgets('the card fits 2x text at 320 dp and keeps its Open button', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [liveWatchWorkoutProvider.overrideWith(_Fixed.new)],
        child: MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: LiveWatchWorkoutCard()),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Workout on your watch'), findsOneWidget);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [liveWatchWorkoutProvider.overrideWith(_Fixed.new)],
        child: const MaterialApp(home: Scaffold(body: LiveWatchWorkoutCard())),
      ),
    );
    debugDefaultTargetPlatformOverride = null;
    expect(find.text('Workout on your Apple Watch'), findsOneWidget);
  });
}
