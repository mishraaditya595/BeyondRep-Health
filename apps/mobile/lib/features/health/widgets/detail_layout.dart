import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/beyondrep_theme.dart';
import '../../../core/design/inputs.dart';
import '../../../core/design/layout.dart';
import '../../../core/design/metric_colors.dart';
import '../../../core/design/metric_value.dart';
import '../../../core/design/page_header.dart';
import '../application/health_overview.dart';
import '../application/health_summary_controller.dart';
import '../data/health_reader.dart';
import 'health_card_frame.dart';
import 'metric_unavailable.dart';

/// Shell of a health detail screen: back button, [chips], then [builder] with
/// the signed-in account's overview, or its loading, error or connect-first
/// state. Read fresh and held in memory only.
class HealthDetailScaffold extends ConsumerWidget {
  const HealthDetailScaffold({
    required this.title,
    required this.icon,
    required this.chips,
    required this.builder,
    super.key,
  });

  final String title;
  final IconData icon;
  final Widget chips;
  final Widget Function(HealthOverview overview) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(healthOverviewProvider);
    return Scaffold(
      appBar: AppBar(
        // Opened with go (a link) there is nothing to pop: go to Health.
        leading: NsBackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/health'),
        ),
        title: Text(title),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          navClearedBottomPadding(context),
        ),
        children: [chips, const SizedBox(height: 16), _content(ref, async)],
      ),
    );
  }

  Widget _content(WidgetRef ref, AsyncValue<HealthOverview?> async) {
    final overview = async.value;
    if (overview != null) return builder(overview);
    if (async.hasError) {
      return InsightCard(
        icon: icon,
        text: const TextSpan(text: "Couldn't read health data."),
        actionLabel: 'Try again',
        onAction: () => ref.read(healthOverviewProvider.notifier).refresh(),
      );
    }
    if (async.isLoading) return const DetailLoading();
    return const HealthCaption('Connect health on the Health page first.');
  }
}

/// The panels of a detail screen: one column on a phone; on a wide window the
/// first panel (the chart) takes the main column and the rest sit beside it.
/// [DetailPanel] already spaces itself 12 dp below.
class DetailPanels extends StatelessWidget {
  const DetailPanels({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (!isWideWindow(context) || children.length < 2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    return NsSplitColumns(main: [children.first], side: children.sublist(1));
  }
}

/// The Heart, Activity and Body ranges, in days.
const detailRanges = [(7, '7 days'), (30, '30 days')];

/// One chip per range; [selected] is highlighted.
class DetailRangeChips<T> extends StatelessWidget {
  const DetailRangeChips({
    required this.options,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (value, label) in options)
          NsChip(
            label: label,
            selected: selected == value,
            onSelected: (_) => onSelected(value),
          ),
      ],
    );
  }
}

/// [MetricUnavailable] on a detail screen. As on the overview cards, tapping
/// Not allowed opens Manage and Couldn't read runs [onRetry].
class DetailUnavailable extends ConsumerWidget {
  const DetailUnavailable({
    required this.gap,
    required this.metricName,
    required this.platform,
    required this.onRetry,
    super.key,
  });

  final MetricGap gap;
  final String metricName;
  final HealthPlatformKind platform;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final VoidCallback? onTap = switch (gap) {
      MetricGap.notAllowed =>
        () => ref.read(healthSummaryProvider.notifier).manage(),
      MetricGap.failed => onRetry,
      _ => null,
    };
    final unavailable = MetricUnavailable(
      gap: gap,
      metricName: metricName,
      platform: platform,
      onAction: () =>
          ref.read(healthOverviewProvider.notifier).requestMoreAccess(),
    );
    if (onTap == null) return unavailable;
    return Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: unavailable),
    );
  }
}

/// A metric's [DetailPanel] when its read failed, was declined or never
/// requested.
class DetailGapPanel extends StatelessWidget {
  const DetailGapPanel({
    required this.title,
    required this.gap,
    required this.metricName,
    required this.platform,
    required this.onRetry,
    this.trailing,
    this.footer,
    super.key,
  });

  final String title;
  final String? trailing;

  /// Optional action shown under the unavailable text.
  final Widget? footer;
  final MetricGap gap;
  final String metricName;
  final HealthPlatformKind platform;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => DetailPanel(
    title: title,
    trailing: trailing,
    children: [
      DetailUnavailable(
        gap: gap,
        metricName: metricName,
        platform: platform,
        onRetry: onRetry,
      ),
      ?footer,
    ],
  );
}

/// Optional muted [label], then the value with its unit and an optional
/// trend on one wrapping line.
class DetailHeadline extends StatelessWidget {
  const DetailHeadline(
    this.value, {
    this.label,
    this.unit,
    this.metric,
    this.trend,
    this.size = NsMetricSize.medium,
    super.key,
  });

  final String? value;
  final String? label;
  final String? unit;
  final NsMetric? metric;
  final Widget? trend;
  final NsMetricSize size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = this.label;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.mutedColor,
            ),
          ),
          const SizedBox(height: 2),
        ],
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 8,
          runSpacing: 2,
          children: [
            NsMetricValue(value, unit: unit, metric: metric, size: size),
            if (trend != null)
              Padding(padding: const EdgeInsets.only(bottom: 4), child: trend),
          ],
        ),
      ],
    );
  }
}

/// A [DetailStat]-sized tile whose value could not be read: its [label]
/// over a [DetailUnavailable].
class DetailUnavailableTile extends StatelessWidget {
  const DetailUnavailableTile({
    required this.label,
    required this.gap,
    required this.metricName,
    required this.platform,
    required this.onRetry,
    super.key,
  });

  final String label;
  final MetricGap gap;
  final String metricName;
  final HealthPlatformKind platform;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(color: theme.mutedColor),
        ),
        DetailUnavailable(
          gap: gap,
          metricName: metricName,
          platform: platform,
          onRetry: onRetry,
        ),
      ],
    );
  }
}

class DetailLoading extends StatelessWidget {
  const DetailLoading({super.key});

  @override
  Widget build(BuildContext context) => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: CircularProgressIndicator(),
    ),
  );
}

/// A detail card: optional heading, then [children].
class DetailPanel extends StatelessWidget {
  const DetailPanel({
    required this.children,
    this.title,
    this.trailing,
    this.info,
    super.key,
  });

  final String? title;
  final String? trailing;

  /// Explain button right of [title].
  final Widget? info;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        // Charts and rows stay separate nodes for screen readers.
        semanticContainer: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null) ...[
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            title!,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        ?info,
                      ],
                    ),
                    if (trailing != null) HealthCaption(trailing!),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

const _missing = '—';

/// Label on the left, small value on the right. Without [info] the two share
/// the first line's baseline; with it the value aligns to the label's first
/// line. When the value does not fit beside a minimum-width label it goes
/// under the label, end-aligned.
class DetailRow extends StatelessWidget {
  const DetailRow(
    this.label,
    this.value, {
    this.unit,
    this.metric,
    this.info,
    super.key,
  });

  final String label;
  final String value;
  final String? unit;
  final NsMetric? metric;

  /// Explain button right of [label].
  final Widget? info;

  static const _minLabelWidth = 96.0;
  static const _gap = 12.0;
  static const _infoTarget = 48.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final labelStyle = theme.textTheme.bodyMedium;
    final shown = value == _missing ? null : value;
    final valueWidget = NsMetricValue(
      shown,
      unit: unit,
      metric: metric,
      size: NsMetricSize.small,
    );
    final valueWidth = NsMetricValue.widthOf(
      context,
      shown,
      unit: unit,
      size: NsMetricSize.small,
    );
    final infoWidth = info == null ? 0.0 : _infoTarget;
    final lineHeight = scaler.scale(
      (labelStyle?.fontSize ?? 14) * (labelStyle?.height ?? 1.2),
    );
    final pad = info == null
        ? 0.0
        : math.max(0.0, (_infoTarget - lineHeight) / 2);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final minLabel = _minLabelWidth * (1 + (scaler.scale(1) - 1) / 2);
          final fits =
              minLabel + infoWidth + _gap + valueWidth <= constraints.maxWidth;
          final labelWidget = info == null
              ? Text(label, style: labelStyle)
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Flexible(
                      child: Padding(
                        padding: EdgeInsets.only(top: pad),
                        child: Text(label, style: labelStyle),
                      ),
                    ),
                    info!,
                  ],
                );
          if (!fits) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                labelWidget,
                const SizedBox(height: 2),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: valueWidget,
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: info == null
                ? CrossAxisAlignment.baseline
                : CrossAxisAlignment.start,
            textBaseline: info == null ? TextBaseline.alphabetic : null,
            children: [
              Expanded(child: labelWidget),
              const SizedBox(width: _gap),
              // Capped so a small measuring mismatch wraps the value instead
              // of overflowing; the label keeps its minimum width.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.max(
                    0.0,
                    constraints.maxWidth - minLabel - infoWidth - _gap,
                  ),
                ),
                child: Padding(
                  padding: EdgeInsets.only(top: pad),
                  child: valueWidget,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Muted label over a medium value, optional caption. Label, value and unit
/// read as one phrase; [info] stays its own node.
class DetailStat extends StatelessWidget {
  const DetailStat(
    this.label,
    this.value, {
    this.unit,
    this.metric,
    this.caption,
    this.info,
    super.key,
  });

  final String label;
  final String? value;
  final String? unit;
  final NsMetric? metric;
  final String? caption;

  /// Explain button right of [label].
  final Widget? info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = value == _missing ? null : value;
    final hasUnit = unit != null && unit!.isNotEmpty;
    final phrase = shown == null
        ? '$label, no data'
        : '$label, $shown${hasUnit ? ' $unit' : ''}';
    return Semantics(
      container: true,
      label: phrase,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: ExcludeSemantics(
                  child: Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.mutedColor,
                    ),
                  ),
                ),
              ),
              ?info,
            ],
          ),
          const SizedBox(height: 2),
          ExcludeSemantics(
            child: NsMetricValue(shown, unit: unit, metric: metric),
          ),
          if (caption != null) HealthCaption(caption!),
        ],
      ),
    );
  }
}

/// [children] in a grid of two columns, one when they do not fit.
class DetailPairs extends StatelessWidget {
  const DetailPairs(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => NsResponsiveGrid(
    minItemWidth: 140,
    maxColumns: 2,
    spacing: 10,
    children: children,
  );
}
