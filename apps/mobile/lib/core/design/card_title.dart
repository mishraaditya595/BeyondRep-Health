import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

/// Card title with, for tappable cards, a quiet chevron. The card owns the tap; [onTap] only decides the chevron.
class NsCardTitle extends StatelessWidget {
  const NsCardTitle(this.title, {this.onTap, super.key});

  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
        if (onTap != null) ...[const SizedBox(width: 8), const NsCardChevron()],
      ],
    );
  }
}

/// The quiet 24 dp chevron circle of a tappable card.
class NsCardChevron extends StatelessWidget {
  const NsCardChevron({super.key});

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).mutedColor;
    return ExcludeSemantics(
      child: Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: muted.withValues(alpha: 0.12),
        ),
        child: Icon(Icons.chevron_right, size: 18, color: muted),
      ),
    );
  }
}
