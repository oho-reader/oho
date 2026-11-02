import 'package:material_ui/material_ui.dart';

/// Keeps content mounted and centers loading feedback in the available area.
class LoadingOverlay extends StatelessWidget {
  const LoadingOverlay({super.key, required this.loading, required this.child});

  final bool loading;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    children: [
      child,
      if (loading)
        const Positioned.fill(
          child: IgnorePointer(
            child: Center(child: CircularProgressIndicator()),
          ),
        ),
    ],
  );
}
