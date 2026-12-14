import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/catalog/application/exercise_image_providers.dart';

/// An exercise's drawing: two frames (start and finish) that crossfade, or a
/// quiet tile with a figure when there is no drawing, it is still loading, the
/// phone is offline or the file cannot be decoded (ADR-0025). Never shows an
/// error and never blocks the screen it sits on.
///
/// [exerciseId] is the catalogue exercise id (`builtin.v1.<slug>`); null for
/// an exercise without one. [hero] fills the width at the drawing's 3:2 shape;
/// otherwise the image is a square of [size]. The picture is decorative when
/// [semanticLabel] is null (the name is read next to it).
class NsExerciseImage extends ConsumerWidget {
  const NsExerciseImage({
    required this.exerciseId,
    this.semanticLabel,
    this.size = 52,
    this.hero = false,
    super.key,
  });

  final String? exerciseId;
  final String? semanticLabel;
  final double size;
  final bool hero;

  static const aspect = 3 / 2;

  static const darkSaturation = 0.7;
  static const darkBrightness = 0.85;

  /// A 4x5 colour matrix that scales saturation (Rec. 709 luminance weights)
  /// and then brightness; alpha is unchanged and there are no offsets.
  @visibleForTesting
  static List<double> dimMatrix({
    required double saturation,
    required double brightness,
  }) {
    const luminance = [0.2126, 0.7152, 0.0722];
    return [
      for (var row = 0; row < 3; row++) ...[
        for (var col = 0; col < 3; col++)
          brightness *
              ((1 - saturation) * luminance[col] +
                  (row == col ? saturation : 0)),
        0,
        0,
      ],
      0,
      0,
      0,
      1,
      0,
    ];
  }

  static final _darkFilter = ColorFilter.matrix(
    dimMatrix(saturation: darkSaturation, brightness: darkBrightness),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = exerciseId;
    final frames = id == null || id.isEmpty
        ? const <File>[]
        : ref.watch(exerciseImageFramesProvider(id)).asData?.value ??
              const <File>[];
    final radius = BorderRadius.circular(hero ? 16 : 12);
    final Widget child;
    if (frames.isEmpty) {
      child = _FallbackTile(radius: radius);
    } else {
      final drawn = _Frames(frames: frames, hero: hero, size: size);
      final dim = !hero && Theme.of(context).brightness == Brightness.dark;
      child = dim
          ? ColorFiltered(
              key: const Key('exercise-image-dim'),
              colorFilter: _darkFilter,
              child: drawn,
            )
          : drawn;
    }
    final sized = hero
        ? AspectRatio(aspectRatio: aspect, child: child)
        : SizedBox.square(dimension: size, child: child);
    final clipped = ClipRRect(borderRadius: radius, child: sized);
    if (semanticLabel == null) return ExcludeSemantics(child: clipped);
    return Semantics(image: true, label: semanticLabel, child: clipped);
  }
}

class _FallbackTile extends StatelessWidget {
  const _FallbackTile({required this.radius});

  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      key: const Key('exercise-image-fallback'),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.12),
        borderRadius: radius,
      ),
      child: Center(
        child: Icon(Icons.accessibility_new, color: scheme.primary, size: 28),
      ),
    );
  }
}

class _Frames extends StatefulWidget {
  const _Frames({required this.frames, required this.hero, required this.size});

  final List<File> frames;
  final bool hero;
  final double size;

  @override
  State<_Frames> createState() => _FramesState();
}

class _FramesState extends State<_Frames> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: const _HoldFade(),
  );
  bool _animating = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animate =
        widget.frames.length > 1 && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_animating) {
      _controller.repeat();
    } else if (!animate && _animating) {
      _controller.stop();
    }
    _animating = animate;
  }

  @override
  void didUpdateWidget(_Frames old) {
    super.didUpdateWidget(old);
    if (old.frames.length != widget.frames.length) didChangeDependencies();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _image(File file) {
    final width = widget.hero ? 720 : (widget.size * 3).round();
    return Image.file(
      file,
      fit: BoxFit.cover,
      cacheWidth: width,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const _FallbackTile(radius: BorderRadius.zero),
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = _image(widget.frames.first);
    if (!_animating || widget.frames.length < 2) {
      return ColoredBox(color: Colors.white, child: first);
    }
    return ColoredBox(
      color: Colors.white,
      child: Stack(
        fit: StackFit.expand,
        children: [
          first,
          FadeTransition(opacity: _fade, child: _image(widget.frames[1])),
        ],
      ),
    );
  }
}

/// 0 for the first part of the loop, a fade up, a hold at 1, then a fade down.
class _HoldFade extends Curve {
  const _HoldFade();

  @override
  double transformInternal(double t) {
    if (t < 0.30) return 0;
    if (t < 0.45) return (t - 0.30) / 0.15;
    if (t < 0.80) return 1;
    if (t < 0.95) return 1 - (t - 0.80) / 0.15;
    return 0;
  }
}
