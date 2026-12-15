import 'package:flutter/material.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../catalog/domain/exercise_choices.dart';
import '../workouts/domain/muscles.dart';
import '../workouts/domain/workout_library_models.dart';

/// Saves a custom exercise; throws when it cannot (duplicate name, older
/// edit). Muscles are [muscleVocabulary] names, [equipment] a catalogue label
/// or an empty string for none; [mode] is `reps_load`, `duration`,
/// `duration_load` or `distance_load`.
typedef SaveCustomExercise = void Function(
  String name,
  List<String> primaryMuscles,
  List<String> secondaryMuscles,
  String equipment,
  String mode,
);

const _maxMuscles = 3;

const _trackingOptions = [
  NsOption('reps_load', 'Reps and weight'),
  NsOption('duration', 'Time'),
  NsOption('duration_load', 'Weight and time'),
  NsOption('distance_load', 'Distance'),
];

final _muscleOptions = [
  for (final muscle in muscleDisplayOrder)
    NsOption(muscle, muscleDisplayName(muscle)),
];

/// Body of the New/Edit exercise sheet: name, primary muscles (1 to 3),
/// secondary muscles (0 to 3) and equipment. Pops itself after [onSave]
/// succeeds. An old exercise with free-text group or equipment opens with no
/// muscles and "None" until the user chooses.
class CustomExerciseSheet extends StatefulWidget {
  const CustomExerciseSheet({
    required this.onSave,
    required this.modes,
    this.existing,
    this.initialName = '',
    super.key,
  });

  final ExerciseRecord? existing;

  /// The modes Tracking offers ([loggableModesFor] of the cached catalogue
  /// release).
  final Set<String> modes;

  /// Name to start with for a new exercise (ignored when [existing] is set).
  final String initialName;
  final SaveCustomExercise onSave;

  @override
  State<CustomExerciseSheet> createState() => _CustomExerciseSheetState();
}

class _CustomExerciseSheetState extends State<CustomExerciseSheet> {
  late final _name = TextEditingController(
    text: widget.existing?.name ?? widget.initialName,
  );
  late List<String> _primary = _known(widget.existing?.primaryMuscles);
  late List<String> _secondary = _known(widget.existing?.secondaryMuscles);
  late String _equipment = _knownEquipment(widget.existing?.equipment);
  String _mode = 'reps_load';
  String? _primaryError;
  String? _secondaryError;
  String? _error;

  static List<String> _known(List<String>? names) => [
    for (final muscle in muscleDisplayOrder)
      if (names?.contains(muscle) ?? false) muscle,
  ];

  /// The catalogue label equal to [text] ignoring case and outer spaces, or
  /// '' (None) when there is none.
  static String _knownEquipment(String? text) {
    final wanted = text?.trim().toLowerCase() ?? '';
    for (final label in equipmentLabelOptions) {
      if (label.toLowerCase() == wanted) return label;
    }
    return '';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    // The checklist caps new picks; a restored exercise can hold more.
    final primaryError = _primary.isEmpty
        ? 'Pick at least one primary muscle'
        : _primary.length > _maxMuscles
        ? 'Up to $_maxMuscles'
        : null;
    final secondaryError = _secondary.length > _maxMuscles
        ? 'Up to $_maxMuscles'
        : null;
    if (primaryError != null || secondaryError != null) {
      setState(() {
        _primaryError = primaryError;
        _secondaryError = secondaryError;
      });
      return;
    }
    try {
      widget.onSave(_name.text, _primary, _secondary, _equipment, _mode);
      Navigator.pop(context);
    } catch (_) {
      setState(
        () => _error =
            "Couldn't save. Check the name, duplicates or an older edit.",
      );
    }
  }

  @override
  Widget build(BuildContext context) => NsInputSheet(
    title: widget.existing == null ? 'New exercise' : 'Edit exercise',
    confirmLabel: 'Save',
    error: _error,
    onConfirm: _save,
    children: [
      NsTextField(
        controller: _name,
        autofocus: true,
        maxLength: 80,
        textCapitalization: TextCapitalization.sentences,
        label: 'Exercise name *',
      ),
      const SizedBox(height: 8),
      NsMultiSelectField<String>(
        label: 'Primary muscles *',
        options: _muscleOptions,
        selected: _primary,
        maxSelected: _maxMuscles,
        errorText: _primaryError,
        onChanged: (next) => setState(() {
          _primary = next;
          _primaryError = null;
          _secondary = [
            for (final muscle in _secondary)
              if (!next.contains(muscle)) muscle,
          ];
        }),
      ),
      const SizedBox(height: 8),
      NsMultiSelectField<String>(
        label: 'Secondary muscles',
        options: _muscleOptions,
        selected: _secondary,
        maxSelected: _maxMuscles,
        disabled: _primary.toSet(),
        errorText: _secondaryError,
        onChanged: (next) => setState(() {
          _secondary = next;
          _secondaryError = null;
        }),
      ),
      const SizedBox(height: 8),
      // The mode is fixed once an exercise exists, so only a new one asks.
      if (widget.existing == null) ...[
        NsDropdown<String>(
          label: 'Tracking',
          value: _mode,
          options: [
            for (final option in _trackingOptions)
              if (widget.modes.contains(option.value)) option,
          ],
          onChanged: (next) => setState(() => _mode = next),
        ),
        const SizedBox(height: 8),
      ],
      NsDropdown<String>(
        label: 'Equipment',
        value: _equipment,
        options: [
          const NsOption('', 'None'),
          for (final label in equipmentLabelOptions) NsOption(label, label),
        ],
        onChanged: (next) => setState(() => _equipment = next),
      ),
    ],
  );
}
