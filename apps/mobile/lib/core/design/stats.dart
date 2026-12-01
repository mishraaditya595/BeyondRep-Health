import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'info_button.dart';

/// Direction of a [StatTile] trend; colours come from the theme, not the call.
enum NsTrend { up, down, flat }

/// Headline number card ("Volume 12,400 kg ↗ 8% This week").
class StatTile extends StatelessWidget {
  const StatTile({
    required this.label,
    required this.value,
    this.unit,
    this.trend,
    this.trendLabel,
    this.caption,
    this.onTap,
    this.icon,
    this.iconColor,
    this.onInfo,
    this.infoLabel,
    this.minHeight,
    super.key,
  }) : assert(
         onInfo == null || infoLabel != null,
         'infoLabel is required with onInfo',
       );

  final String label;
  final String value;
  final String? unit;
  final NsTrend? trend;
  final String? trendLabel;
  final String? caption;

  /// Shows a chevron and makes the tile tappable.
  final VoidCallback? onTap;

  /// Glyph shown left of the label.
  final IconData? icon;
  final Color? iconColor;

  /// Shows an info button right of the label; [infoLabel] is its semantics.
  final VoidCallback? onInfo;
  final String? infoLabel;

  /// Lower bound for the tile height (equal-height grids).
  final double? minHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final trendColor = switch (trend) {
      NsTrend.up => const Color(0xFF3F9D5E),
      NsTrend.down => const Color(0xFFC0563A),
      _ => muted,
    };
    final trendIcon = switch (trend) {
      NsTrend.up => Icons.trending_up,
      NsTrend.down => Icons.trending_down,
      _ => Icons.trending_flat,
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight ?? 0),
          child: Padding(
            // The info button's 48 dp target has empty space around its
            // glyph, so less right padding keeps the glyph in line.
            padding: EdgeInsets.fromLTRB(16, 16, onInfo == null ? 16 : 4, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 18, color: iconColor ?? muted),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (onInfo != null)
                      NsInfoButton(label: infoLabel!, onPressed: onInfo!),
                    // An info button is the tile's right-hand control; a chevron
                    // beside it would not fit a half-width tile.
                    if (onTap != null && onInfo == null)
                      Icon(Icons.chevron_right, color: muted),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 6,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: value),
                          if (unit != null)
                            TextSpan(
                              text: ' $unit',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                        ],
                      ),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                    if (trend != null && trendLabel != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(trendIcon, size: 16, color: trendColor),
                            const SizedBox(width: 3),
                            Text(
                              trendLabel!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: trendColor,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (caption != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    caption!,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Month grid (Sunday first) shaded by training level, with today ringed.
class NsMonthCalendar extends StatelessWidget {
  const NsMonthCalendar({
    required this.month,
    this.levels = const {},
    this.marked = const {},
    this.onDay,
    this.dayLabel,
    this.today,
    this.onPrevious,
    this.onNext,
    super.key,
  });

  /// Any date in the month to show.
  final DateTime month;

  /// Day number (1-31) to level: 1 faintest, 3 strongest. Days without a level
  /// are empty and not tappable.
  final Map<int, int> levels;

  /// Day numbers that get a small dot (a workout from another app).
  final Set<int> marked;

  /// Called when a day with a level is tapped.
  final ValueChanged<int>? onDay;

  /// Semantics label for a day; defaults to the date plus trained and today.
  final String Function(int day)? dayLabel;

  /// Local calendar day to ring; ignored when outside [month].
  final DateTime? today;

  /// Null disables the matching arrow.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  static const _alphas = [0.0, .3, .6, 1.0];

  /// Fill for [level] (0 none, 1 to 3 darker). Same hue, different lightness.
  static Color _fill(ThemeData theme, int level) {
    final scheme = theme.colorScheme;
    if (level <= 0) return scheme.onSurface.withValues(alpha: .06);
    final alpha = _alphas[level.clamp(1, 3)];
    return Color.alphaBlend(
      scheme.primary.withValues(alpha: alpha),
      scheme.surface,
    );
  }

  static Color _ink(ThemeData theme, Color fill) =>
      ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
      ? Colors.white
      : Colors.black;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.mutedColor;
    final first = DateTime.utc(month.year, month.month);
    final days = DateTime.utc(month.year, month.month + 1, 0).day;
    final lead = first.weekday % 7; // Sunday = 0
    final ringed =
        today != null &&
            today!.year == month.year &&
            today!.month == month.month
        ? today!.day
        : null;
    final cells = lead + days;
    final rows = (cells / 7).ceil();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${_monthNames[month.month - 1]} ${month.year}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Previous month',
              onPressed: onPrevious,
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Next month',
              onPressed: onNext,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final letter in const ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
              Expanded(
                child: Center(
                  child: Text(
                    letter,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: muted,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (var row = 0; row < rows; row++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: _cell(
                      context,
                      row * 7 + col - lead + 1,
                      days,
                      ringed,
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        _legend(theme),
      ],
    );
  }

  Widget _legend(ThemeData theme) {
    final muted = theme.mutedColor;
    final style = theme.textTheme.bodySmall?.copyWith(color: muted);
    final label = marked.isEmpty
        ? 'Shading: less to more training'
        : 'Shading: less to more training. Dot: from another app';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [
          Text('Less', style: style),
          for (var level = 0; level <= 3; level++)
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: _fill(theme, level),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          Text('More', style: style),
          if (marked.isNotEmpty) ...[
            const SizedBox(width: 6),
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: muted, shape: BoxShape.circle),
            ),
            Text('from another app', style: style),
          ],
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, int day, int days, int? ringed) {
    if (day < 1 || day > days) return const SizedBox(height: 40);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final level = levels[day] ?? 0;
    final trained = level > 0;
    final isToday = day == ringed;
    final fill = _fill(theme, level);
    final ink = trained ? _ink(theme, fill) : scheme.onSurface;
    final label =
        dayLabel?.call(day) ??
        '$day ${_monthNames[month.month - 1]}'
            '${trained ? ', trained' : ''}${isToday ? ', today' : ''}';
    final tap = trained ? onDay : null;
    final circle = Container(
      key: ValueKey('ns-calendar-day-$day'),
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: fill,
        border: isToday ? Border.all(color: scheme.onSurface, width: 2) : null,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$day',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            // Always reserve the dot's height so digits line up in a row.
            Container(
              key: marked.contains(day)
                  ? ValueKey('ns-calendar-dot-$day')
                  : null,
              width: 4,
              height: 4,
              margin: const EdgeInsets.only(top: 1),
              decoration: BoxDecoration(
                color: marked.contains(day) ? ink : Colors.transparent,
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
    return Semantics(
      container: true, // stay a separate node inside a Card
      label: label,
      button: tap != null,
      onTap: tap == null ? null : () => tap(day),
      excludeSemantics: true,
      child: Center(
        child: tap == null
            ? circle
            : GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => tap(day),
                child: circle,
              ),
      ),
    );
  }
}
