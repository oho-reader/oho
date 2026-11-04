import 'package:oho/ui/core/comics/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/ui/core/comics/list/item.dart';

final comicAnnotationsProvider = Provider<ComicAnnotations>((ref) {
  final favorites = ref.watch(favoritesSnapshotProvider);
  final history = ref.watch(historyEntriesProvider);
  return ComicAnnotations(
    favorites: favorites.asData?.value ?? const FavoritesSnapshot(),
    history: history.asData?.value ?? const [],
    loading: favorites.isLoading || history.isLoading,
    error: favorites.error ?? history.error,
  );
}, dependencies: [favoritesSnapshotProvider, historyEntriesProvider]);

class ComicAnnotations {
  ComicAnnotations({
    required this.favorites,
    required this.history,
    required this.loading,
    this.error,
  });
  final FavoritesSnapshot favorites;
  final List<HistoryEntry> history;
  final bool loading;
  final Object? error;
  late final _progress = {
    for (final entry in history) entry.identity.key: entry,
  };
  List<ComicListEntry> decorate(List<ComicListEntry> entries) {
    return [
      for (final entry in entries)
        ComicListEntry(
          id: entry.id,
          identity: entry.identity,
          title: entry.title,
          summary: entry.summary,
          cover: entry.cover,
          onOpen: entry.onOpen,
          footer: entry.footer,
          badge: entry.badge,
          useSourceMetadata: entry.useSourceMetadata,
          showSubtitle: entry.showSubtitle,
          showTags: entry.showTags,
          chapters: entry.chapters,
          isFavorite:
              entry.identity != null && favorites.contains(entry.identity!),
          coverLabel:
              _progress[entry.identity?.key]?.progressLabel ?? entry.coverLabel,
        ),
    ];
  }
}
