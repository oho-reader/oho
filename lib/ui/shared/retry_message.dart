import 'package:material_ui/material_ui.dart';

class RetryMessage extends StatelessWidget {
  const RetryMessage({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        TextButton(onPressed: onRetry, child: const Text('重试')),
      ],
    ),
  );
}
