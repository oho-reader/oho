import 'package:material_ui/material_ui.dart';

/// Ordinary two-action confirmation. Rich previews and choices stay feature-owned.
Future<bool?> showConfirmationDialog(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '确认',
  bool destructive = false,
}) => showDialog<bool>(
  context: context,
  builder: (context) {
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(title),
      content: message == null || message.isEmpty ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: colors.error,
                  foregroundColor: colors.onError,
                )
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    );
  },
);
