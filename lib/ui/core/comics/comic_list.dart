import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';

class ComicGrid extends StatelessWidget {
  const ComicGrid({
    super.key,
    required this.entries,
    this.selectedIds,
    this.onSelect,
    this.onLongPress,
  });
  final List<ComicListEntry> entries;
  final Set<String>? selectedIds;
  final ValueChanged<String>? onSelect;
  final ValueChanged<String>? onLongPress;

  @override
  Widget build(BuildContext context) => GridView.builder(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 16, 24, 16),
    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 180,
      mainAxisExtent:
          166 +
          128 *
              (MediaQuery.textScalerOf(context).scale(11) / 11).clamp(
                1.0,
                double.infinity,
              ),
      crossAxisSpacing: 12,
      mainAxisSpacing: 16,
    ),
    itemCount: entries.length,
    itemBuilder: (context, index) {
      final entry = entries[index];
      final selected = selectedIds?.contains(entry.id) == true;
      return Material(
        key: ValueKey(entry.id),
        color: selected
            ? Theme.of(context).colorScheme.secondaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelect == null ? entry.onOpen : () => onSelect!(entry.id),
          onLongPress: () => onLongPress?.call(entry.id),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 160,
                width: double.infinity,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: FittedBox(fit: BoxFit.cover, child: entry.cover),
                    ),
                    if (entry.isFavorite || entry.coverLabel != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        child: ComicCoverBadge(
                          isFavorite: entry.isFavorite,
                          label: entry.coverLabel,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: IgnorePointer(
                  ignoring: selectedIds != null,
                  child: ComicListItemContent(entry: entry),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Renders caller-prepared entries without resolving library annotations.
/// Selection and page-level actions belong to callers.
class ComicList extends StatelessWidget {
  const ComicList({
    super.key,
    required this.entries,
    this.selectedIds,
    this.onSelect,
    this.onLongPress,
    this.expandedIds = const {},
    this.onToggleExpanded,
    this.physics,
    this.sectionTitle,
  });

  /// A heading is rendered when the caller-provided section changes.
  /// Callers keep entries from the same section contiguous.
  final String? Function(ComicListEntry entry)? sectionTitle;
  final ScrollPhysics? physics;
  final List<ComicListEntry> entries;
  final Set<String>? selectedIds;
  final ValueChanged<String>? onSelect;
  final ValueChanged<String>? onLongPress;
  final Set<String> expandedIds;
  final ValueChanged<String>? onToggleExpanded;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: physics,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final selected =
            selectedIds != null &&
            entry.selectionIds.every(selectedIds!.contains);
        final section = sectionTitle?.call(entry);
        final startsSection =
            section != null &&
            (index == 0 || sectionTitle?.call(entries[index - 1]) != section);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (startsSection)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Text(
                  section,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ComicListItem(
              key: ValueKey(entry.id),
              entry: entry,
              selected: selected,
              selecting: selectedIds != null,
              onTap: onSelect == null
                  ? entry.onOpen
                  : () => onSelect!(entry.id),
              onLongPress: onLongPress == null
                  ? null
                  : () => onLongPress!(entry.id),
              trailing: selectedIds != null && entry.chapters.length > 1
                  ? IconButton(
                      tooltip: expandedIds.contains(entry.id) ? '收起章节' : '展开章节',
                      onPressed: () => onToggleExpanded?.call(entry.id),
                      icon: Icon(
                        expandedIds.contains(entry.id)
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                    )
                  : null,
            ),
            if (selectedIds != null && expandedIds.contains(entry.id))
              for (final chapter in entry.chapters)
                ListTile(
                  key: ValueKey(chapter.id),
                  contentPadding: const EdgeInsets.only(left: 40, right: 16),
                  title: Text(chapter.title),
                  subtitle: chapter.group == null ? null : Text(chapter.group!),
                  selected: selectedIds!.contains(chapter.id),
                  selectedColor: Theme.of(context).colorScheme.onSurface,
                  selectedTileColor: Theme.of(context)
                      .colorScheme
                      .secondaryContainer,
                  onTap: onSelect == null ? null : () => onSelect!(chapter.id),
                ),
          ],
        );
      },
    );
  }
}
