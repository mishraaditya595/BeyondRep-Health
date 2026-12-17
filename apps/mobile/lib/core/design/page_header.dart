import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme_controller.dart';
import 'beyondrep_theme.dart';
import 'dot_number.dart';

/// Prototype `.app-topbar`: large title, theme switch and avatar.
class PageHeader extends ConsumerWidget {
  const PageHeader({required this.title, this.actions = const [], super.key});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Text(title, style: theme.textTheme.headlineLarge)],
          ),
        ),
        for (final action in actions) ...[action, const SizedBox(width: 8)],
        SquareButton(
          tooltip: dark ? 'Use light mode' : 'Use dark mode',
          onPressed: () => ref
              .read(themeControllerProvider.notifier)
              .toggle(theme.brightness),
          child: Icon(
            dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            size: 20,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: dark
                ? BeyondRepPalette.copper
                : BeyondRepPalette.accentSoftLight,
            border: dark
                ? null
                : Border.all(color: BeyondRepPalette.lightBorder),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            'A',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w900,
              color: dark
                  ? BeyondRepPalette.heroDark
                  : BeyondRepPalette.accentTextLight,
            ),
          ),
        ),
      ],
    );
  }
}

class SquareButton extends StatelessWidget {
  const SquareButton({
    required this.tooltip,
    required this.onPressed,
    required this.child,
    super.key,
  });

  final String tooltip;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: theme.colorScheme.outline),
          borderRadius: BorderRadius.circular(16),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed,
          child: SizedBox(width: 48, height: 48, child: Center(child: child)),
        ),
      ),
    );
  }
}

/// Prototype `.list-card`: glyph box, title and subtitle, optional trailing.
class NsListCard extends StatelessWidget {
  const NsListCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.action,
    this.thumbnail,
    this.trailing,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// A picture (for example an exercise drawing, about 44 dp) in place of the
  /// glyph box, or after [action] when there is one.
  final Widget? thumbnail;

  /// A control (for example a star button) in the leading position in place
  /// of the glyph box; [icon] is not shown. It gets a 48 dp slot.
  final Widget? action;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = theme.mutedColor;
    // Beside the 48 dp action the picture would squeeze the text at large
    // type, so it gives way.
    final thumbnail =
        action != null && MediaQuery.textScalerOf(context).scale(1) > 1.5
        ? null
        : this.thumbnail;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              if (action case final leading?) ...[
                Semantics(
                  container: true, // not merged into the card's label
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(child: leading),
                  ),
                ),
                const SizedBox(width: 8),
                if (thumbnail case final picture?) ...[
                  picture,
                  const SizedBox(width: 12),
                ],
              ] else if (thumbnail case final picture?) ...[
                picture,
                const SizedBox(width: 14),
              ] else ...[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: dark
                        ? BeyondRepPalette.accentSoftDark
                        : BeyondRepPalette.accentSoftLight,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, size: 20, color: theme.colorScheme.primary),
                ),
                const SizedBox(width: 14),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ],
                ),
              ),
              // A tag at large text must not take the whole row from the title.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * 0.3,
                ),
                child:
                    trailing ??
                    (onTap == null
                        ? const SizedBox.shrink()
                        : Icon(Icons.chevron_right, color: muted)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Slim list row for long pick lists: small glyph box (or [action]), title,
/// optional subtitle and trailing, at least 56 dp tall and growing with text scale.
class NsListRow extends StatelessWidget {
  const NsListRow({
    this.icon,
    this.leading,
    required this.title,
    required this.subtitle,
    this.action,
    this.thumbnail,
    this.trailing,
    this.onTap,
    this.selected,
    this.customSemanticsActions,
    super.key,
  }) : assert(
         (icon == null) != (leading == null),
         'give exactly one of icon and leading',
       );

  /// Key of the 48 dp slot that holds [action].
  @visibleForTesting
  static const actionSlotKey = ValueKey('nsListRowActionSlot');

  final IconData? icon;

  /// Replaces the glyph box (for example a set number).
  final Widget? leading;
  final String title;
  final String subtitle;

  /// A control (for example a star button) shown in the leading position in
  /// place of the glyph box, outside the row's tap target and with its own
  /// semantics. It gets a 48 dp slot and [icon] is not shown.
  final Widget? action;

  /// A picture (for example an exercise drawing, 40 dp so the row stays 56 dp): it replaces the
  /// glyph box, or follows [leading] or [action].
  final Widget? thumbnail;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Null for a row that is not selectable; otherwise the tick state that
  /// screen readers announce.
  final bool? selected;

  /// Screen reader actions (for example Move up) carried by the row's own
  /// node, next to its label.
  final Map<CustomSemanticsAction, VoidCallback>? customSemanticsActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final rowAction = action;
    final text = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              // A picture narrows the text; one line keeps the row compact.
              maxLines: thumbnail == null ? null : 1,
              overflow: thumbnail == null ? null : TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.mutedColor,
              ),
            ),
        ],
      ),
    );
    final border = BoxDecoration(
      border: Border(
        bottom: BorderSide(
          color: theme.colorScheme.outline.withValues(alpha: .5),
        ),
      ),
    );
    if (rowAction == null) {
      return Semantics(
        container: true,
        button: onTap != null,
        selected: selected,
        customSemanticsActions: customSemanticsActions,
        child: InkWell(
          onTap: onTap,
          child: DecoratedBox(
            decoration: border,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    if (leading != null) ...[
                      leading!,
                      if (thumbnail case final picture?) ...[
                        const SizedBox(width: 10),
                        picture,
                      ],
                    ] else if (thumbnail case final picture?)
                      picture
                    else
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: dark
                              ? BeyondRepPalette.accentSoftDark
                              : BeyondRepPalette.accentSoftLight,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          icon,
                          size: 18,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    const SizedBox(width: 12),
                    text,
                    ?trailing,
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    // The action takes the glyph box's place (12 + 48 dp = 16 + 32 + 12 dp),
    // so the title starts where it does without one. The tap target is split:
    // the main InkWell keeps the full row height beside the action slot.
    return Semantics(
      container: true,
      button: onTap != null,
      selected: selected,
      customSemanticsActions: customSemanticsActions,
      child: DecoratedBox(
        decoration: border,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Semantics(
                container: true,
                child: ConstrainedBox(
                  key: actionSlotKey,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  child: Center(child: rowAction),
                ),
              ),
            ),
            Expanded(
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: Center(
                    heightFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(0, 8, 16, 8),
                      child: Row(
                        children: [
                          if (thumbnail case final picture?) ...[
                            picture,
                            const SizedBox(width: 12),
                          ],
                          text,
                          ?trailing,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Prototype `.tag` pill. [warning] uses the prototype amber tokens for
/// states that need attention (for example a workout not synced).
class NsTag extends StatelessWidget {
  const NsTag(this.label, {this.warning = false, this.dotPrefix, super.key});

  final String label;
  final bool warning;

  /// Draws this leading part of [label] (for example `PR`) as a dot-matrix
  /// number; the spoken label stays the whole [label].
  final String? dotPrefix;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w800,
      color: warning
          ? (dark ? BeyondRepPalette.amberDark : BeyondRepPalette.amberLight)
          : (dark ? BeyondRepPalette.copper : BeyondRepPalette.accentTextLight),
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: warning
            ? (dark
                  ? BeyondRepPalette.amberSoftDark
                  : BeyondRepPalette.amberSoftLight)
            : (dark
                  ? BeyondRepPalette.accentSoftDark
                  : BeyondRepPalette.accentSoftLight),
        borderRadius: BorderRadius.circular(99),
      ),
      child:
          dotPrefix == null ||
              !label.startsWith(dotPrefix!) ||
              MediaQuery.textScalerOf(context).scale(40) / 40 > 1.3
          ? Text(label, style: style)
          : Semantics(
              label: label,
              excludeSemantics: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NsDotNumber(dotPrefix!, dotSize: 1.5, color: style.color),
                  Text(label.substring(dotPrefix!.length), style: style),
                ],
              ),
            ),
    );
  }
}

/// Prototype `.insight-card`: tinted card with a mark, text and optional action.
class InsightCard extends StatelessWidget {
  const InsightCard({
    required this.icon,
    required this.text,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final InlineSpan text;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A second, quieter action ("Not now"). With it the actions sit under the
  /// text, start-aligned with it, so two buttons never squeeze the words at
  /// large text sizes.
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  /// Makes the whole card tappable, with ink on the card's own colour.
  final VoidCallback? onTap;

  static const _markSize = 30.0;
  static const _markGap = 12.0;
  static const _actionPadding = 12.0;

  /// Two-action buttons: the default 48 dp hit area, narrower side padding.
  static final _actionStyle = TextButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: _actionPadding),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final mark = Container(
      width: _markSize,
      height: _markSize,
      decoration: BoxDecoration(
        color: dark
            ? BeyondRepPalette.sleepSoftDark
            : BeyondRepPalette.sleepSoftLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        icon,
        size: 16,
        color: dark ? BeyondRepPalette.sleepDark : BeyondRepPalette.sleepLight,
      ),
    );
    final message = Expanded(
      child: Text.rich(
        text,
        style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
      ),
    );
    final background = dark
        ? BeyondRepPalette.darkSoft
        : BeyondRepPalette.lightSoft;
    // At very large text a lone action goes under the message, as with two.
    final stacked =
        secondaryActionLabel != null ||
        (actionLabel != null && MediaQuery.textScalerOf(context).scale(1) > 2);
    final content = !stacked
        ? Row(
            children: [
              mark,
              const SizedBox(width: _markGap),
              message,
              if (actionLabel != null)
                TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  mark,
                  const SizedBox(width: _markGap),
                  message,
                ],
              ),
              // Labels line up with the message text: the button's own padding
              // supplies the last part of the mark + gap indent.
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: _markSize + _markGap - _actionPadding,
                ),
                child: Wrap(
                  children: [
                    if (actionLabel != null)
                      TextButton(
                        style: _actionStyle,
                        onPressed: onAction,
                        child: Text(actionLabel!),
                      ),
                    if (secondaryActionLabel != null)
                      TextButton(
                        style: _actionStyle,
                        onPressed: onSecondaryAction,
                        child: Text(secondaryActionLabel!),
                      ),
                  ],
                ),
              ),
            ],
          );
    final padding = EdgeInsets.fromLTRB(15, 14, 15, stacked ? 2 : 14);
    if (onTap == null) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(22),
        ),
        child: content,
      );
    }
    return Material(
      color: background,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: content),
      ),
    );
  }
}

/// Prototype `.back-button`: rounded-square back control for sub-page app bars.
class NsBackButton extends StatelessWidget {
  const NsBackButton({this.onPressed, super.key});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: BackButton(
          onPressed: onPressed,
          style: IconButton.styleFrom(
            fixedSize: const Size(44, 44),
            backgroundColor: scheme.surface,
            foregroundColor: scheme.onSurface,
            side: BorderSide(color: scheme.outline),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
      ),
    );
  }
}
