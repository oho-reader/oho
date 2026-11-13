import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';

/// Source recommendations render the same caller-prepared rows as result lists.
class SourceComicSliver extends StatelessWidget {
  const SourceComicSliver({super.key, required this.entries});

  final List<ComicListEntry> entries;

  @override
  Widget build(BuildContext context) => SliverList.builder(
    itemCount: entries.length,
    itemBuilder: (context, index) =>
        ComicListItem(key: ValueKey(entries[index].id), entry: entries[index]),
  );
}
