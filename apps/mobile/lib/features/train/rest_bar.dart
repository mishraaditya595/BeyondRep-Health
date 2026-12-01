import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/design/beyondrep_theme.dart';
import '../workouts/domain/live_workout_engine.dart';

/// Rest countdown bar at the bottom of the logger, with -15 s, +15 s and Skip.
/// Display-only clock: the persisted UTC deadline is the source of truth.
/// Ticker runs only while visible and while a countdown is active.
class RestBar extends StatefulWidget {
  const RestBar({
    required this.checkpoint,
    required this.enabled,
    required this.onSetRemaining,
    required this.onSkip,
    this.nowUtc,
    super.key,
  });

  final WorkoutRecoveryCheckpoint checkpoint;

  /// False while the workout is paused or a save is running.
  final bool enabled;

  /// Restart rest with this many seconds left. 0 means clear it.
  final void Function(int seconds) onSetRemaining;
  final VoidCallback onSkip;

  /// Injected only for deterministic countdown tests.
  final DateTime Function()? nowUtc;

  @override
  State<RestBar> createState() => _RestBarState();
}

class _RestBarState extends State<RestBar> with WidgetsBindingObserver {
  Timer? _ticker;
  late DateTime _now;

  DateTime _clock() => widget.nowUtc?.call() ?? DateTime.now().toUtc();
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _now = _clock();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant RestBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _now = _clock();
    _syncTicker();
  }

  void _syncTicker() {
    final deadline = widget.checkpoint.restDeadlineUtcMs;
    final shouldTick =
        _foreground &&
        widget.checkpoint.restStatus == RestTimerStatus.running &&
        deadline != null &&
        deadline > _now.millisecondsSinceEpoch;
    if (!shouldTick) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = _clock());
      // The checkpoint can be replaced while this periodic timer is active.
      // Never retain the deadline captured when the ticker was started.
      final currentDeadline = widget.checkpoint.restDeadlineUtcMs;
      if (currentDeadline == null ||
          _now.millisecondsSinceEpoch >= currentDeadline) {
        _ticker?.cancel();
        _ticker = null;
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      setState(() => _now = _clock());
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.checkpoint;
    final active = data.restStatus == RestTimerStatus.running;
    final paused = data.restStatus == RestTimerStatus.paused;
    if (!active && !paused) return const SizedBox.shrink();
    final remainingMs = active
        ? ((data.restDeadlineUtcMs ?? 0) - _now.millisecondsSinceEpoch)
        : (data.restRemainingMsWhenPaused ?? 0);
    final seconds = remainingMs <= 0 ? 0 : (remainingMs / 1000).ceil();
    final clock =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
    final complete = active && seconds == 0;
    final theme = Theme.of(context);
    void change(int delta) =>
        widget.onSetRemaining((seconds + delta).clamp(0, maxRestSeconds));
    return Material(
      key: const Key('rest-bar'),
      elevation: 8,
      shadowColor: BeyondRepPalette.navShadow.withValues(alpha: .54),
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.colorScheme.outline),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            Semantics(
              label: complete
                  ? 'Rest done'
                  : paused
                  ? 'Rest paused $clock'
                  : 'Rest $clock',
              excludeSemantics: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    clock,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    complete
                        ? 'Rest done'
                        : paused
                        ? 'Rest paused'
                        : 'Rest',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            // The buttons wrap under large text instead of overflowing.
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: widget.enabled ? () => change(-15) : null,
                    child: Semantics(
                      label: '15 seconds less',
                      excludeSemantics: true,
                      child: const Text('−15 s'),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.enabled && seconds < maxRestSeconds
                        ? () => change(15)
                        : null,
                    child: Semantics(
                      label: '15 seconds more',
                      excludeSemantics: true,
                      child: const Text('+15 s'),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.enabled ? widget.onSkip : null,
                    child: const Text('Skip'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
