import 'package:flutter/material.dart';

/// A [columns] x [rows] grid of round dots coloured by [colorAt]; a decoration
/// (hidden from screen readers), so callers add the semantics of what it shows.
/// Pass a stable [colorAt] (not a fresh closure each build) or it repaints on
/// every parent rebuild.
class NsDotGrid extends StatelessWidget {
  const NsDotGrid({
    required this.columns,
    required this.rows,
    required this.colorAt,
    this.dot = 3,
    this.gap = 3,
    super.key,
  }) : assert(columns > 0 && rows > 0);

  final int columns;
  final int rows;
  final Color Function(int col, int row) colorAt;
  final double dot;
  final double gap;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size(
        columns * dot + (columns - 1) * gap,
        rows * dot + (rows - 1) * gap,
      ),
      painter: _GridPainter(columns, rows, colorAt, dot, gap),
    ),
  );
}

class _GridPainter extends CustomPainter {
  _GridPainter(this.columns, this.rows, this.colorAt, this.dot, this.gap);

  final int columns;
  final int rows;
  final Color Function(int, int) colorAt;
  final double dot;
  final double gap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < columns; c++) {
        paint.color = colorAt(c, r);
        canvas.drawCircle(
          Offset(c * (dot + gap) + dot / 2, r * (dot + gap) + dot / 2),
          dot / 2,
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) =>
      old.columns != columns ||
      old.rows != rows ||
      old.dot != dot ||
      old.gap != gap ||
      old.colorAt != colorAt;
}
