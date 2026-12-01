import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'metric_colors.dart';
import 'page_header.dart';

/// A button on an [NsActionCard].
class NsActionCardButton {
  const NsActionCardButton(
    this.label,
    this.onPressed, {
    this.icon,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Replaces the round primary's default "<label> <title>" name, for when
  /// the label is already part of the title.
  final String? semanticsLabel;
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.metricColor(metric);
    final large = MediaQuery.textScalerOf(context).scale(1) >= 1.6;
    final primary = this.primary;
    final primaryName = primary?.semanticsLabel ?? '${primary?.label} $title';

    Widget labelled(Widget child) => semanticsLabel == null
        ? child
        : Semantics(
            container: true,
            label: semanticsLabel,
            excludeSemantics: true,
            button: onTap != null,
            onTap: onTap,
            child: child,
          );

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
                  child: FilledButton(
                    onPressed: primary.onPressed,
                    style: FilledButton.styleFrom(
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
        ],
      ),
    );

    if (onTap != null) {
      body = InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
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
            child: FilledButton.icon(
              onPressed: primary.onPressed,
              style: FilledButton.styleFrom(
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
