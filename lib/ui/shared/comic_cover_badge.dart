import 'package:material_ui/material_ui.dart';

/// One favorite/progress marker for covers in every list and grid.
class ComicCoverBadge extends StatelessWidget {
  const ComicCoverBadge({super.key, required this.isFavorite, this.label});

  final bool isFavorite;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: const BorderRadius.only(bottomRight: Radius.circular(6)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isFavorite)
              Icon(Icons.bookmark, size: 16, color: colors.onPrimary),
            if (isFavorite && label != null) const SizedBox(width: 4),
            if (label != null)
              Text(
                label!,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colors.onPrimary,
                  fontWeight: FontWeight.bold,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
