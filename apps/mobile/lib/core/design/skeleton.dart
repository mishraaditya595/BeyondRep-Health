import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

/// Loading placeholder for tab pages. Static: no shimmer, for reduced motion
/// and low-end Android.
class NsSkeletonCard extends StatelessWidget {
  const NsSkeletonCard({this.height = 96, super.key});

  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Card(
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.topLeft,
              child: FractionallySizedBox(
                widthFactor: 0.4,
                child: Container(
                  height: 14,
                  decoration: BoxDecoration(
                    color: theme.mutedColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
