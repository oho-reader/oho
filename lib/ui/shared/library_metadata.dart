import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/favorites/favorites.dart';
import '../../models/history/history.dart';
import '../../services/source/catalog.dart';
import '../favorites/favorites_controller.dart';
import '../history/history_controller.dart';
import 'comic_list.dart';
import '../favorites/favorite_selection_page.dart';

/// Joins library metadata at the page boundary, keeping the shared list generic.
class LibraryView extends ConsumerWidget {
  const LibraryView({super.key, required this.builder});

  final Widget Function(BuildContext, LibraryMetadata) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(favoritesSnapshotProvider);
    final history = ref.watch(historyEntriesProvider);
    return builder(
      context,
      LibraryMetadata(
        store: ref.watch(favoritesProvider),
        sources: ref.watch(sourceCatalogProvider),
        onAdded: () {
          if (!context.mounted) return;
          ref.invalidate(networkFavoriteFoldersProvider);
          ref.invalidate(networkFavoriteComicsProvider);
        },
        favorites: favorites.asData?.value ?? const FavoritesSnapshot(),
        history: history.asData?.value ?? const [],
        loading: favorites.isLoading || history.isLoading,
        error: favorites.error ?? history.error,
      ),
    );
  }
}

class LibraryMetadata {
  LibraryMetadata({
    required this.store,
    required this.favorites,
    required this.history,
    required this.loading,
    this.sources,
    this.onAdded,
    this.error,
  });

  final Favorites? store;
  final SourceService? sources;
  final VoidCallback? onAdded;
  final FavoritesSnapshot favorites;
  final List<HistoryEntry> history;
  final bool loading;
  final Object? error;

  List<ComicListEntry> decorate(List<ComicListEntry> entries) {
    final progress = {for (final entry in history) entry.identity.key: entry};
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
          subtitle: entry.subtitle,
          chapters: entry.chapters,
          isFavorite:
              entry.identity != null && favorites.contains(entry.identity!),
          coverLabel: progress[entry.identity?.key] == null
              ? entry.coverLabel
              : '${progress[entry.identity?.key]!.pageIndex + 1}/${progress[entry.identity?.key]!.pageCount}',
        ),
    ];
  }

  Future<bool> Function(Set<String>)? addAction(
    BuildContext context,
    List<ComicListEntry> entries,
  ) {
    final target = store;
    if (target == null) return null;
    return (ids) async {
      try {
        return await openAddToFavorites(context, target, [
          for (final entry in entries)
            if (entry.selectionIds.any(ids.contains) && entry.identity != null)
              FavoriteItem(
                entry.identity!,
                entry.title,
                summary: entry.summary,
              ),
        ], sources: sources);
      } finally {
        // A website may acknowledge only part of a bulk write before failing.
        onAdded?.call();
      }
    };
  }
}
