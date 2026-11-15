import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

/// Replaces content with loading or error feedback, preserving its state.
class LoadingOverlay extends StatelessWidget {
  const LoadingOverlay({
    super.key,
    required this.loading,
    required this.child,
    this.error,
    this.onRetry,
    this.retryLabel = '重试',
  });

  final bool loading;
  final Widget child;
  final Object? error;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      ExcludeFocus(
        excluding: loading || error != null,
        child: Visibility(
          visible: !loading && error == null,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: child,
        ),
      ),
      if (loading)
        const Positioned.fill(
          child: IgnorePointer(
            child: Center(child: CircularProgressIndicator()),
          ),
        )
      else if (error != null)
        Positioned.fill(
          child: PageError(
            message: '$error',
            onRetry: onRetry,
            retryLabel: retryLabel,
          ),
        ),
    ],
  );
}
