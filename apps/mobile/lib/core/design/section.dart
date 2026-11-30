import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {this.action, this.onAction, super.key});

  final String title;
  final String? action;

  /// Makes the [action] label a 48 dp tap target.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.5,
              ),
            ),
          ),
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
