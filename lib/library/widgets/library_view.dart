import 'package:flutter/material.dart';

import '../../database/app_database.dart';
import '../../widgets/comic_list.dart';
import '../favorites/dialogs.dart';
import '../favorites/store.dart';
import '../history/store.dart';

/// Joins library metadata at the page boundary, keeping the shared list generic.
class LibraryView extends StatefulWidget {
  const LibraryView({
    super.key,
    this.favorites,
    this.history,
    required this.builder,
  });

  final FavoritesStore? favorites;
  final HistoryStore? history;
  final Widget Function(BuildContext, LibraryMetadata) builder;

  @override
  State<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<LibraryView> {
  Stream<FavoritesSnapshot>? _favorites;
  Stream<List<HistoryEntry>>? _history;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(LibraryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.favorites != widget.favorites ||
        oldWidget.history != widget.history) {
      _subscribe();
    }
  }

  void _subscribe() {
    _favorites = widget.favorites?.watch();
    _history = widget.history?.watch();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<FavoritesSnapshot>(
    stream: _favorites,
    initialData: widget.favorites == null ? const FavoritesSnapshot() : null,
    builder: (context, favorites) => StreamBuilder<List<HistoryEntry>>(
      stream: _history,
      initialData: widget.history == null ? const [] : null,
      builder: (context, history) => widget.builder(
        context,
        LibraryMetadata(
          store: widget.favorites,
          favorites: favorites.data ?? const FavoritesSnapshot(),
          history: history.data ?? const [],
          loading: !favorites.hasData || !history.hasData,
          error: favorites.error ?? history.error,
        ),
      ),
    ),
  );
}

class LibraryMetadata {
  LibraryMetadata({
    required this.store,
    required this.favorites,
    required this.history,
    required this.loading,
    this.error,
  });

  final FavoritesStore? store;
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
          cover: entry.cover,
          onOpen: entry.onOpen,
          footer: entry.footer,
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
    return (ids) => showAddToFavorites(context, target, [
      for (final entry in entries)
        if (ids.contains(entry.id) && entry.identity != null)
          FavoriteItem(entry.identity!, entry.title),
    ]);
  }
}
