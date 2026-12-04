import 'package:material_ui/material_ui.dart';

/// Asks "are you sure?" with Cancel and one action; true only when the action
/// was chosen. The body scrolls, so a long one is never cut off at large text.
/// [destructive] paints the action in the error colour: for removing or
/// replacing data. [cancelLabel] names the way out when "Cancel" would be
/// unclear (for example "Keep editing").
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  required Key confirmKey,
  Key? cancelKey,
  String cancelLabel = 'Cancel',
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          key: cancelKey,
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          key: confirmKey,
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}
