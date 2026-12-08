import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'beyondrep_theme.dart';
import 'dialogs.dart';

/// The only text input for BeyondRep screens, dialogs and sheets. Look comes
/// from `BeyondRepTheme` (filled, rounded, accent focus ring); do not restyle
/// per screen and do not use a raw `TextField`/`TextFormField` in features.
class NsTextField extends StatelessWidget {
  const NsTextField({
    this.controller,
    this.label,
    this.hint,
    this.initialValue,
    this.enabled = true,
    this.autofocus = false,
    this.maxLength,
    this.maxCodePoints,
    this.minLines,
    this.maxLines = 1,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.inputFormatters,
    this.prefixIcon,
    this.dense = false,
    this.textAlign = TextAlign.start,
    this.autofillHints,
    this.autocorrect = true,
    this.clearable = false,
    this.floatingLabel = true,
    this.tabular = false,
    this.onChanged,
    this.onEditingComplete,
    this.onSubmitted,
    super.key,
  }) : assert(!clearable || controller != null, 'clearable needs a controller');

  /// Shows a 48 dp clear button while the field has text. Needs [controller].
  final bool clearable;

  /// False shows [label] as the placeholder instead of a floating label;
  /// screen readers still read it as the field's name when it has text.
  final bool floatingLabel;

  /// Aligns digits in columns (weights, reps).
  final bool tabular;

  /// Replaces the default done-key behaviour (which closes the keyboard).
  final VoidCallback? onEditingComplete;

  final TextAlign textAlign;

  /// Tighter padding for fields sharing a row (e.g. reps / weight / unit).
  final bool dense;
  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? initialValue;
  final bool enabled;
  final bool autofocus;
  final int? maxLength;

  /// Caps the text at this many Unicode code points (what a cloud limit
  /// counts), which `maxLength` does not: it counts grapheme clusters. The
  /// counter, if shown, stays grapheme based.
  final int? maxCodePoints;
  final int? minLines;
  final int? maxLines;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final IconData? prefixIcon;
  final Iterable<String>? autofillHints;
  final bool autocorrect;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// The counter stays hidden until 20 or fewer characters remain.
  static Widget? _buildCounter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) {
    if (maxLength == null || maxLength - currentLength > 20) return null;
    return Text(
      '$currentLength/$maxLength',
      semanticsLabel: MaterialLocalizations.of(context)
          .remainingTextFieldCharacterCount(maxLength - currentLength),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (clearable) {
      return ListenableBuilder(
        listenable: controller!,
        builder: (context, _) => _field(
          context,
          controller!.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  onPressed: controller!.clear,
                  icon: const Icon(Icons.cancel),
                ),
        ),
      );
    }
    return _field(context, null);
  }

  Widget _field(BuildContext context, Widget? suffixIcon) {
    final input = _input(context, suffixIcon);
    // The placeholder is not read once there is text; keep the field's name.
    if (floatingLabel || label == null) return input;
    return Semantics(label: label, child: input);
  }

  List<TextInputFormatter>? get _formatters => maxCodePoints == null
      ? inputFormatters
      : [...?inputFormatters, _CodePointLimit(maxCodePoints!)];

  Widget _input(BuildContext context, Widget? suffixIcon) {
    final decoration = InputDecoration(
      labelText: floatingLabel ? label : null,
      hintText: floatingLabel ? hint : hint ?? label,
      prefixIcon: prefixIcon == null ? null : Icon(prefixIcon),
      suffixIcon: suffixIcon,
      contentPadding: dense
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 14)
          : null,
    );
    final style = tabular
        ? Theme.of(context).textTheme.bodyLarge
              ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])
        : null;
    if (initialValue != null && controller == null) {
      return TextFormField(
        style: style,
        initialValue: initialValue,
        enabled: enabled,
        autofocus: autofocus,
        maxLength: maxLength ?? maxCodePoints,
        minLines: minLines,
        maxLines: maxLines,
        keyboardType: keyboardType,
        textCapitalization: textCapitalization,
        textAlign: textAlign,
        inputFormatters: _formatters,
        autofillHints: autofillHints,
        autocorrect: autocorrect,
        decoration: decoration,
        buildCounter: _buildCounter,
        onChanged: onChanged,
        onEditingComplete: onEditingComplete,
        onFieldSubmitted: onSubmitted,
      );
    }
    return TextField(
      style: style,
      controller: controller,
      enabled: enabled,
      autofocus: autofocus,
      maxLength: maxLength ?? maxCodePoints,
      minLines: minLines,
      maxLines: maxLines,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      textAlign: textAlign,
      inputFormatters: _formatters,
      autofillHints: autofillHints,
      autocorrect: autocorrect,
      decoration: decoration,
      buildCounter: _buildCounter,
      onChanged: onChanged,
      onEditingComplete: onEditingComplete,
      onSubmitted: onSubmitted,
    );
  }
}

/// Drops text beyond [limit] Unicode code points, typed or pasted.
class _CodePointLimit extends TextInputFormatter {
  const _CodePointLimit(this.limit);
  final int limit;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final runes = newValue.text.runes;
    if (runes.length <= limit) return newValue;
    final text = String.fromCharCodes(runes.take(limit));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// A choice in an [NsDropdown].
class NsOption<T> {
  const NsOption(this.value, this.label);
  final T value;
  final String label;
}

/// The only single-choice select. Same field look as [NsTextField].
class NsDropdown<T> extends StatelessWidget {
  const NsDropdown({
    required this.value,
    required this.options,
    required this.onChanged,
    this.label,
    this.dense = false,
    super.key,
  });

  /// Tighter padding for fields sharing a row.
  final bool dense;
  final T value;
  final List<NsOption<T>> options;

  /// Null disables the control.
  final ValueChanged<T>? onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      borderRadius: BorderRadius.circular(16),
      dropdownColor: scheme.surface,
      icon: const Icon(Icons.expand_more),
      decoration: InputDecoration(
        labelText: label,
        contentPadding: dense
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 14)
            : null,
      ),
      items: [
        for (final option in options)
          DropdownMenuItem<T>(
            value: option.value,
            child: Text(option.label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged == null
          ? null
          : (next) {
              if (next != null) onChanged!(next);
            },
    );
  }
}

/// Multi-choice select that looks like [NsDropdown] and opens a checklist
/// sheet with a Done button. Picks at most [maxSelected] options; [disabled]
/// options cannot be newly checked (a disabled option that is already
/// selected can still be unchecked). [onChanged] gets the selection in
/// [options] order after every toggle; the caller owns [selected].
class NsMultiSelectField<T> extends StatelessWidget {
  const NsMultiSelectField({
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.maxSelected = 3,
    this.disabled = const {},
    this.errorText,
    super.key,
  });

  final String label;
  final List<NsOption<T>> options;
  final List<T> selected;
  final ValueChanged<List<T>> onChanged;
  final int maxSelected;
  final Set<T> disabled;
  final String? errorText;

  List<String> get _labels => [
    for (final option in options)
      if (selected.contains(option.value)) option.label,
  ];

  @override
  Widget build(BuildContext context) {
    final labels = _labels;
    final text = labels.join(', ');
    final summary = labels.isEmpty
        ? '$label, none selected'
        : '$label, ${labels.length} selected: $text';
    return Semantics(
      button: true,
      // The children are excluded, so the error line is read from here.
      label: errorText == null ? summary : '$summary. $errorText',
      excludeSemantics: true,
      onTap: () => _open(context),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context),
        child: InputDecorator(
          isEmpty: text.isEmpty,
          decoration: InputDecoration(
            labelText: label,
            errorText: errorText,
            suffixIcon: const Icon(Icons.expand_more),
          ),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context) {
    // Otherwise a focused text field takes focus back when the sheet closes
    // and the keyboard pops up after every pick.
    FocusManager.instance.primaryFocus?.unfocus();
    return showNsSheet<void>(
      context,
      builder: (_) => _MultiSelectSheet<T>(
        title: label,
        options: options,
        initial: selected,
        maxSelected: maxSelected,
        disabled: disabled,
        onChanged: onChanged,
      ),
    );
  }
}

class _MultiSelectSheet<T> extends StatefulWidget {
  const _MultiSelectSheet({
    required this.title,
    required this.options,
    required this.initial,
    required this.maxSelected,
    required this.disabled,
    required this.onChanged,
  });

  final String title;
  final List<NsOption<T>> options;
  final List<T> initial;
  final int maxSelected;
  final Set<T> disabled;
  final ValueChanged<List<T>> onChanged;

  @override
  State<_MultiSelectSheet<T>> createState() => _MultiSelectSheetState<T>();
}

class _MultiSelectSheetState<T> extends State<_MultiSelectSheet<T>> {
  late final Set<T> _chosen = {...widget.initial};

  void _toggle(T value, bool on) {
    setState(() => on ? _chosen.add(value) : _chosen.remove(value));
    widget.onChanged([
      for (final option in widget.options)
        if (_chosen.contains(option.value)) option.value,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final full = _chosen.length >= widget.maxSelected;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.title,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'Choose up to ${widget.maxSelected}',
              style: theme.textTheme.bodySmall?.copyWith(
                color:
                    theme.extension<BeyondRepColors>()?.muted ??
                    theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final option in widget.options)
                    Builder(
                      builder: (context) {
                        final checked = _chosen.contains(option.value);
                        final canChange =
                            checked ||
                            (!full && !widget.disabled.contains(option.value));
                        return CheckboxListTile(
                          value: checked,
                          onChanged: canChange
                              ? (on) => _toggle(option.value, on ?? false)
                              : null,
                          title: Text(option.label),
                          controlAffinity: ListTileControlAffinity.leading,
                          contentPadding: EdgeInsets.zero,
                        );
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Selectable pill (period filters, unit toggles, "custom only"). Styling is
/// the theme's `chipTheme`.
class NsChip extends StatelessWidget {
  const NsChip({
    required this.label,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    selected: selected,
    onSelected: onSelected,
  );
}

/// One option of [NsChoicePills]: a [label] over an optional smaller
/// [detail]. [semanticsLabel] overrides what screen readers announce.
class NsPill<T> {
  const NsPill(this.value, this.label, {this.detail, this.semanticsLabel});

  final T value;
  final String label;
  final String? detail;
  final String? semanticsLabel;
}

/// A wrapping row of single-choice pills, each its own button. Look comes
/// from the theme's `chipTheme` (selected = accent fill); a null [onSelected]
/// disables every pill.
class NsChoicePills<T> extends StatelessWidget {
  const NsChoicePills({
    required this.options,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final List<NsPill<T>> options;
  final T? selected;
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted =
        theme.extension<BeyondRepColors>()?.muted ??
        theme.colorScheme.onSurfaceVariant;
    final callback = onSelected;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final option in options)
          Semantics(
            button: true,
            selected: option.value == selected,
            enabled: callback != null,
            label:
                option.semanticsLabel ??
                (option.detail == null
                    ? option.label
                    : '${option.label} ${option.detail}'),
            excludeSemantics: true,
            onTap: callback == null ? null : () => callback(option.value),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: ChoiceChip(
                label: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(option.label),
                    if (option.detail != null)
                      Text(
                        option.detail!,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: option.value == selected ? null : muted,
                        ),
                      ),
                  ],
                ),
                selected: option.value == selected,
                onSelected: callback == null
                    ? null
                    : (_) => callback(option.value),
              ),
            ),
          ),
      ],
    );
  }
}

/// Pill that opens a menu or sheet: [label] plus a down arrow. [active] uses
/// the selected chip colours so a chosen filter reads like a selected [NsChip].
class NsMenuChip extends StatelessWidget {
  const NsMenuChip({
    required this.label,
    required this.active,
    required this.onPressed,
    super.key,
  });

  final String label;
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: active,
    label: label,
    excludeSemantics: true,
    onTap: onPressed,
    child: ChoiceChip(
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 4),
          const Icon(Icons.expand_more, size: 16),
        ],
      ),
      selected: active,
      onSelected: (_) => onPressed(),
    ),
  );
}

/// Square check control for logging a row (set done, task done). Filled when
/// [checked]; always the same size so rows line up.
class NsCheckButton extends StatelessWidget {
  const NsCheckButton({
    required this.checked,
    required this.onPressed,
    required this.tooltip,
    super.key,
  });

  final bool checked;

  /// Null disables the control.
  final VoidCallback? onPressed;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        checked: checked,
        label: tooltip,
        excludeSemantics: true,
        onTap: onPressed,
        child: Material(
          color: checked
              ? scheme.primary
              : scheme.onSurface.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onPressed,
            child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(
                Icons.check,
                color: checked
                    ? scheme.onPrimary
                    : scheme.onSurface.withValues(
                        alpha: onPressed == null ? .25 : .55,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A label (with optional subtitle) and a switch, the only on/off setting row
/// for features: the whole row is the touch target (at least 48 dp) and reads
/// as one switch to screen readers. Look comes from the theme's
/// `switchTheme`; a null [onChanged] disables it.
class NsSwitchRow extends StatelessWidget {
  const NsSwitchRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.subtitle,
    super.key,
  });

  final String label;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted =
        theme.extension<BeyondRepColors>()?.muted ??
        theme.colorScheme.onSurfaceVariant;
    final enabled = onChanged != null;
    return Semantics(
      container: true,
      toggled: value,
      enabled: enabled,
      label: [label, ?subtitle].join('. '),
      onTap: enabled ? () => onChanged!(!value) : null,
      excludeSemantics: true,
      child: InkWell(
        onTap: enabled ? () => onChanged!(!value) : null,
        borderRadius: BorderRadius.circular(14),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ExcludeSemantics(
                child: Switch(value: value, onChanged: onChanged),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whole-number control with a minus and a plus button, for targets such as
/// sets or seconds. The buttons are 48 dp and disabled at [min] and [max];
/// screen readers hear `<label> <value>` with increase and decrease actions.
/// [format] renders the value (e.g. seconds as 1:30).
class NsStepper extends StatelessWidget {
  const NsStepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.step = 1,
    this.format,
    super.key,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final String Function(int)? format;
  final ValueChanged<int> onChanged;

  void _set(int next) => onChanged(next.clamp(min, max));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = format?.call(value) ?? '$value';
    final canDecrease = value > min;
    final canIncrease = value < max;
    return Semantics(
      container: true,
      label: '$label $text',
      onIncrease: canIncrease ? () => _set(value + step) : null,
      onDecrease: canDecrease ? () => _set(value - step) : null,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Decrease $label',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: canDecrease ? () => _set(value - step) : null,
              icon: const Icon(Icons.remove),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 48),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Increase $label',
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              onPressed: canIncrease ? () => _set(value + step) : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    );
  }
}
