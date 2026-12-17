import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';
import 'glass.dart';
import 'inputs.dart';

/// Modal dialog frame. Shape, colors and type come from `dialogTheme`.
/// Use for forms without text input; text goes in [showNsTextInput] or
/// [NsInputSheet]. Use [showNsConfirm] for yes/no questions.
class NsDialog extends StatelessWidget {
  const NsDialog({
    required this.title,
    required this.content,
    required this.actions,
    super.key,
  });

  final String title;
  final Widget content;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(title),
    content: content,
    actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    actions: actions,
  );
}

/// Opens a form dialog built from [NsDialog].
Future<T?> showNsDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showDialog<T>(context: context, builder: builder);

/// Yes/no question. Dismissing the dialog counts as "no".
Future<bool> showNsConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => NsDialog(
      title: title,
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return yes == true;
}

/// Bottom sheet for pickers: a glass surface with a drag handle (the theme's
/// sheet is transparent; see `_GlassSheet`).
Future<T?> showNsSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double heightFactor = 0.78,
  bool enableDrag = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: enableDrag,
  builder: (sheetContext) => FractionallySizedBox(
    heightFactor: heightFactor,
    child: _GlassSheet(expand: true, child: builder(sheetContext)),
  ),
);

/// The glass surface every sheet shares (the theme leaves the sheet itself
/// transparent). Blurs only the page behind the sheet, never its content.
class _GlassSheet extends StatelessWidget {
  const _GlassSheet({
    required this.child,
    this.handle = true,
    this.expand = false,
  });

  final Widget child;
  final bool handle;

  /// True when the sheet has a fixed height its content should fill.
  final bool expand;

  @override
  Widget build(BuildContext context) => NsGlass(
    borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
    // Own Material so list tiles paint ink above the glass fill.
    child: Material(
      type: MaterialType.transparency,
      child: handle
          ? Column(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Semantics(
                  button: true,
                  label: MaterialLocalizations.of(context)
                      .modalBarrierDismissLabel,
                  onTap: () => Navigator.maybePop(context),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Theme.of(context).mutedColor
                              .withValues(alpha: .4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
                if (expand) Expanded(child: child) else Flexible(child: child),
              ],
            )
          : child,
    ),
  );
}

/// Full-screen page for long pick lists. Pushed on the root navigator so it
/// covers the tab shell; a sheet is too small for long lists. A normal pushed
/// page, so iOS edge-swipe back works like the back arrow.
Future<T?> pushNsFullPage<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<T>(builder: builder));

/// Body of a text input sheet: bold title with a close button, the [children]
/// (fields), an optional [error] line and one full-width confirm button that
/// is disabled while [onConfirm] is null. Open it with [showNsInputSheet].
class NsInputSheet extends StatelessWidget {
  const NsInputSheet({
    required this.title,
    required this.children,
    required this.confirmLabel,
    required this.onConfirm,
    this.error,
    super.key,
  });

  final String title;
  final List<Widget> children;
  final String confirmLabel;
  final VoidCallback? onConfirm;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                IconButton(
                  tooltip: 'Close',
                  constraints: const BoxConstraints.tightFor(
                    width: 48,
                    height: 48,
                  ),
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(
                error!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onConfirm,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: Text(confirmLabel),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom sheet for typing text: sits directly on top of the keyboard and
/// scrolls if space runs out. Build the body with [NsInputSheet]. Closing it
/// returns null.
Future<T?> showNsInputSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  builder: (sheetContext) => Padding(
    padding: EdgeInsets.only(
      bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
    ),
    child: _GlassSheet(handle: false, child: builder(sheetContext)),
  ),
);

/// Asks for one piece of text in an input sheet. Returns the trimmed text, or
/// null when closed. Confirm stays disabled while the trimmed text is empty
/// unless [allowEmpty]. The sheet owns its controller.
Future<String?> showNsTextInput(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  String initial = '',
  String? hint,
  int? maxLength,
  bool multiline = false,
  TextCapitalization capitalization = TextCapitalization.sentences,
  bool allowEmpty = false,
}) => showNsInputSheet<String>(
  context,
  builder: (_) => _TextInputSheet(
    title: title,
    confirmLabel: confirmLabel,
    initial: initial,
    hint: hint,
    maxLength: maxLength,
    multiline: multiline,
    capitalization: capitalization,
    allowEmpty: allowEmpty,
  ),
);

class _TextInputSheet extends StatefulWidget {
  const _TextInputSheet({
    required this.title,
    required this.confirmLabel,
    required this.initial,
    required this.hint,
    required this.maxLength,
    required this.multiline,
    required this.capitalization,
    required this.allowEmpty,
  });

  final String title;
  final String confirmLabel;
  final String initial;
  final String? hint;
  final int? maxLength;
  final bool multiline;
  final TextCapitalization capitalization;
  final bool allowEmpty;

  @override
  State<_TextInputSheet> createState() => _TextInputSheetState();
}

class _TextInputSheetState extends State<_TextInputSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  )..addListener(_changed);

  void _changed() => setState(() {});

  bool get _canConfirm =>
      widget.allowEmpty || _controller.text.trim().isNotEmpty;

  void _confirm() {
    if (_canConfirm) Navigator.pop(context, _controller.text.trim());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NsInputSheet(
    title: widget.title,
    confirmLabel: widget.confirmLabel,
    onConfirm: _canConfirm ? _confirm : null,
    children: [
      NsTextField(
        controller: _controller,
        label: widget.hint,
        floatingLabel: false,
        autofocus: true,
        clearable: true,
        maxLength: widget.maxLength,
        minLines: widget.multiline ? 3 : 1,
        maxLines: widget.multiline ? 3 : 1,
        textCapitalization: widget.capitalization,
        // Keep the keyboard up when done is pressed on text that can't be used.
        onEditingComplete: widget.multiline ? null : _confirm,
      ),
    ],
  );
}

/// One row of [showNsActionSheet].
class NsAction<T> {
  const NsAction({
    required this.value,
    required this.label,
    this.icon,
    this.destructive = false,
    this.enabled = true,
  });

  final T value;
  final String label;
  final IconData? icon;

  /// Drawn in the error colour. Confirm before doing it.
  final bool destructive;

  /// A disabled row is shown dimmed and cannot be tapped.
  final bool enabled;
}

/// Small menu as a bottom sheet: one row per action. Returns the tapped
/// action's value, or null when dismissed.
Future<T?> showNsActionSheet<T>(
  BuildContext context, {
  String? title,
  required List<NsAction<T>> actions,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  builder: (sheetContext) {
    final theme = Theme.of(sheetContext);
    return _GlassSheet(
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              for (final action in actions)
                ListTile(
                  enabled: action.enabled,
                  minTileHeight: 48,
                  leading: action.icon == null
                      ? null
                      : Icon(
                          action.icon,
                          color: action.destructive
                              ? theme.colorScheme.error
                              : null,
                        ),
                  title: Text(
                    action.label,
                    style: action.destructive
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                  onTap: action.enabled
                      ? () => Navigator.pop(sheetContext, action.value)
                      : null,
                ),
            ],
          ),
        ),
      ),
    );
  },
);

/// The "more" (three dots) button that opens a [showNsActionSheet] menu.
/// Pass a null [onPressed] to disable it.
class NsMoreButton extends StatelessWidget {
  const NsMoreButton({
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
    icon: const Icon(Icons.more_horiz),
  );
}

/// Short, non-blocking message. Style comes from `snackBarTheme`. An optional
/// [actionLabel] adds one action button that runs [onAction]; the message
/// still times out. Returns the controller so a screen can close its own
/// message when it goes away.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showNsMessage(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  return showNsMessageOn(
    ScaffoldMessenger.of(context),
    message,
    actionLabel: actionLabel,
    onAction: onAction,
  );
}

/// The messenger to capture for [showNsMessageOn].
ScaffoldMessengerState nsMessengerOf(BuildContext context) =>
    ScaffoldMessenger.of(context);

/// [showNsMessage] on a messenger captured earlier, for messages that must
/// outlive the widget that asked for them.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showNsMessageOn(
  ScaffoldMessengerState messenger,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final hasAction = actionLabel != null && onAction != null;
  return messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      // Flutter keeps a snackbar with an action until dismissed; ours time out.
      persist: hasAction ? false : null,
      duration: Duration(seconds: hasAction ? 6 : 4),
      action: hasAction
          ? SnackBarAction(label: actionLabel, onPressed: onAction)
          : null,
    ),
  );
}
