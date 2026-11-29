import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../watch/widgets/live_watch_auto_open.dart';
import '../workouts/domain/activity.dart';
import 'active_workout_state.dart';
import 'quick_workout.dart';

/// What the type sheet picked: the kind and, for "Other sport", its name.
typedef ActivityChoice = ({ActivityKind kind, String? name});

const _types = [
  ActivityKind.walk,
  ActivityKind.run,
  ActivityKind.cycle,
  ActivityKind.swim,
];

const _sports = [
  ActivityKind.football,
  ActivityKind.cricket,
  ActivityKind.basketball,
  ActivityKind.tennis,
  ActivityKind.badminton,
  ActivityKind.otherSport,
];

/// Asks which activity, then starts it and opens the logger. Walk, run and
/// cycle start indoors for now (no location is used); a swim is a pool swim.
Future<void> startActivity(BuildContext context, WidgetRef ref) async {
  if (openLiveWatchWorkoutInstead(context, ref)) return;
  final choice = await showNsSheet<ActivityChoice>(
    context,
    heightFactor: 0.6,
    builder: (_) => const _ActivityTypeSheet(),
  );
  if (choice == null || !context.mounted) return;
  await startWorkoutAndOpen(
    context,
    ref,
    () => ref
        .read(workoutActionsProvider)
        .startActivity(choice.kind, indoor: true, name: choice.name),
    activity: true,
  );
}

class _ActivityTypeSheet extends StatefulWidget {
  const _ActivityTypeSheet();

  @override
  State<_ActivityTypeSheet> createState() => _ActivityTypeSheetState();
}

class _ActivityTypeSheetState extends State<_ActivityTypeSheet> {
  bool _sport = false;
  bool _other = false;
  String _name = '';
  String? _error;

  bool _done = false;

  void _close(ActivityChoice choice) {
    if (_done) return;
    _done = true;
    Navigator.pop(context, choice);
  }

  void _pick(ActivityKind kind) => _close((kind: kind, name: null));

  void _startOther() {
    final name = _name.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for the sport.');
      return;
    }
    _close((kind: ActivityKind.otherSport, name: name));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Text(
          _sport ? 'Which sport?' : 'Start an activity',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!_sport) ...[
              for (final kind in _types)
                NsChip(
                  label: kind.label,
                  selected: false,
                  onSelected: (_) => _pick(kind),
                ),
              NsChip(
                label: 'Sport',
                selected: false,
                onSelected: (_) => setState(() => _sport = true),
              ),
            ] else
              for (final kind in _sports)
                NsChip(
                  label: kind.label,
                  selected: kind == ActivityKind.otherSport && _other,
                  onSelected: (_) => kind == ActivityKind.otherSport
                      ? setState(() => _other = true)
                      : _pick(kind),
                ),
          ],
        ),
        if (_sport && _other) ...[
          const SizedBox(height: 16),
          NsTextField(
            autofocus: true,
            label: 'Sport name',
            maxLength: 160,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (value) {
              _name = value;
              if (_error != null) setState(() => _error = null);
            },
            onSubmitted: (_) => _startOther(),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _startOther,
            child: const Text('Start sport'),
          ),
        ],
      ],
    );
  }
}
