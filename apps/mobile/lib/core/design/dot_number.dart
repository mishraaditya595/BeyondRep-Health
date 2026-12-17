import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

// 5x7 glyphs, one int per row, bit 4 = leftmost dot. ':' '.' and ' ' are narrow.
const _glyphs = <String, List<int>>{
  '0': [14, 17, 19, 21, 25, 17, 14],
  '1': [4, 12, 4, 4, 4, 4, 14],
  '2': [14, 17, 1, 2, 4, 8, 31],
  '3': [30, 1, 1, 14, 1, 1, 30],
  '4': [2, 6, 10, 18, 31, 2, 2],
  '5': [31, 16, 30, 1, 1, 17, 14],
  '6': [6, 8, 16, 30, 17, 17, 14],
  '7': [31, 1, 2, 4, 8, 8, 8],
  '8': [14, 17, 17, 14, 17, 17, 14],
  '9': [14, 17, 17, 15, 1, 2, 12],
  'B': [30, 17, 17, 30, 17, 17, 30],
  'P': [30, 17, 17, 30, 16, 16, 16],
  'R': [30, 17, 17, 30, 20, 18, 17],
  '%': [24, 25, 2, 4, 8, 19, 3],
  ':': [0, 1, 1, 0, 1, 1, 0],
  '.': [0, 0, 0, 0, 0, 1, 1],
  '-': [0, 0, 0, 31, 0, 0, 0],
  ' ': [0, 0, 0, 0, 0, 0, 0],
};
const _narrow = {':', '.', ' '};

int _cols(String ch) => _narrow.contains(ch) ? (ch == ' ' ? 2 : 1) : 5;

/// A big number drawn as a dot matrix. Screen readers get the real value
/// ([semanticsLabel] or [value]); text scale above 1.3 or an unsupported
/// character falls back to plain text so it never clips or becomes unreadable.
class NsDotNumber extends StatelessWidget {
  const NsDotNumber(
    this.value, {
    required this.dotSize,
    this.color,
    this.semanticsLabel,
    super.key,
  });

  final String value;
  final double dotSize;
  final Color? color;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tint = color ?? theme.colorScheme.primary;
    final plain =
        value.split('').any((c) => !_glyphs.containsKey(c)) ||
        MediaQuery.textScalerOf(context).scale(40) / 40 > 1.3;
    if (plain) {
      return Text(
        value,
        semanticsLabel: semanticsLabel,
        style: theme.textTheme.displaySmall?.copyWith(
          color: tint,
          fontSize: dotSize * 7,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    }
    final pitch = dotSize * 1.55;
    final cells = value.split('').fold<int>(0, (n, c) => n + _cols(c) + 1) - 1;
    return Semantics(
      label: semanticsLabel ?? value,
      excludeSemantics: true,
      child: CustomPaint(
        size: Size(cells * pitch - (pitch - dotSize), 6 * pitch + dotSize),
        painter: _NumberPainter(value, dotSize, pitch, tint, theme.dotOffColor),
      ),
    );
  }
}

class _NumberPainter extends CustomPainter {
  _NumberPainter(this.value, this.dot, this.pitch, this.on, this.off);

  final String value;
  final double dot;
  final double pitch;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    var x = 0;
    for (final ch in value.split('')) {
      final rows = _glyphs[ch]!;
      final cols = _cols(ch);
      // Narrow glyphs use only the lowest bit column(s) of their rows.
      if (ch == ' ') {
        x += cols + 1;
        continue;
      }
      for (var r = 0; r < 7; r++) {
        for (var c = 0; c < cols; c++) {
          final bit = cols == 5 ? 4 - c : cols - 1 - c;
          final lit = (rows[r] >> bit) & 1 == 1;
          paint.color = lit ? on : off;
          canvas.drawCircle(
            Offset((x + c) * pitch + dot / 2, r * pitch + dot / 2),
            dot / 2,
            paint,
          );
        }
      }
      x += cols + 1;
    }
  }

  @override
  bool shouldRepaint(_NumberPainter old) =>
      old.value != value || old.dot != dot || old.on != on || old.off != off;
}
