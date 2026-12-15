import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../beyondrep_theme.dart';

/// One line of an [NsMultiLineChart]; `null` values are gaps.
class NsLineSeries {
  const NsLineSeries({required this.color, required this.values});

  final Color color;
  final List<double?> values;
}

/// Several lines on one shared scale, one slot per [labels] entry. Between two
/// recorded points a gap is bridged by a dotted line (nothing is drawn as
/// zero); every recorded point has a dot. A dashed guide marks 0.
class NsMultiLineChart extends StatelessWidget {
  const NsMultiLineChart({
    super.key,
    required this.series,
    required this.labels,
    required this.semanticsLabel,
    this.height = 130,
  });

  final List<NsLineSeries> series;
  final List<String> labels;
  final String semanticsLabel;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.mutedColor,
    );
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: CustomPaint(
              painter: _MultiLinePainter(
                series: series,
                guide: theme.colorScheme.outlineVariant,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _pad - 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final label in labels)
                  Flexible(
                    child: Text(
                      label,
                      style: labelStyle,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _pad = 10.0;

class _MultiLinePainter extends CustomPainter {
  const _MultiLinePainter({required this.series, required this.guide});

  final List<NsLineSeries> series;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    final all = [0.0, for (final s in series) ...s.values.whereType<double>()];
    final lo = all.reduce(math.min);
    var hi = all.reduce(math.max);
    if (hi - lo < 1e-9) hi = lo + 1;
    final slots = series.isEmpty ? 0 : series.first.values.length;
    final w = size.width - _pad * 2;
    final h = size.height - _pad * 2;
    double x(int i) => _pad + (slots < 2 ? w / 2 : i / (slots - 1) * w);
    double y(double v) => _pad + (hi - v) / (hi - lo) * h;

    canvas.drawLine(
      Offset(0, y(0)),
      Offset(size.width, y(0)),
      Paint()
        ..color = guide
        ..strokeWidth = 1,
    );

    for (final s in series) {
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..color = s.color;
      final bridge = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..color = s.color.withValues(alpha: 0.7);
      int? last;
      for (var i = 0; i < s.values.length; i++) {
        final v = s.values[i];
        if (v == null) continue;
        if (last != null) {
          final a = Offset(x(last), y(s.values[last]!));
          final b = Offset(x(i), y(v));
          i - last == 1
              ? canvas.drawLine(a, b, line)
              : _dotted(canvas, a, b, bridge);
        }
        last = i;
      }
      for (var i = 0; i < s.values.length; i++) {
        final v = s.values[i];
        if (v == null) continue;
        canvas.drawCircle(
          Offset(x(i), y(v)),
          i == last ? 4.5 : 3.5,
          Paint()..color = s.color,
        );
      }
    }
  }

  void _dotted(Canvas canvas, Offset a, Offset b, Paint paint) {
    final length = (b - a).distance;
    const step = 7.0;
    for (var d = 0.0; d <= length; d += step) {
      canvas.drawCircle(
        Offset.lerp(a, b, d / length)!,
        1,
        paint..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(_MultiLinePainter old) =>
      old.series != series || old.guide != guide;
}
