import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../watch/widgets/live_watch_auto_open.dart';
import '../workouts/domain/activity.dart';
import 'active_workout_state.dart';
import 'outdoor_location_flow.dart';
import 'quick_workout.dart';

/// What the type sheet picked: the kind and, for "Other sport", its name.
typedef ActivityChoice = ({ActivityKind kind, bool indoor, String? name});

const _types = [
  ActivityKind.walk,
  ActivityKind.run,
  ActivityKind.cycle,
  ActivityKind.hike,
  ActivityKind.swim,
];

/// Kinds that ask outdoor or indoor before starting.
const _either = [ActivityKind.walk, ActivityKind.run, ActivityKind.cycle];

const _sports = [
  ActivityKind.football,
  ActivityKind.cricket,
  ActivityKind.basketball,
  ActivityKind.tennis,
  ActivityKind.badminton,
  ActivityKind.otherSport,
];

/// Asks which activity, then starts it and opens the logger. Walk, run and
/// cycle ask outdoor or indoor; hike is outdoor. An outdoor start goes
/// through the location permission flow and falls back to indoor only when
/// the person picks it. A swim is a pool swim and sports start indoors.
Future<void> startActivity(BuildContext context, WidgetRef ref) async {
  if (openLiveWatchWorkoutInstead(context, ref)) return;
  final choice = await showNsSheet<ActivityChoice>(
    context,
    heightFactor: 0.6,
    builder: (_) => const _ActivityTypeSheet(),
  );
  if (choice == null || !context.mounted) return;
  var kind = choice.kind;
  var name = choice.name;
  var indoor = choice.indoor;
  if (!indoor) {
    final decision = await chooseOutdoorOrIndoor(context, ref, choice.kind);
    if (decision == OutdoorDecision.cancel || !context.mounted) return;
    indoor = decision == OutdoorDecision.indoor;
    // There is no indoor hike: record it as an indoor walk named Hike.
    if (indoor && kind == ActivityKind.hike) {
      kind = ActivityKind.walk;
      name = 'Hike';
    }
  }
  await startWorkoutAndOpen(
    context,
    ref,
    () => ref
        .read(workoutActionsProvider)
        .startActivity(kind, indoor: indoor, name: name),
    activity: true,
  );
}

class _ActivityTypeSheet extends StatefulWidget {
  const _ActivityTypeSheet();

  @override
  State<_ActivityTypeSheet> createState() => _ActivityTypeSheetState();
}

class _ActivityTypeSheetState extends State<_ActivityTypeSheet> {
  ActivityKind? _picked;
  bool _outdoor = true;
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

  // Swim and sports are always indoor (a pool, a court); hike always outdoor.
  void _pick(ActivityKind kind) =>
      _close((kind: kind, indoor: kind != ActivityKind.hike, name: null));

  void _tap(ActivityKind kind) =>
      _either.contains(kind) ? setState(() => _picked = kind) : _pick(kind);

  void _startOther() {
    final name = _name.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for the sport.');
      return;
    }
    _close((kind: ActivityKind.otherSport, indoor: true, name: name));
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
                  selected: kind == _picked,
                  onSelected: (_) => _tap(kind),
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
        if (!_sport && _picked != null) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              NsChip(
                label: 'Outdoor',
                selected: _outdoor,
                onSelected: (_) => setState(() => _outdoor = true),
              ),
              NsChip(
                label: 'Indoor',
                selected: !_outdoor,
                onSelected: (_) => setState(() => _outdoor = false),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () =>
                _close((kind: _picked!, indoor: !_outdoor, name: null)),
            child: const Text('Start'),
          ),
        ],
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
