import 'package:material_ui/material_ui.dart';

/// Shared scrollable dialog frame with title, optional trailing action, and footer.
class ScrollableDialog extends StatelessWidget {
  const ScrollableDialog({
    super.key,
    required this.title,
    required this.child,
    this.titleTrailing,
    this.leadingAction,
    this.cancelLabel = '取消',
    this.confirmLabel = '确认',
    this.onConfirm,
    this.maxWidth = 560,
  });

  final String title;
  final Widget child;
  final Widget? titleTrailing;
  final Widget? leadingAction;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback? onConfirm;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (titleTrailing == null)
              Text(title, style: Theme.of(context).textTheme.titleLarge)
            else
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  titleTrailing!,
                ],
              ),
            const SizedBox(height: 16),
            Flexible(child: SingleChildScrollView(child: child)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: leadingAction == null
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                if (leadingAction != null) ...[leadingAction!, const Spacer()],
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(cancelLabel),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: onConfirm, child: Text(confirmLabel)),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
