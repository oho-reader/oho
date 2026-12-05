import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/app_theme.dart';

/// Ordinary two-action confirmation. Rich previews and choices stay feature-owned.
Future<bool?> showConfirmationDialog(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '确认',
  bool destructive = false,
  double? maxWidth,
}) => showDialog<bool>(
  context: context,
  builder: (context) {
    Widget? content;
    if (message != null && message.isNotEmpty) {
      content = SingleChildScrollView(child: Text(message));
      if (maxWidth != null) {
        content = SizedBox(width: maxWidth, child: content);
      }
    }
    return AlertDialog(
      title: Text(title),
      content: content,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          style: destructive
              ? destructiveButtonStyle(context, filled: true)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    );
  },
);
