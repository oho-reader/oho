import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';

/// Builds, annotates, and projects source comic list entries with shared wiring.
List<ComicListEntry> prepareSourceComicEntries(
  WidgetRef ref,
  Iterable<ComicSummary> comics, {
  required void Function(ComicSummary comic) onOpen,
  String Function(ComicSummary comic)? idOf,
  Key Function(ComicSummary comic)? coverKey,
}) {
  final display = ref.watch(comicDisplayProvider);
  final annotations = ref.watch(comicAnnotationsProvider);
  final content = ref.watch(comicRepositoryProvider);
  return display.prepare(
    annotations.decorate([
      for (final comic in comics)
        ComicListEntry(
          id: idOf?.call(comic) ?? comic.id,
          identity: comic.identity,
          title: comic.title,
          summary: comic,
          cover: ComicThumbnail(
            key: coverKey?.call(comic),
            content: content,
            summary: comic,
          ),
          onOpen: () => onOpen(comic),
          scene: ComicListScene.source,
        ),
    ]),
  );
}
