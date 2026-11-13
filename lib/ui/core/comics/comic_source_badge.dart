import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';

/// Fixed corner-label presentation, for both source names and source metadata.
class ComicSourceBadge extends StatelessWidget {
  const ComicSourceBadge({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: ComicListStyle.tagHorizontalPadding,
        vertical: ComicListStyle.tagVerticalPadding,
      ),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ComicListStyle.tag.copyWith(color: colors.onPrimaryContainer),
      ),
    );
  }
}
