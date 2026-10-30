import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../models/home/home.dart';
import '../downloads/downloads_controller.dart';
import '../local/local_controller.dart';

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
          final downloaded = ref
              .watch(downloadedChaptersProvider)
              .asData
              ?.value;
          final local = ref.watch(localComicsProvider).asData?.value;
          return Stream.value(
            _preview([
              for (final chapter in downloaded ?? []) chapter.comic,
              for (final comic in local ?? []) comic.summary,
            ]),
          );
      }
    });
