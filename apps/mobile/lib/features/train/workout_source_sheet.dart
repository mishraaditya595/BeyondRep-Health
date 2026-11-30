import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/design/dialogs.dart';
import '../../core/design/inputs.dart';
import '../../core/design/page_header.dart';
import '../catalog/application/templates_provider.dart';
import '../catalog/domain/catalog_models.dart';
import 'train_library_state.dart';

/// What the user picked as a ready-made workout.
sealed class ReadyMadeChoice {
  const ReadyMadeChoice();
}

class TemplateChoice extends ReadyMadeChoice {
  const TemplateChoice(this.template);
  final CatalogTemplate template;
}

class SavedPlanChoice extends ReadyMadeChoice {
  const SavedPlanChoice(this.planUuid);
  final String planUuid;
}

/// Asks which ready-made workout to add: a catalogue template, or one of the
/// workouts saved before programs (offered only when some exist).
Future<ReadyMadeChoice?> showReadyMadeSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  var savedPlans = const <({String uuid, String name})>[];
  try {
    final library = await ref.read(trainLibraryProvider.future);
    savedPlans = [for (final p in library.plans) (uuid: p.uuid, name: p.name)];
  } on Object {
    // Without the library the saved-workout option is simply not offered.
  }
  if (!context.mounted) return null;
  return showNsSheet<ReadyMadeChoice>(
    context,
    heightFactor: 0.5,
    builder: (sheetContext) => _ReadyMadeSheet(savedPlans: savedPlans),
  );
}

class _ReadyMadeSheet extends ConsumerWidget {
  const _ReadyMadeSheet({required this.savedPlans});

  final List<({String uuid, String name})> savedPlans;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          'Use a ready-made workout',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: NsListCard(
            icon: Icons.library_books_outlined,
            title: 'Workout templates',
            subtitle: 'From the Workouts library',
            onTap: () async {
              final picked = await _pick<CatalogTemplate>(
                context,
                title: 'Workout templates',
                entries: [
                  for (final t in ref.read(templatesProvider))
                    (
                      value: t,
                      title: t.name,
                      subtitle: '${t.estimatedMinutes} min · ${t.level}',
                    ),
                ],
                emptyText: 'No ready-made workouts are available right now.',
              );
              if (picked != null && context.mounted) {
                Navigator.pop(context, TemplateChoice(picked));
              }
            },
          ),
        ),
        if (savedPlans.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: NsListCard(
              icon: Icons.bookmark_border,
              title: 'My saved workouts',
              subtitle: 'From before programs',
              onTap: () async {
                final picked = await _pick<String>(
                  context,
                  title: 'My saved workouts',
                  entries: [
                    for (final p in savedPlans)
                      (value: p.uuid, title: p.name, subtitle: 'Saved workout'),
                  ],
                  emptyText: 'No saved workouts.',
                );
                if (picked != null && context.mounted) {
                  Navigator.pop(context, SavedPlanChoice(picked));
                }
              },
            ),
          ),
      ],
    );
  }
}

typedef _Entry<T> = ({T value, String title, String subtitle});

Future<T?> _pick<T>(
  BuildContext context, {
  required String title,
  required List<_Entry<T>> entries,
  required String emptyText,
}) {
  return showNsSheet<T>(
    context,
    builder: (_) =>
        _PickerSheet<T>(title: title, entries: entries, emptyText: emptyText),
  );
}

class _PickerSheet<T> extends StatefulWidget {
  const _PickerSheet({
    required this.title,
    required this.entries,
    required this.emptyText,
  });

  final String title;
  final List<_Entry<T>> entries;
  final String emptyText;

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final e in widget.entries)
        if (e.title.toLowerCase().contains(_query.trim().toLowerCase())) e,
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Text(
          widget.title,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        if (widget.entries.length > 8) ...[
          NsTextField(
            label: 'Search',
            prefixIcon: Icons.search,
            onChanged: (value) => setState(() => _query = value),
          ),
          const SizedBox(height: 14),
        ],
        if (widget.entries.isEmpty) Text(widget.emptyText),
        for (final e in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: NsListCard(
              icon: Icons.fitness_center,
              title: e.title,
              subtitle: e.subtitle,
              onTap: () => Navigator.pop(context, e.value),
            ),
          ),
      ],
    );
  }
}
