import 'package:material_ui/material_ui.dart';

import '../../models/comics/comics.dart';
import '../comic_detail/comic_detail_page.dart';
import 'source_cover.dart';
import 'comic_metadata.dart';

class ComicStrip extends StatelessWidget {
  const ComicStrip({super.key, required this.comics});
  final List<ComicSummary> comics;
  @override
  Widget build(BuildContext context) => SizedBox(
    height:
        comics.any((comic) => comic.subtitle != null || comic.rating != null)
        ? 260
        : 225,
    child: ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      scrollDirection: Axis.horizontal,
      itemCount: comics.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, index) {
        final comic = comics[index];
        return SizedBox(
          width: 112,
          child: InkWell(
            onTap: () => openComicDetail(context, comic),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 112,
                  height: 150,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SourceCover(
                      sourceId: comic.sourceId,
                      url: comic.coverUrl,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(comic.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                ComicMetadata(comic: comic),
                if (comic.authors.isNotEmpty)
                  Text(
                    comic.authors.join(' / '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
