import 'package:material_ui/material_ui.dart';

/// Hides content while loading, preserving its state and layout.
class LoadingOverlay extends StatelessWidget {
  const LoadingOverlay({super.key, required this.loading, required this.child});

  final bool loading;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      ExcludeFocus(
        excluding: loading,
        child: Visibility(
          visible: !loading,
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
        ),
    ],
  );
}
