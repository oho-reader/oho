import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/favorites/favorites.dart';
import '../../models/history/history.dart';
import '../../services/source/catalog.dart';
import '../../services/comics/cache.dart';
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
    final cache = ref.watch(sharedComicCacheProvider);
    return ListenableBuilder(
      listenable: cache,
      builder: (context, _) => builder(
        context,
        LibraryMetadata(
          cache: cache,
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
      ),
    );
  }
}

/// Adds local badges without making the presentation query library state.
class LibraryComicList extends StatelessWidget {
  const LibraryComicList({super.key, required this.entries, this.physics});

  final List<ComicListEntry> entries;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) => LibraryView(
    builder: (context, metadata) =>
        ComicList(entries: metadata.decorate(entries), physics: physics),
  );
}

class LibraryMetadata {
  LibraryMetadata({
    required this.store,
    required this.favorites,
    required this.history,
    required this.loading,
    this.sources,
    this.cache,
    this.onAdded,
    this.error,
  });

  final ComicCache? cache;
  final Favorites? store;
  final SourceService? sources;
  final VoidCallback? onAdded;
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
          title: entry.summary == null
              ? entry.title
              : cache?.resolve(entry.summary!).title ?? entry.title,
          summary: entry.summary == null
              ? null
              : cache?.resolve(entry.summary!) ?? entry.summary,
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
          coverLabel: _progress[entry.identity?.key] == null
              ? entry.coverLabel
              : '${_progress[entry.identity?.key]!.pageIndex + 1}/${_progress[entry.identity?.key]!.pageCount}',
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
