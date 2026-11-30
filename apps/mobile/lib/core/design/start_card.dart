import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'dialogs.dart';
import 'page_header.dart';

/// Button style of the full-width Start on a [NsStartCard].
final ButtonStyle nsStartButtonStyle = FilledButton.styleFrom(
  minimumSize: const Size(double.infinity, 48),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
);

/// A workout as a card with its own Start: title, optional tag ("Next"),
/// up to two lines of preview, an optional ⋯ menu and one full-width Start.
/// Lime ([primary]) is for the one workout that is Next; every other Start
/// is a neutral outlined button.
class NsStartCard extends StatelessWidget {
  const NsStartCard({
    required this.title,
    required this.primary,
    required this.startLabel,
    required this.onStart,
    this.preview,
    this.tag,
    this.moreActions = const [],
    this.onMore,
    this.onTap,
    super.key,
  });

  final String title;

  /// One line of exercise names; wraps to two lines at most.
  final String? preview;

  /// Shown beside the title, e.g. "Next".
  final String? tag;
  final bool primary;
  final String startLabel;
  final VoidCallback? onStart;
  final List<NsAction<String>> moreActions;
  final ValueChanged<String>? onMore;

  /// Tapping the card body.
  final VoidCallback? onTap;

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
    final label = tag == null ? title : '$tag, $title';
    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      fontSize: 17,
      fontWeight: FontWeight.w600,
    );
    final icon = const Icon(Icons.play_arrow);
    final start = primary
        ? FilledButton.icon(
            onPressed: onStart,
            style: nsStartButtonStyle,
            icon: icon,
            label: Text(startLabel),
          )
        : OutlinedButton.icon(
            onPressed: onStart,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
            icon: icon,
            label: Text(startLabel),
          );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onTap,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Semantics(
                      label: label,
                      excludeSemantics: true,
                      container: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(title, style: titleStyle),
                                if (tag != null) NsTag(tag!),
                              ],
                            ),
                            if (preview != null && preview!.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                preview!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  color: theme.mutedColor,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (moreActions.isNotEmpty)
                    NsMoreButton(
                      tooltip: 'More for $title',
                      onPressed: () => _openMore(context),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            start,
          ],
        ),
      ),
    );
  }
}
