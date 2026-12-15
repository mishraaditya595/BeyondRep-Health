import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/clock.dart';
import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/page_header.dart';
import '../../../core/units/weight_unit_setting.dart';
import '../application/health_overview.dart';
import '../application/health_summary_controller.dart';
import '../health_format.dart';
import 'health_actions_mixin.dart';
import 'health_connect_card.dart';
import 'today_energy_card.dart';
import 'today_health_tile.dart';
import 'today_health_tiles.dart';

/// Today tab Health section: a Connect card, or one energy line and a grid
/// of sleep, steps, resting HR and weight from the Health overview
/// (no health reads of its own).
class TodayHealthRow extends ConsumerStatefulWidget {
  const TodayHealthRow({super.key});

  @override
  ConsumerState<TodayHealthRow> createState() => _TodayHealthRowState();
}

class _TodayHealthRowState extends ConsumerState<TodayHealthRow>
    with HealthActionsMixin {
  @override
  void onShownOrResumed() {
    if (ref.read(healthSummaryProvider).value is HealthConnected) {
      ref.read(healthOverviewProvider.notifier).refreshIfStale();
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(healthSummaryProvider);
    final state = async.value;
    final loading = async.isLoading;
    if (state == null) {
      if (async.hasError) {
        return InsightCard(
          icon: Icons.favorite_border,
          text: const TextSpan(text: "Couldn't load health."),
          actionLabel: 'Try again',
          onAction: guarded(loading, (c) => c.refresh()),
        );
      }
      return const _Loading();
    }
    return switch (state) {
      HealthNotConnected() => HealthConnectCard(
        availability: state.availability,
        platform: state.platform,
        onAction: guardedConnect(loading),
      ),
      HealthConnected() => _connected(loading),
    };
  }

  Widget _connected(bool summaryLoading) {
    final async = ref.watch(healthOverviewProvider);
    final overview = async.value;
    final busy = summaryLoading || async.isLoading;
    if (overview == null) {
      if (async.hasError) {
        return InsightCard(
          icon: Icons.favorite_border,
          text: const TextSpan(text: "Couldn't read health data."),
          actionLabel: 'Try again',
          onAction: guardedOverview(busy, (c) => c.refresh()),
        );
      }
      return const _Loading();
    }
    final use24h = MediaQuery.alwaysUse24HourFormatOf(context);
    final now = ref.watch(localNowProvider);
    final today = currentEnergy(overview, now);
    final tiles = [
      sleepTile(overview, use24h: use24h),
      stepsTile(overview, use24h: use24h),
      restingHrTile(overview),
      weightTile(overview, unit: ref.watch(weightUnitProvider)),
    ];
    final theme = Theme.of(context);
    final narrow =
        MediaQuery.textScalerOf(context).scale(1) >= 1.6 ||
        MediaQuery.sizeOf(context).width < 360;
    Widget tile(TodayTile t) => _tile(t, busy);
    final energy = today?.energy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (energy != null) ...[
          TodayEnergyCard(energy: energy, onTap: () => context.push('/health')),
          const SizedBox(height: 10),
        ],
        if (narrow)
          for (final (i, t) in tiles.indexed) ...[
            if (i > 0) const SizedBox(height: 10),
            tile(t),
          ]
        else
          for (var i = 0; i < tiles.length; i += 2) ...[
            if (i > 0) const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tile(tiles[i])),
                  const SizedBox(width: 10),
                  Expanded(child: tile(tiles[i + 1])),
                ],
              ),
            ),
          ],
        const SizedBox(height: 10),
        Text(
          _footer(overview),
          style: theme.textTheme.bodySmall?.copyWith(color: theme.mutedColor),
        ),
      ],
    );
  }

  Widget _tile(TodayTile t, bool busy) => TodayHealthTile(
    t,
    onTap: t.route != null
        ? () => context.push(t.route!)
        : _actionFor(t.gap, busy),
  );

  /// Not allowed -> Manage, Couldn't read -> Try again, never requested ->
  /// "From Apple Health", plus the device when sleep and steps both came from
  /// one source that is not the platform itself.
  String _footer(HealthOverview o) {
    final platform = healthPlatformName(o.platform);
    final sleep = switch (o.sleep) {
      SectionData(:final value) => value.lastNight.source,
      _ => null,
    };
    final steps = switch (o.activity) {
      SectionData(:final value) => value.stepsSource,
      _ => null,
    };
    return sleep != null && sleep == steps && sleep != platform
        ? 'From $platform · $sleep'
        : 'From $platform';
  }

  /// Allow more data; none otherwise.
  VoidCallback? _actionFor(MetricGap? gap, bool busy) => switch (gap) {
    MetricGap.notAllowed => guarded(busy, (c) => c.manage()),
    MetricGap.failed => guardedOverview(busy, (c) => c.refresh()),
    MetricGap.needsAccess => guardedOverview(
      busy,
      (c) => c.requestMoreAccess(),
    ),
    _ => null,
  };
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(16),
      child: CircularProgressIndicator(),
    ),
  );
}
