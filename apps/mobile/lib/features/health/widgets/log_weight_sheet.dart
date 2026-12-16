import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/design/dialogs.dart';
import '../../../core/design/inputs.dart';
import '../../../core/units/load_units.dart';
import '../../../core/units/weight_unit_setting.dart';
import '../application/health_overview.dart';
import '../application/weight_logger.dart';
import '../data/health_weight_writer.dart';
import '../application/body_weight_unit.dart';
import '../domain/weight_entry.dart';

String _storeName(bool ios) => ios ? 'Apple Health' : 'Health Connect';

/// `20`, `44.1`.
String _trim(double v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

/// Opens the Log weight sheet. A saved weight shows "Saved to ..." with Undo
/// on the page's messenger, so the message outlives the sheet.
Future<void> showLogWeightSheet(BuildContext context, WidgetRef ref) async {
  final logger = ref.read(weightLoggerProvider);
  final unit = ref.read(weightUnitProvider);
  final messenger = nsMessengerOf(context);
  final section = ref.read(healthOverviewProvider).value?.body;
  final latest = switch (section) {
    SectionData(:final value) => value.weight?.value,
    _ => null,
  };
  final saved = await showNsSheet<SavedWeight>(
    context,
    heightFactor: 0.5,
    // Dragging down would close the sheet and lose Undo while a save runs.
    enableDrag: false,
    builder: (_) => _LogWeightSheet(
      logger: logger,
      unit: unit,
      initial: latest == null ? '' : weightIn(latest, unit).toStringAsFixed(1),
    ),
  );
  if (saved == null) return;
  final store = _storeName(logger.isIos);
  showNsMessageOn(
    messenger,
    'Saved to $store',
    actionLabel: 'Undo',
    onAction: () async {
      final removed = await logger.undo(saved);
      if (removed) return;
      showNsMessageOn(
        messenger,
        "Couldn't remove it. Delete it in "
        '${logger.isIos ? 'the Health app' : 'Health Connect'}.',
      );
    },
  );
}

class _LogWeightSheet extends StatefulWidget {
  const _LogWeightSheet({
    required this.logger,
    required this.unit,
    required this.initial,
  });

  final WeightLogger logger;
  final LoadUnit unit;
  final String initial;

  @override
  State<_LogWeightSheet> createState() => _LogWeightSheetState();
}

class _LogWeightSheetState extends State<_LogWeightSheet> {
  late final _controller = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.initial,
      selection: TextSelection(
        baseOffset: 0,
        extentOffset: widget.initial.length,
      ),
    ),
  );
  bool _saving = false;
  String? _error;
  bool _denied = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
      _denied = false;
    });
    final result = await widget.logger.save(
      _controller.text,
      unit: widget.unit,
    );
    if (!mounted) return;
    final store = _storeName(widget.logger.isIos);
    switch (result) {
      case WeightSaved(:final saved):
        Navigator.of(context).pop(saved);
        return;
      case WeightInvalid():
        final u = widget.unit;
        // The kg limits in u, rounded inward so both ends are accepted.
        final low = (weightIn(minWeightKg, u) * 10).ceil() / 10;
        final high = (weightIn(maxWeightKg, u) * 10).floor() / 10;
        _error =
            'Enter a weight between ${_trim(low)} and ${_trim(high)} '
            '${weightUnitLabel(u)}';
      case WeightDenied():
        _error = widget.logger.isIos
            ? 'Allow BeyondRep to write weight in the Health app: '
                  'Sharing > Apps > BeyondRep.'
            : 'Allow BeyondRep to write weight in Settings';
        _denied = !widget.logger.isIos;
      case WeightSaveFailed():
        _error = "Couldn't save to $store. Try again.";
    }
    setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final error = _error;
    return PopScope(
      canPop: !_saving,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          24 +
              MediaQuery.paddingOf(context).bottom +
              MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Semantics(
            header: true,
            child: Text('Log weight', style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: 16),
          NsTextField(
            controller: _controller,
            label: 'Weight (${weightUnitLabel(widget.unit)})',
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => _save(),
          ),
          if (error != null) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          ],
          if (_denied) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: widget.logger.openSettings,
              child: const Text('Open Settings'),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
