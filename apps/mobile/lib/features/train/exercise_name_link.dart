import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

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
      label: 'Open $name history',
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
