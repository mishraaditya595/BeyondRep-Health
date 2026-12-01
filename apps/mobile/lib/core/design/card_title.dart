import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

/// Card title with an optional leading widget and, for tappable cards, a
/// quiet chevron. The card owns the tap; [onTap] only decides the chevron.
class NsCardTitle extends StatelessWidget {
  const NsCardTitle(this.title, {this.onTap, this.leading, super.key});

  final String title;
  final VoidCallback? onTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    return Row(
      children: [
        if (leading != null) ...[leading!, const SizedBox(width: 8)],
        Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
        if (onTap != null) ...[
          const SizedBox(width: 8),
          ExcludeSemantics(
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: muted.withValues(alpha: 0.12),
              ),
              child: Icon(Icons.chevron_right, size: 18, color: muted),
            ),
          ),
        ],
      ],
    );
  }
}
