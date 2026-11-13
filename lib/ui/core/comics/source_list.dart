import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/annotations.dart';

/// Source recommendations use the same rows and library badges as result lists.
class SourceComicSliver extends ConsumerWidget {
  const SourceComicSliver({
    super.key,
    required this.comics,
    required this.onOpen,
  });

  final List<ComicSummary> comics;
  final void Function(ComicSummary) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(comicAnnotationsProvider).decorate([
      for (final comic in comics)
        ComicListEntry(
          id: comic.identity.key,
          identity: comic.identity,
          title: comic.title,
          summary: comic,
          cover: ComicThumbnail(
            content: ref.watch(comicsProvider),
            summary: comic,
          ),
          onOpen: () => onOpen(comic),
          scene: ComicListScene.source,
        ),
    ]);
    return SliverList.builder(
      itemCount: entries.length,
      itemBuilder: (context, index) => ComicListItem(
        key: ValueKey(entries[index].id),
        entry: entries[index],
      ),
    );
  }
}
