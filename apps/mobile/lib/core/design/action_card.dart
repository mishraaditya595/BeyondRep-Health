import 'package:flutter/semantics.dart';
import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'dialogs.dart';
import 'metric_colors.dart';
import 'page_header.dart';

/// A button on an [NsActionCard].
class NsActionCardButton {
  const NsActionCardButton(
    this.label,
    this.onPressed, {
    this.icon,
    this.semanticsLabel,
    this.filled = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Replaces the round primary's default "<label> <title>" name, for when
  /// the label is already part of the title.
  final String? semanticsLabel;

  /// False draws the primary as an outline, for a card that is not the next
  /// step.
  final bool filled;
}

/// One workout or next step: a metric-coloured icon circle, text and a round
/// primary action. At large text sizes the primary moves under the text.
class NsActionCard extends StatelessWidget {
  const NsActionCard({
    required this.icon,
    required this.metric,
    required this.title,
    this.subtitle,
    this.tag,
    this.primary,
    this.secondary = const [],
    this.onTap,
    this.semanticsLabel,
    this.tapHint,
    this.moreActions = const [],
    this.onMore,
    super.key,
  });

  final IconData icon;
  final NsMetric metric;
  final String title;
  final String? subtitle;
  final String? tag;
  final NsActionCardButton? primary;
  final List<NsActionCardButton> secondary;
  final VoidCallback? onTap;
  final String? semanticsLabel;

  /// Screen reader hint for the body tap.
  final String? tapHint;

  /// Extra actions behind a visible more button (and a long press). Screen
  /// readers also get each one as a custom action.
  final List<NsAction<String>> moreActions;
  final ValueChanged<String>? onMore;

  Future<void> _openMore(BuildContext context) async {
    final value = await showNsActionSheet<String>(
      context,
      title: title,
      actions: moreActions,
    );
    if (value != null) onMore?.call(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasMore = moreActions.isNotEmpty && onMore != null;
    final color = theme.metricColor(metric);
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.6;
    final primary = this.primary;
    final primaryName = primary?.semanticsLabel ?? '${primary?.label} $title';

    Widget labelled(Widget child) {
      if (semanticsLabel == null && tapHint == null && !hasMore) return child;
      // Custom actions and the long press live on the node that carries the
      // label, so a screen reader finds them on the thing it reads out.
      return Semantics(
        container: true,
        label: semanticsLabel,
        hint: tapHint,
        excludeSemantics: semanticsLabel != null,
        button: onTap != null,
        onTap: onTap,
        onLongPress: hasMore ? () => _openMore(context) : null,
        customSemanticsActions: hasMore
            ? {
                for (final action in moreActions)
                  CustomSemanticsAction(label: action.label): () =>
                      onMore!(action.value),
              }
            : null,
        child: child,
      );
    }

    Widget body = Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: labelled(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: 0.16),
                    ),
                    child: Icon(icon, size: 22, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (tag != null) ...[
                          NsTag(tag!),
                          const SizedBox(height: 6),
                        ],
                        Text(title, style: theme.textTheme.titleMedium),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.mutedColor,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (primary != null && !large) ...[
            const SizedBox(width: 12),
            Semantics(
              container: true,
              button: true,
              label: primaryName,
              excludeSemantics: true,
              onTap: primary.onPressed,
              child: Tooltip(
                message: primaryName,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: primary.filled
                      ? FilledButton(
                          onPressed: primary.onPressed,
                          style: FilledButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(48, 48),
                            fixedSize: const Size(48, 48),
                            shape: const CircleBorder(),
                          ),
                          child: Icon(primary.icon ?? Icons.play_arrow),
                        )
                      : OutlinedButton(
                          onPressed: primary.onPressed,
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(48, 48),
                            fixedSize: const Size(48, 48),
                            shape: const CircleBorder(),
                          ),
                          child: Icon(primary.icon ?? Icons.play_arrow),
                        ),
                ),
              ),
            ),
          ],
          if (hasMore)
            NsMoreButton(
              tooltip: 'More actions for $title',
              onPressed: () => _openMore(context),
            ),
        ],
      ),
    );

    if (onTap != null || hasMore) {
      body = InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        onLongPress: hasMore ? () => _openMore(context) : null,
        child: body,
      );
    }

    final extras = <Widget>[
      if (primary != null && large)
        SizedBox(
          width: double.infinity,
          child: Semantics(
            container: true,
            button: true,
            label: primaryName,
            excludeSemantics: true,
            onTap: primary.onPressed,
            child: primary.filled
                ? FilledButton.icon(
                    onPressed: primary.onPressed,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: Icon(primary.icon ?? Icons.play_arrow),
                    label: Text(primary.label),
                  )
                : OutlinedButton.icon(
                    onPressed: primary.onPressed,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    icon: Icon(primary.icon ?? Icons.play_arrow),
                    label: Text(primary.label),
                  ),
          ),
        ),
      if (secondary.isNotEmpty)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final button in secondary)
              button.icon == null
                  ? OutlinedButton(
                      onPressed: button.onPressed,
                      child: Text(button.label),
                    )
                  : OutlinedButton.icon(
                      onPressed: button.onPressed,
                      icon: Icon(button.icon, size: 18),
                      label: Text(button.label),
                    ),
          ],
        ),
    ];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: extras.isEmpty
          ? body
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                body,
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < extras.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        extras[i],
                      ],
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

/// A short card that jumps to one place: a metric-coloured icon circle and a
/// label. One button for screen readers.
class NsShortcutCard extends StatelessWidget {
  const NsShortcutCard({
    required this.icon,
    required this.metric,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final NsMetric metric;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.metricColor(metric);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: 0.16),
                    ),
                    child: Icon(icon, size: 20, color: color),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(label, style: theme.textTheme.titleMedium),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
