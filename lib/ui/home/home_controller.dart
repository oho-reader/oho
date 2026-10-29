import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics.dart';
import '../../models/home.dart';

List<ComicSummary> _preview(Iterable<ComicSummary> comics) {
  final seen = <String>{};
  return comics.where((comic) => seen.add(comic.identity.key)).take(6).toList();
}

final homePreviewProvider = StreamProvider.autoDispose
    .family<List<ComicSummary>, HomeCard>((ref, card) {
      switch (card) {
        case HomeCard.history:
          return ref
                  .watch(historyProvider)
                  ?.watch()
                  .map(
                    (entries) =>
                        _preview(entries.map((entry) => entry.summary)),
                  ) ??
              Stream.value(const []);
        case HomeCard.readLater:
          return ref.watch(readLaterProvider)?.watch().map(_preview) ??
              Stream.value(const []);
        case HomeCard.localComics:
          return ref
                  .watch(localCatalogProvider)
                  ?.watch()
                  .map(
                    (comics) => _preview(comics.map((comic) => comic.summary)),
                  ) ??
              Stream.value(const []);
        case HomeCard.downloads:
          final downloads = ref.watch(downloadsProvider);
          if (downloads == null) return Stream.value(const []);
          final controller = StreamController<List<ComicSummary>>();
          void update() => controller.add(
            _preview([
              ...downloads.tasks.reversed.map((task) => task.content.comic),
              ...downloads.chapters.reversed.map((chapter) => chapter.comic),
            ]),
          );
          downloads.addListener(update);
          update();
          ref.onDispose(() {
            downloads.removeListener(update);
            unawaited(controller.close());
          });
          return controller.stream;
      }
    });
