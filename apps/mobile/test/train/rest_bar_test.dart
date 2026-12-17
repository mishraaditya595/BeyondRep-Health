import 'package:beyondrep/core/design/beyondrep_theme.dart';
import 'package:beyondrep/core/design/glass.dart';
import 'package:beyondrep/core/design/metric_colors.dart';
import 'package:beyondrep/core/design/metric_value.dart';
import 'package:beyondrep/features/train/rest_bar.dart';
import 'package:beyondrep/features/workouts/domain/live_workout_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final origin = DateTime.utc(2026, 10, 24, 8);

  WorkoutRecoveryCheckpoint running(int seconds, {int revision = 2}) =>
      WorkoutRecoveryCheckpoint(
        sessionUuid: 'session-a',
        checkpointRevision: revision,
        restState: 'running',
        restDeadlineUtcMs: origin
            .add(Duration(seconds: seconds))
            .millisecondsSinceEpoch,
      );

  Widget host(
    WorkoutRecoveryCheckpoint checkpoint, {
    bool enabled = true,
    void Function(int)? onSetRemaining,
    VoidCallback? onSkip,
    DateTime Function()? now,
  }) => MaterialApp(
    theme: BeyondRepTheme.build(Brightness.light),
    home: Scaffold(
      body: RestBar(
        checkpoint: checkpoint,
        enabled: enabled,
        onSetRemaining: onSetRemaining ?? (_) {},
        onSkip: onSkip ?? () {},
        nowUtc: now ?? () => origin,
      ),
    ),
  );

  testWidgets('hidden when no rest is running', (tester) async {
    await tester.pumpWidget(
      host(
        WorkoutRecoveryCheckpoint(
          sessionUuid: 'session-a',
          checkpointRevision: 1,
        ),
      ),
    );
    expect(find.byType(TextButton), findsNothing);
    expect(find.textContaining('Rest'), findsNothing);
  });

  testWidgets('shows the countdown as m:ss and reads as one node "Rest 1:24"', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(running(84)));
    expect(find.text('1:24'), findsOneWidget);
    expect(find.bySemanticsLabel('Rest 1:24'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the semantics label carries the state', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(running(0)));
    expect(find.bySemanticsLabel('Rest done'), findsOneWidget);
    await tester.pumpWidget(
      host(
        WorkoutRecoveryCheckpoint(
          sessionUuid: 'session-a',
          checkpointRevision: 2,
          restState: 'paused',
          restRemainingMsWhenPaused: 84000,
        ),
        enabled: false,
      ),
    );
    expect(find.bySemanticsLabel('Rest paused 1:24'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the adjust buttons read as seconds, and stay tappable', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final asked = <int>[];
    await tester.pumpWidget(host(running(60), onSetRemaining: asked.add));
    expect(find.bySemanticsLabel('15 seconds less'), findsOneWidget);
    expect(find.bySemanticsLabel('15 seconds more'), findsOneWidget);
    expect(find.text('−15 s'), findsOneWidget);
    expect(find.text('+15 s'), findsOneWidget);
    await tester.tap(find.text('+15 s'));
    expect(asked, [75]);
    handle.dispose();
  });

  testWidgets('+15 at 0:05 asks for 20 seconds', (tester) async {
    final asked = <int>[];
    await tester.pumpWidget(host(running(5), onSetRemaining: asked.add));
    await tester.tap(find.text('+15 s'));
    expect(asked, [20]);
  });

  testWidgets('-15 at 0:10 asks for 0 seconds', (tester) async {
    final asked = <int>[];
    await tester.pumpWidget(host(running(10), onSetRemaining: asked.add));
    await tester.tap(find.text('−15 s'));
    expect(asked, [0]);
  });

  testWidgets('-15 at 1:00 asks for 45 seconds', (tester) async {
    final asked = <int>[];
    await tester.pumpWidget(host(running(60), onSetRemaining: asked.add));
    await tester.tap(find.text('−15 s'));
    expect(asked, [45]);
  });

  testWidgets('+15 never asks for more than the longest rest', (tester) async {
    final asked = <int>[];
    await tester.pumpWidget(host(running(1790), onSetRemaining: asked.add));
    await tester.tap(find.text('+15 s'));
    expect(asked, [maxRestSeconds]);
  });

  testWidgets('+15 is disabled at the longest rest', (tester) async {
    final asked = <int>[];
    await tester.pumpWidget(
      host(running(maxRestSeconds), onSetRemaining: asked.add),
    );
    await tester.tap(find.text('+15 s'), warnIfMissed: false);
    expect(asked, isEmpty);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '+15 s'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('Skip calls onSkip', (tester) async {
    var skipped = 0;
    await tester.pumpWidget(host(running(30), onSkip: () => skipped++));
    await tester.tap(find.text('Skip'));
    expect(skipped, 1);
  });

  testWidgets('paused rest says Rest paused and its buttons are disabled', (
    tester,
  ) async {
    final asked = <int>[];
    var skipped = 0;
    await tester.pumpWidget(
      host(
        WorkoutRecoveryCheckpoint(
          sessionUuid: 'session-a',
          checkpointRevision: 2,
          restState: 'paused',
          restRemainingMsWhenPaused: 42000,
        ),
        enabled: false,
        onSetRemaining: asked.add,
        onSkip: () => skipped++,
      ),
    );
    expect(find.text('Rest paused'), findsOneWidget);
    expect(find.text('0:42'), findsOneWidget);
    await tester.tap(find.text('+15 s'), warnIfMissed: false);
    await tester.tap(find.text('Skip'), warnIfMissed: false);
    expect(asked, isEmpty);
    expect(skipped, 0);
  });

  testWidgets('enabled false disables the buttons', (tester) async {
    final asked = <int>[];
    await tester.pumpWidget(
      host(running(30), enabled: false, onSetRemaining: asked.add),
    );
    await tester.tap(find.text('+15 s'), warnIfMissed: false);
    expect(asked, isEmpty);
  });

  testWidgets('ticks down each second and stops at Rest done', (tester) async {
    var clock = origin;
    await tester.pumpWidget(host(running(2), now: () => clock));
    expect(find.text('0:02'), findsOneWidget);
    clock = origin.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:01'), findsOneWidget);
    clock = origin.add(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('Rest done'), findsOneWidget);
  });

  testWidgets(
    'replacing a running rest deadline keeps ticking past the old one',
    (tester) async {
      var clock = origin;
      var checkpoint = running(60);
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          theme: BeyondRepTheme.build(Brightness.light),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, rebuild) {
                update = rebuild;
                return RestBar(
                  checkpoint: checkpoint,
                  enabled: true,
                  nowUtc: () => clock,
                  onSetRemaining: (_) {},
                  onSkip: () {},
                );
              },
            ),
          ),
        ),
      );
      expect(find.text('1:00'), findsOneWidget);

      clock = origin.add(const Duration(seconds: 30));
      await tester.pump(const Duration(seconds: 30));
      expect(find.text('0:30'), findsOneWidget);

      update(
        () => checkpoint = WorkoutRecoveryCheckpoint(
          sessionUuid: 'session-a',
          checkpointRevision: 3,
          restState: 'running',
          restDeadlineUtcMs: clock
              .add(const Duration(seconds: 120))
              .millisecondsSinceEpoch,
        ),
      );
      await tester.pump();
      expect(find.text('2:00'), findsOneWidget);

      // Beyond the original 60 s deadline: an old ticker used to cancel here.
      clock = origin.add(const Duration(seconds: 61));
      await tester.pump(const Duration(seconds: 31));
      expect(find.text('1:29'), findsOneWidget);

      clock = origin.add(const Duration(seconds: 71));
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('1:19'), findsOneWidget);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('rest is a borderless card with the clock in the time colour '
        '(${brightness.name})', (tester) async {
      final theme = BeyondRepTheme.build(brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: RestBar(
              checkpoint: running(84),
              enabled: true,
              onSetRemaining: (_) {},
              onSkip: () {},
              nowUtc: () => origin,
            ),
          ),
        ),
      );
      final material = tester.widget<Material>(
        find.byKey(const Key('rest-bar')),
      );
      final shape = material.shape! as RoundedRectangleBorder;
      expect(shape.side, BorderSide.none);
      expect(shape.borderRadius, BorderRadius.circular(22));
      expect(material.elevation, 0);
      expect(find.byType(NsGlass), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing); // nothing behind it
      final text =
          tester
                  .widget<RichText>(
                    find.descendant(
                      of: find.byType(NsMetricValue),
                      matching: find.byType(RichText),
                    ),
                  )
                  .text
              as TextSpan;
      final root = text.children!.first as TextSpan;
      final clock = root.children!.first as TextSpan;
      expect(clock.text, '1:24');
      expect(clock.style?.color, theme.metricColor(NsMetric.time));
      expect(clock.style?.fontSize, 24);
    });
  }
}
