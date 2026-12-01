import 'package:flutter/material.dart';

/// Modal dialog frame. Shape, colors and type come from `dialogTheme`.
/// Use for forms; use [showNsConfirm] for yes/no questions.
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

/// Bottom sheet for pickers. Shape and drag handle come from the theme.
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
    child: builder(sheetContext),
  ),
);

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
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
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
