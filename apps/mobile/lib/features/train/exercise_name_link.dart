import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/design/exercise_image.dart';

/// An exercise's name that opens its page (muscles, progress, history) on top
/// of the current screen. Without a [definitionUuid] there is no page to open,
/// so it is plain text.
class ExerciseNameLink extends StatelessWidget {
  const ExerciseNameLink({
    required this.name,
    required this.definitionUuid,
    this.style,
    super.key,
  });

  final String name;
  final String? definitionUuid;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final id = definitionUuid;
    if (id == null || id.isEmpty) return Text(name, style: style);
    void open() => context.push('/train/exercises/${Uri.encodeComponent(id)}');
    return Semantics(
      container: true,
      button: true,
      label: 'Open $name',
      excludeSemantics: true,
      onTap: open,
      child: InkWell(
        onTap: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(name, style: style),
          ),
        ),
      ),
    );
  }
}

/// An exercise's drawing that opens its page like [ExerciseNameLink]. Without a
/// [definitionUuid] it is the plain fallback tile and does nothing. Screen
/// readers skip it: the name link beside it is the one control.
class ExerciseThumbnailLink extends StatelessWidget {
  const ExerciseThumbnailLink({
    required this.definitionUuid,
    this.size = 52,
    super.key,
  });

  final String? definitionUuid;
  final double size;

  @override
  Widget build(BuildContext context) {
    final id = definitionUuid;
    final image = NsExerciseImage(exerciseId: id, size: size);
    if (id == null || id.isEmpty) return image;
    return ExcludeSemantics(
      child: GestureDetector(
        onTap: () =>
            context.push('/train/exercises/${Uri.encodeComponent(id)}'),
        child: image,
      ),
    );
  }
}
