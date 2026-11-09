import 'package:material_ui/material_ui.dart';

/// The app's icon-only floating action. Visuals come from the app theme.
/// Place it in Scaffold.floatingActionButton for safe-area and snackbar avoidance.
class AppFloatingActionButton extends StatelessWidget {
  const AppFloatingActionButton({
    super.key,
    required this.heroTag,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final Object heroTag;
  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FloatingActionButton(
    heroTag: heroTag,
    tooltip: tooltip,
    onPressed: onPressed,
    child: Icon(icon),
  );
}
