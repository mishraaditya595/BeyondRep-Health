import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.title, {
    this.action,
    this.onAction,
    this.trailing,
    super.key,
  }) : assert(
         trailing == null || action == null,
         'trailing cannot be combined with action',
       );

  final String title;
  final String? action;

  /// Makes the [action] label a 48 dp tap target.
  final VoidCallback? onAction;

  /// A control (for example a more button) at the row end, centred.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: trailing == null
            ? CrossAxisAlignment.baseline
            : CrossAxisAlignment.center,
        textBaseline: trailing == null ? TextBaseline.alphabetic : null,
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleLarge),
            ),
          ),
          ?trailing,
          if (action != null)
            onAction == null
                ? Text(
                    action!,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.mutedColor,
                    ),
                  )
                : TextButton(
                    onPressed: onAction,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                      foregroundColor: theme.mutedColor,
                    ),
                    child: Text(action!),
                  ),
        ],
      ),
    );
  }
}
