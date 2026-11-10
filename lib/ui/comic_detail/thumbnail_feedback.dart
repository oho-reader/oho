import 'package:material_ui/material_ui.dart';

/// Optional previews never replace the detail content with an error page.
class ThumbnailFeedback extends StatefulWidget {
  const ThumbnailFeedback({
    super.key,
    this.error,
    this.loading = false,
    required this.onRetry,
  });

  final Object? error;
  final bool loading;
  final VoidCallback onRetry;

  @override
  State<ThumbnailFeedback> createState() => _ThumbnailFeedbackState();
}

class _ThumbnailFeedbackState extends State<ThumbnailFeedback> {
  @override
  void initState() {
    super.initState();
    _notifyError();
  }

  @override
  void didUpdateWidget(ThumbnailFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.error, widget.error)) _notifyError();
  }

  void _notifyError() {
    final error = widget.error;
    if (error == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(widget.error, error)) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('缩略图加载失败：$error')));
    });
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Center(
      child: widget.loading
          ? const CircularProgressIndicator()
          : widget.error != null
          ? IconButton(
              tooltip: '重试缩略图',
              onPressed: widget.onRetry,
              icon: const Icon(Icons.refresh),
            )
          : const Icon(Icons.image_not_supported_outlined),
    ),
  );
}
