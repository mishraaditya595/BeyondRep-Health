import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/dialogs.dart';
import '../workouts/data/location_feed.dart';
import '../workouts/domain/activity.dart';

/// What an outdoor start resolved to: record with GPS, record indoors
/// instead, or start nothing.
enum OutdoorDecision { outdoor, indoor, cancel }

/// Runs the location permission flow for an outdoor [kind]. Returns
/// [OutdoorDecision.outdoor] only when precise location is granted (and, on
/// Android, the notification permission was asked for the foreground
/// service). Dismissing a sheet or opening settings returns
/// [OutdoorDecision.cancel].
Future<OutdoorDecision> chooseOutdoorOrIndoor(
  BuildContext context,
  WidgetRef ref,
  ActivityKind kind,
) async {
  final access = ref.read(locationAccessProvider);
  var state = await access.check();
  if (state == LocationAccessState.denied) {
    if (!context.mounted) return OutdoorDecision.cancel;
    final go = await showNsSheet<bool>(
      context,
      heightFactor: 0.5,
      builder: (_) => const _ChoiceSheet(
        title: 'Track your route with GPS',
        body:
            'BeyondRep uses your location only while an outdoor activity is '
            'recording, to measure distance and pace. Your route stays on '
            'this phone. It is never uploaded or shared.',
        primary: 'Continue',
        secondary: 'Record indoors instead',
      ),
    );
    if (go == null) return OutdoorDecision.cancel;
    if (!go) return OutdoorDecision.indoor;
    state = await access.request();
  }
  if (state == LocationAccessState.granted) {
    await ref.read(notificationPermissionProvider).requestIfNeeded();
    return OutdoorDecision.outdoor;
  }
  if (!context.mounted) return OutdoorDecision.cancel;
  final (title, body) = switch (state) {
    LocationAccessState.serviceOff => (
      'Location services are off',
      'Turn on Location Services to track distance, or record indoors.',
    ),
    LocationAccessState.approximateOnly => (
      'Precise location is off',
      'Distance needs precise location. Turn on Precise Location for '
          'BeyondRep in Settings, or record indoors.',
    ),
    _ => (
      'Location is off for BeyondRep',
      'Without location this activity is recorded indoors: time only, and '
          'you can type the distance at the end.',
    ),
  };
  final indoors = await showNsSheet<bool>(
    context,
    heightFactor: 0.5,
    builder: (_) => _ChoiceSheet(
      title: title,
      body: body,
      primary: 'Record indoors',
      secondary: 'Open settings',
    ),
  );
  if (indoors == null) return OutdoorDecision.cancel;
  if (indoors) return OutdoorDecision.indoor;
  await access.openSettings();
  return OutdoorDecision.cancel;
}

/// A title, a body and two buttons. Pops `true` for the primary button and
/// `false` for the secondary one.
class _ChoiceSheet extends StatefulWidget {
  const _ChoiceSheet({
    required this.title,
    required this.body,
    required this.primary,
    required this.secondary,
  });

  final String title;
  final String body;
  final String primary;
  final String secondary;

  @override
  State<_ChoiceSheet> createState() => _ChoiceSheetState();
}

class _ChoiceSheetState extends State<_ChoiceSheet> {
  bool _done = false;

  // A fast double tap must not pop twice and close the page underneath.
  void _close(bool primary) {
    if (_done) return;
    _done = true;
    Navigator.pop(context, primary);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        Text(
          widget.title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        Text(widget.body, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: () => _close(true),
          child: Text(widget.primary),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => _close(false),
          child: Text(widget.secondary),
        ),
      ],
    );
  }
}
