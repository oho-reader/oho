import 'package:material_ui/material_ui.dart';

/// A destructive menu action uses both an explicit icon and the error color.
class DestructiveMenuLabel extends StatelessWidget {
  const DestructiveMenuLabel(
    this.label, {
    super.key,
    this.icon = Icons.delete_outline,
  });

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 12),
        Flexible(
          child: Text(label, style: TextStyle(color: color)),
        ),
      ],
    );
  }
}
