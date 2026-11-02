import 'package:material_ui/material_ui.dart';

import '../../models/comics/comics.dart';
import '../comic_detail/comic_detail_page.dart';
import 'comic_list_item.dart';
import 'library_metadata.dart';
import 'source_cover.dart';

/// Source recommendations use the same rows and library badges as result lists.
class SourceComicSliver extends StatelessWidget {
  const SourceComicSliver({super.key, required this.comics});

  final List<ComicSummary> comics;

  @override
  Widget build(BuildContext context) => LibraryView(
    builder: (context, metadata) {
      final entries = metadata.decorate([
        for (final comic in comics)
          ComicListEntry(
            id: comic.identity.key,
            identity: comic.identity,
            title: comic.title,
            summary: comic,
            cover: SourceCover(sourceId: comic.sourceId, url: comic.coverUrl),
            onOpen: () => openComicDetail(context, comic),
            useSourceMetadata: true,
          ),
      ]);
      return SliverList.builder(
        itemCount: entries.length,
        itemBuilder: (context, index) => ComicListItem(
          key: ValueKey(entries[index].id),
          entry: entries[index],
        ),
      );
    },
  );
}
