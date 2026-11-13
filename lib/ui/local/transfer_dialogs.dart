import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/local/local_view_model.dart';

Future<T> runLocalOperation<T>(
  BuildContext context,
  Future<T> Function() operation, {
  bool cancellable = true,
  String? label,
}) async {
  final navigator = Navigator.of(context);
  final route = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TransferProgress(cancellable: cancellable, label: label),
  );
  final popped = navigator.push(route);
  try {
    return await operation();
  } finally {
    if (route.isActive) navigator.removeRoute(route);
    await popped;
  }
}

class _TransferProgress extends ConsumerWidget {
  const _TransferProgress({required this.cancellable, this.label});
  final bool cancellable;
  final String? label;
  @override
  Widget build(BuildContext context, WidgetRef ref) => PopScope(
    canPop: false,
    child: AlertDialog(
      title: const Text('处理漫画'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: 16),
          Text(label ?? ref.watch(localViewModelProvider) ?? '正在准备…'),
        ],
      ),
      actions: [
        if (cancellable)
          TextButton(
            onPressed: () => ref.read(localViewModelProvider.notifier).cancel(),
            child: const Text('取消'),
          ),
      ],
    ),
  );
}

Future<void> showTransferResults(BuildContext context, List<String> results) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('处理结果'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(child: Text(results.join('\n\n'))),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
