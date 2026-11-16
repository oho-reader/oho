import 'dart:async';

import 'package:oho/domain/following.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/imported_comic.dart';

final downloadedChaptersProvider =
    StreamProvider.autoDispose<List<ChapterDownloadInfo>>((ref) {
      final downloads = ref.watch(downloadRepositoryProvider);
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
  final sources = ref.watch(sourceRepositoryProvider);
  sources?.addListener(ref.invalidateSelf);
  ref.onDispose(() => sources?.removeListener(ref.invalidateSelf));
  return Map.unmodifiable({
    for (final source in sources?.installed ?? [])
      source.manifest.id: source.manifest.name,
    'local': 'Local',
  });
}, dependencies: [sourceRepositoryProvider]);

final historyEntriesProvider = StreamProvider<List<HistoryEntry>>((ref) {
  return ref.watch(historyRepositoryProvider)?.watch() ??
      Stream.value(const []);
}, dependencies: [historyRepositoryProvider]);

final followingEntriesProvider = StreamProvider<List<FollowingEntry>>(
  (ref) =>
      ref.watch(followingRepositoryProvider)?.watch() ?? Stream.value(const []),
  dependencies: [followingRepositoryProvider],
);

final readLaterEntriesProvider = StreamProvider<List<ComicSummary>>(
  (ref) =>
      ref.watch(readLaterRepositoryProvider)?.watch() ?? Stream.value(const []),
  dependencies: [readLaterRepositoryProvider],
);

final favoritesSnapshotProvider = StreamProvider<FavoritesSnapshot>((ref) {
  return ref.watch(favoritesRepositoryProvider)?.watch() ??
      Stream.value(const FavoritesSnapshot());
}, dependencies: [favoritesRepositoryProvider]);

final localComicsProvider = StreamProvider<List<ImportedComic>>((ref) {
  return ref.watch(importedComicsRepositoryProvider)?.watch() ??
      Stream.value(const []);
});

final deleteHistoryEntriesProvider = Provider(
  (ref) => (Iterable<ComicIdentity> identities) async {
    await ref.read(historyRepositoryProvider)?.delete(identities);
  },
  dependencies: [historyRepositoryProvider],
);
final deleteReadLaterEntriesProvider = Provider(
  (ref) => (Iterable<ComicIdentity> identities) async {
    await ref.read(readLaterRepositoryProvider)?.delete(identities);
  },
  dependencies: [readLaterRepositoryProvider],
);
final refreshComicInformationProvider = Provider(
  (ref) => (ComicSummary comic) async {
    await ref.read(comicRepositoryProvider).refreshInformation(comic);
  },
  dependencies: [comicRepositoryProvider],
);
