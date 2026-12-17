import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/beyondrep_theme.dart';
import '../../core/design/card_title.dart';
import '../../core/design/metric_colors.dart';
import 'muscle_recovery.dart';

/// Which side of the body a [MuscleMap] draws.
enum BodySide { front, back }

/// Absolute-coordinate SVG path (M L C Q Z) in the 100 x 215 figure space.
/// Shapes describe the figure's left half; the painter mirrors them.
Path _svg(String data) {
  final path = Path();
  final tokens = RegExp(r'[MLCQZ]|-?\d+(\.\d+)?').allMatches(data);
  String? command;
  final numbers = <double>[];
  void flush() {
    final n = numbers;
    switch (command) {
      case 'M':
        path.moveTo(n[0], n[1]);
      case 'L':
        path.lineTo(n[0], n[1]);
      case 'C':
        path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
      case 'Q':
        path.quadraticBezierTo(n[0], n[1], n[2], n[3]);
      case 'Z':
        path.close();
    }
    numbers.clear();
  }

  for (final match in tokens) {
    final text = match.group(0)!;
    if (RegExp('[MLCQZ]').hasMatch(text)) {
      if (command != null) flush();
      command = text;
      if (text == 'Z') {
        flush();
        command = null;
      }
    } else {
      numbers.add(double.parse(text));
    }
  }
  if (command != null) flush();
  return path;
}

// Front muscles (left half).
final _frontShapes = <Muscle, List<Path>>{
  Muscle.shoulders: [
    _svg('M28 33 C21 32 15 38 15 46 C15 52 20 55 25 52 C28 47 29 40 28 33 Z'),
  ],
  Muscle.neck: [_svg('M45.2 25 L49.2 25 L49.2 29 C47.6 29 46 28.4 45 27.4 Z')],
  Muscle.chest: [
    _svg(
      'M49 37 L49 57 C43 60 35 57 31 50 C29 44 31 38 37 36 C41 35 45 36 49 37 Z',
    ),
  ],
  Muscle.abs: [
    for (final y in const [59.0, 69.0, 79.0, 89.0])
      _svg('M41 $y L48.4 $y L48.4 ${y + 8.5} L41 ${y + 8.5} Z'),
  ],
  Muscle.obliques: [
    _svg('M39 60 C35 67 34 79 37 93 L40 93 C40 81 40 69 39 60 Z'),
  ],
  Muscle.biceps: [
    _svg('M15 51 C12 58 12 65 15 70 C19 71 23 67 24 59 C24 55 22 52 20 49 Z'),
  ],
  Muscle.forearms: [
    _svg('M12 73 C10 81 11 89 13 96 L21 96 C23 89 24 81 23 73 Z'),
  ],
  Muscle.hipFlexors: [
    _svg(
      'M36 94.5 L40.2 94.5 L40.2 97.5 L44 99 L48.4 100 L48.4 101 L37.5 101 '
      'C35.7 99.5 35.2 97 36 94.5 Z',
    ),
  ],
  // The inner edge leaves room for the adductors between the thighs.
  Muscle.quads: [
    _svg(
      'M37 102 C33 116 34 136 38 149 L48 149 L47.3 142 '
      'C44.5 130 42.4 116 42 102 Z',
    ),
  ],
  Muscle.adductors: [
    _svg(
      'M43.4 103 L49.2 103 C49.3 118 49.2 132 48.6 141 '
      'C46 130 43.8 116 43.4 103 Z',
    ),
  ],
  Muscle.calves: [
    _svg('M38 157 C36 170 38 185 42 193 L46 193 C48 181 48 168 46 157 Z'),
  ],
};

// Back muscles (left half).
final _backShapes = <Muscle, List<Path>>{
  Muscle.shoulders: _frontShapes[Muscle.shoulders]!,
  Muscle.neck: [
    _svg('M45 23.6 L49.2 23.6 L49.2 26.2 C47.6 26.2 46 25.6 45 25 Z'),
  ],
  Muscle.traps: [_svg('M50 27 C45 29 41 32 38 36 C40 45 45 53 50 65 Z')],
  Muscle.lats: [_svg('M37 50 C32 59 33 71 38 81 L48 86 C48 73 46 60 42 50 Z')],
  Muscle.lowerBack: [_svg('M43 85 C42 91 43 97 46 101 L49.2 101 L49.2 85 Z')],
  Muscle.triceps: [
    _svg('M14 48 C11 56 11 65 14 71 C18 73 23 69 24 60 C24 54 21 49 19 46 Z'),
  ],
  Muscle.forearms: _frontShapes[Muscle.forearms]!,
  Muscle.glutes: [
    _svg('M49.2 101 C42 98 35 102 35 110 C35 118 42 122 49.2 119 Z'),
  ],
  Muscle.hamstrings: [
    _svg('M36 123 C34 135 35 146 39 151 L48 151 C51 141 51 129 49 123 Z'),
  ],
  Muscle.calves: [
    _svg('M37 157 C34 167 36 181 42 191 L47 191 C51 181 50 167 47 157 Z'),
  ],
};

/// The drawn shapes of one side, for tests: the figure's left half, in the
/// 100 x 215 space.
@visibleForTesting
Map<Muscle, List<Path>> bodyShapes(BodySide side) =>
    side == BodySide.front ? _frontShapes : _backShapes;

/// Stylised front or back figure. Pure drawing: colours come from [recovery]
/// and the theme, so changing the data source never touches this file.
class MuscleMap extends StatelessWidget {
  const MuscleMap({required this.side, required this.recovery, super.key});

  final BodySide side;
  final MuscleRecovery recovery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AspectRatio(
      aspectRatio: 100 / 215,
      child: CustomPaint(
        painter: _BodyPainter(
          side: side,
          recovery: recovery,
          silhouette: scheme.onSurface.withValues(alpha: .14),
          idle: scheme.onSurface.withValues(alpha: .28),
          light: theme.fatigueColor(FatigueLevel.light),
          moderate: theme.fatigueColor(FatigueLevel.moderate),
          heavy: theme.fatigueColor(FatigueLevel.heavy),
          detail: scheme.onSurface.withValues(alpha: .22),
        ),
      ),
    );
  }
}

// The figure is a field of dots on a 2 unit lattice (100 divides evenly, so both halves mirror): each dot belongs to a
// muscle (so it takes that muscle's level colour) or to the bare silhouette.

class _Dot {
  const _Dot(this.at, this.muscle);
  final Offset at;
  final Muscle? muscle;
}

/// Paths with their bounds cached, so most lattice points are rejected by a
/// rectangle test before the costly [Path.contains].
class _Region {
  _Region(this.paths) : bounds = [for (final p in paths) p.getBounds()];
  final List<Path> paths;
  final List<Rect> bounds;

  bool contains(Offset p) {
    for (var i = 0; i < paths.length; i++) {
      if (bounds[i].contains(p) && paths[i].contains(p)) return true;
    }
    return false;
  }
}

final _headNeckTorso = _Region(<Path>[
  Path()..addOval(const Rect.fromLTRB(42, 2, 58, 25)),
  Path()..addRRect(RRect.fromLTRBR(45, 22, 55, 32, const Radius.circular(3))),
  _svg(
    'M28 33 Q50 25 72 33 C70 55 66 70 65 98 Q50 108 35 98 C34 70 30 55 28 33 Z',
  ),
]);

// Limbs, left half; the right half is the mirror image.
final _limbs = _Region(<Path>[
  Path()..addRRect(RRect.fromLTRBR(13, 32, 28, 64, const Radius.circular(8))),
  Path()..addRRect(RRect.fromLTRBR(10, 62, 25, 98, const Radius.circular(7))),
  Path()..addOval(const Rect.fromLTRB(9, 96, 24, 111)),
  Path()..addRRect(RRect.fromLTRBR(33, 96, 50, 152, const Radius.circular(9))),
  Path()..addRRect(RRect.fromLTRBR(35, 150, 49, 197, const Radius.circular(7))),
  Path()..addOval(const Rect.fromLTRB(30, 195, 49, 210)),
]);

final _dotCache = <(BodySide, double), List<_Dot>>{};

/// The dots of one side on a lattice of [pitch] units (100 must divide by it
/// so both halves mirror), built once: the shapes never change.
List<_Dot> _dotsOf(BodySide side, [double pitch = 2]) =>
    _dotCache[(side, pitch)] ??= _buildDots(side, pitch);

List<_Dot> _buildDots(BodySide side, double pitch) {
  final shapes = side == BodySide.front ? _frontShapes : _backShapes;
  final regions = [for (final e in shapes.entries) (e.key, _Region(e.value))]
      .reversed
      .toList(); // where shapes overlap the later one wins, as drawn
  final dots = <_Dot>[];
  for (var y = pitch / 2; y < 215; y += pitch) {
    for (var x = pitch / 2; x < 100; x += pitch) {
      final p = Offset(x, y);
      final left = Offset(x <= 50 ? x : 100 - x, y); // fold onto the left half
      if (!_headNeckTorso.contains(Offset(left.dx, y)) &&
          !_limbs.contains(left)) {
        continue;
      }
      Muscle? hit;
      for (final (muscle, region) in regions) {
        if (region.contains(left)) {
          hit = muscle;
          break;
        }
      }
      dots.add(_Dot(p, hit));
    }
  }
  return dots;
}

/// Dots per muscle on one side, for tests (the figure's whole width).
@visibleForTesting
Map<Muscle, int> muscleDotCounts(BodySide side, [double pitch = 2]) {
  final counts = <Muscle, int>{};
  for (final d in _dotsOf(side, pitch)) {
    final m = d.muscle;
    if (m != null) counts[m] = (counts[m] ?? 0) + 1;
  }
  return counts;
}

@visibleForTesting
int totalDots(BodySide side, [double pitch = 2]) => _dotsOf(side, pitch).length;

class _BodyPainter extends CustomPainter {
  _BodyPainter({
    required this.side,
    required this.recovery,
    required this.silhouette,
    required this.idle,
    required this.light,
    required this.moderate,
    required this.heavy,
    required this.detail,
  });

  final BodySide side;
  final MuscleRecovery recovery;
  final Color silhouette;
  final Color idle;
  final Color light;
  final Color moderate;
  final Color heavy;
  final Color detail;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 215);
    // Small figures (the logger stats strip) get a coarser, bolder lattice.
    final pitch = size.width < 60 ? 4.0 : 2.0;
    final byColour = <Color, List<Offset>>{};
    for (final dot in _dotsOf(side, pitch)) {
      final muscle = dot.muscle;
      final colour = muscle == null
          ? silhouette
          : switch (fatigueLevelOf(recovery.loadOf(muscle))) {
              null => idle,
              FatigueLevel.light => light,
              FatigueLevel.moderate => moderate,
              FatigueLevel.heavy => heavy,
            };
      (byColour[colour] ??= []).add(dot.at);
    }
    byColour.forEach((colour, points) {
      canvas.drawPoints(
        ui.PointMode.points,
        points,
        Paint()
          ..color = colour
          ..strokeWidth = pitch * .65
          ..strokeCap = StrokeCap.round,
      );
    });
    _details(canvas);
  }

  void _flip(Canvas canvas, bool mirror, VoidCallback draw) {
    if (!mirror) return draw();
    canvas.save();
    canvas.translate(100, 0);
    canvas.scale(-1, 1);
    draw();
    canvas.restore();
  }

  /// Cues that make the sides unmistakable: collarbone and centre line on the
  /// front; spine and shoulder blades on the back.
  void _details(Canvas canvas) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..strokeCap = StrokeCap.round
      ..color = detail;
    if (side == BodySide.front) {
      canvas.drawLine(const Offset(36, 33), const Offset(48, 31), line);
      canvas.drawLine(const Offset(64, 33), const Offset(52, 31), line);
      canvas.drawLine(const Offset(50, 36), const Offset(50, 97), line);
      canvas.drawCircle(const Offset(50, 85), 1, Paint()..color = detail);
    } else {
      canvas.drawLine(const Offset(50, 27), const Offset(50, 100), line);
      for (final mirror in [false, true]) {
        _flip(canvas, mirror, () {
          canvas.drawPath(_svg('M44 42 C41 47 41 53 44 58'), line);
        });
      }
    }
  }

  @override
  bool shouldRepaint(_BodyPainter old) =>
      old.side != side ||
      old.recovery != recovery ||
      old.silhouette != silhouette ||
      old.idle != idle ||
      old.light != light ||
      old.moderate != moderate ||
      old.heavy != heavy ||
      old.detail != detail;
}

/// The muscle groups of [recovery] by fatigue level, heaviest level first and
/// empty levels left out. Within a level the largest load comes first, then
/// by name.
Map<FatigueLevel, List<MapEntry<String, double>>> _groupsByLevel(
  MuscleRecovery recovery,
) => {
  for (final level in FatigueLevel.values.reversed)
    level:
        <MapEntry<String, double>>[
          for (final e in recovery.groups.entries)
            if (fatigueLevelOf(e.value) == level) e,
        ]..sort((a, b) {
          final byLoad = b.value.compareTo(a.value);
          return byLoad != 0 ? byLoad : a.key.compareTo(b.key);
        }),
}..removeWhere((_, groups) => groups.isEmpty);

/// Front and back figures side by side with their labels. Excluded from
/// semantics: the card around it speaks for them.
class _BodyFigures extends StatelessWidget {
  const _BodyFigures({required this.recovery});

  final MuscleRecovery recovery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget figure(BodySide side, String label) => Flexible(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 170),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MuscleMap(side: side, recovery: recovery),
            const SizedBox(height: 8),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.mutedColor,
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        figure(BodySide.front, 'Front'),
        const SizedBox(width: 20),
        figure(BodySide.back, 'Back'),
      ],
    );
  }
}

/// "Muscle recovery" card: front and back figures, labels, legend and the
/// muscle groups trained recently. Reads [muscleRecoveryProvider].
class MuscleRecoveryCard extends ConsumerWidget {
  const MuscleRecoveryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recovery = ref.watch(muscleRecoveryProvider);
    final theme = Theme.of(context);
    final byLevel = _groupsByLevel(recovery);
    final spoken = byLevel.isEmpty
        ? 'No muscle group trained recently.'
        : byLevel.entries
              .map(
                (e) =>
                    '${e.key.label} fatigue: '
                    '${e.value.map((g) => g.key).join(', ')}.',
              )
              .join(' ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const NsCardTitle('Muscle recovery'),
            const SizedBox(height: 14),
            Semantics(
              label: 'Body map. $spoken',
              excludeSemantics: true,
              child: _BodyFigures(recovery: recovery),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 20,
                runSpacing: 6,
                children: [
                  _Legend(
                    color: theme.colorScheme.onSurface.withValues(alpha: .2),
                    label: 'Recovered',
                  ),
                  for (final level in FatigueLevel.values)
                    _Legend(
                      color: theme.fatigueColor(level),
                      label: level.label,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (byLevel.isEmpty)
              Center(
                child: Text(
                  'No muscle group trained recently',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall,
                ),
              )
            else
              for (final e in byLevel.entries)
                Center(
                  child: Text(
                    '${e.key.label}: ${e.value.map((g) => g.key).join(', ')}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
            const SizedBox(height: 8),
            Text(
              'Shaded by sets, reps and effort; fades over 48 to 72 hours.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.mutedColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Muscles worked" card of one finished strength workout: what that session
/// trained, with the same maths as Progress. Pass `MuscleRecovery.fromWorkouts`
/// of that one session at its completion time (age zero, so no fade), and
/// build it only when [MuscleRecovery.groups] is not empty.
class WorkoutMusclesCard extends StatelessWidget {
  const WorkoutMusclesCard(this.recovery, {super.key});

  final MuscleRecovery recovery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byLevel = _groupsByLevel(recovery);
    final lines = [
      for (final e in byLevel.entries)
        '${e.key.label}: ${e.value.map((g) => g.key).join(', ')}',
    ];
    return Card(
      child: Semantics(
        label: 'Muscles worked. ${lines.map((l) => '$l.').join(' ')}',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const NsCardTitle('Muscles worked'),
              const SizedBox(height: 14),
              Column(
                children: [
                  _BodyFigures(recovery: recovery),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 20,
                      runSpacing: 6,
                      children: [
                        _Legend(
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: .2,
                          ),
                          label: 'Not worked',
                        ),
                        for (final level in FatigueLevel.values)
                          _Legend(
                            color: theme.fatigueColor(level),
                            label: level.label,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final line in lines)
                    Center(
                      child: Text(
                        line,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.labelMedium),
      ),
    ],
  );
}
