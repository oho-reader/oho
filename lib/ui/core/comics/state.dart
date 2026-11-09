import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/imported_comic.dart';

final downloadedChaptersProvider =
    StreamProvider.autoDispose<List<ChapterDownloadInfo>>((ref) {
      final downloads = ref.watch(downloadsProvider);
      if (downloads == null) return Stream.value(const []);
      // Page progress changes queue state, not published offline content.
      return Stream<List<ChapterDownloadInfo>>.multi((sink) {
        void changed() => sink.add(downloads.chapters);
        downloads.queue.addListener(changed);
        changed();
        sink.onCancel = () => downloads.queue.removeListener(changed);
      }).distinct(listEquals);
    });

/// Published chapters only. The full comic key prevents cross-source matches.
final downloadedChapterIdsProvider = Provider.autoDispose
    .family<Set<String>, String>((ref, comicKey) {
      final chapters = ref.watch(downloadedChaptersProvider).asData?.value;
      return Set.unmodifiable({
        for (final chapter in chapters ?? const <ChapterDownloadInfo>[])
          if (chapter.comic.identity.key == comicKey) chapter.chapter.id,
      });
    });

/// Display names update when sources are installed, renamed, or removed.
/// Callers fall back to the source ID when it is not installed.
final sourceNamesProvider = Provider<Map<String, String>>((ref) {
  final sources = ref.watch(sourceCatalogProvider);
  sources?.addListener(ref.invalidateSelf);
  ref.onDispose(() => sources?.removeListener(ref.invalidateSelf));
  return Map.unmodifiable({
    for (final source in sources?.installed ?? [])
      source.manifest.id: source.manifest.name,
    'local': 'Local',
  });
}, dependencies: [sourceCatalogProvider]);

final historyEntriesProvider = StreamProvider<List<HistoryEntry>>((ref) {
  return ref.watch(historyProvider)?.watch() ?? Stream.value(const []);
}, dependencies: [historyProvider]);

final readLaterEntriesProvider = StreamProvider<List<ComicSummary>>(
  (ref) => ref.watch(readLaterProvider)?.watch() ?? Stream.value(const []),
  dependencies: [readLaterProvider],
);

final favoritesSnapshotProvider = StreamProvider<FavoritesSnapshot>((ref) {
  return ref.watch(favoritesProvider)?.watch() ??
      Stream.value(const FavoritesSnapshot());
}, dependencies: [favoritesProvider]);

final localComicsProvider = StreamProvider<List<ImportedComic>>((ref) {
  return ref.watch(localCatalogProvider)?.watch() ?? Stream.value(const []);
});

final deleteHistoryEntriesProvider = Provider(
  (ref) => (Iterable<ComicIdentity> identities) async {
    await ref.read(historyProvider)?.delete(identities);
  },
  dependencies: [historyProvider],
);
final deleteReadLaterEntriesProvider = Provider(
  (ref) => (Iterable<ComicIdentity> identities) async {
    await ref.read(readLaterProvider)?.delete(identities);
  },
  dependencies: [readLaterProvider],
);
final refreshComicInformationProvider = Provider(
  (ref) => (ComicSummary comic) async {
    await ref.read(comicsProvider).refreshInformation(comic);
  },
  dependencies: [comicsProvider],
);
