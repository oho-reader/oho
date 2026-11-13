import 'package:flutter/foundation.dart';
import 'package:oho/domain/source.dart' show SourceException;
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/history.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/favorites_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/imported_comic.dart';

final favoritesViewModelProvider =
    NotifierProvider.autoDispose<FavoritesViewModel, int?>(
      FavoritesViewModel.new,
      dependencies: [
        favoritesRepositoryProvider,
        favoritesSnapshotProvider,
        sourceRepositoryProvider,
      ],
    );

class FavoritesViewModel extends Notifier<int?> {
  bool _initialized = false;
  int? _selectedId;
  FavoritesRepository? _source;
  Set<int> _listIds = {};

  @override
  int? build() {
    final source = ref.watch(favoritesRepositoryProvider);
    if (!identical(_source, source)) {
      _source = source;
      _initialized = false;
      _selectedId = null;
      _listIds = {};
    }
    final snapshot = ref.watch(favoritesSnapshotProvider).asData?.value;
    if (snapshot == null) return _selectedId;
    if (!_initialized) {
      _selectedId = snapshot.lastVisitedListId;
      _initialized = true;
    }
    final listIds = snapshot.lists.map((list) => list.id).toSet();
    if (_listIds.difference(listIds).isNotEmpty ||
        (_selectedId != null && !listIds.contains(_selectedId))) {
      _selectedId = null;
    }
    _listIds = listIds;
    return _selectedId;
  }

  Future<void> saveView(String key, FavoriteViewSettings settings) async =>
      ref.read(favoritesRepositoryProvider)?.saveView(key, settings.encode());
  Future<void> reorderComics(int id, List<String> keys) async =>
      ref.read(favoritesRepositoryProvider)?.reorderComics(id, keys);
  Future<void> reorderLists(List<String> ids) async => ref
      .read(favoritesRepositoryProvider)
      ?.reorderLists(ids.map(int.parse).toList());
  Future<void> deleteNetworkFolder(
    SourceFavoritesRepository service,
    NetworkFavoriteFolder folder,
  ) => service.delete(folder);
  Future<void> removeNetwork(
    SourceFavoritesRepository service,
    NetworkFavoriteFolder folder,
    List<String> ids,
  ) => service.remove(folder, ids);
  List<FavoriteComic> visibleComics(
    FavoritesSnapshot snapshot,
    int? listId,
    FavoriteViewSettings settings,
    List<HistoryEntry> history,
    String input, {
    required bool sort,
  }) {
    final progress = {for (final entry in history) entry.identity.key: entry};
    final query = input.trim().toLowerCase();
    final comics = snapshot.inList(listId).where((c) {
      final summary = snapshot.summary(c);
      return settings.includes(progress[summary.identity.key]) &&
          (query.isEmpty || summary.title.toLowerCase().contains(query));
    }).toList();
    List<String> authorNames(FavoriteComic comic) {
      final display = comic.source == 'local'
          ? importedComicDisplay
          : ref.read(sourceRepositoryProvider)?.registry.display(comic.source);
      return display?.authorNames(snapshot.summary(comic)) ?? const [];
    }

    if (sort) {
      final authors = settings.sort == FavoriteSort.author
          ? {
              for (final comic in comics)
                comic.identity.key: authorNames(comic)
                    .map((name) => name.trim().toLowerCase())
                    .where((name) => name.isNotEmpty)
                    .join('、'),
            }
          : const <String, String>{};
      sortLocalFavorites(comics, settings, snapshot, listId, authors);
    }
    return comics;
  }

  Future<void> select(int? id) async {
    _initialized = true;
    state = _selectedId = id;
    await ref.read(favoritesRepositoryProvider)?.rememberList(id);
  }

  Future<void> deleteList(int id) async =>
      ref.read(favoritesRepositoryProvider)?.deleteList(id);

  Future<void> remove(Iterable<ComicIdentity> comics, {int? listId}) async =>
      ref.read(favoritesRepositoryProvider)?.remove(comics, listId: listId);
}

void sortLocalFavorites(
  List<FavoriteComic> comics,
  FavoriteViewSettings settings,
  FavoritesSnapshot snapshot,
  int? id,
  Map<String, String> authors,
) {
  if (settings.sort == FavoriteSort.custom && id != null) {
    final order = {
      for (final (index, key) in (snapshot.customOrders[id] ?? []).indexed)
        key: index,
    };
    comics.sort(
      (a, b) => (order[a.identity.key] ?? comics.length).compareTo(
        order[b.identity.key] ?? comics.length,
      ),
    );
    return;
  }
  final added = {
    for (final m in snapshot.memberships.where((m) => m.listId == id))
      ComicIdentity(m.source, m.comicId).key: m.addedAt,
  };
  comics.sort((a, b) {
    final int result;
    switch (settings.sort) {
      case FavoriteSort.titleAscending:
        result = a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case FavoriteSort.titleDescending:
        result = b.title.toLowerCase().compareTo(a.title.toLowerCase());
      case FavoriteSort.author:
        final first = authors[a.identity.key] ?? '';
        final second = authors[b.identity.key] ?? '';
        result = first.isEmpty != second.isEmpty
            ? first.isEmpty
                  ? 1
                  : -1
            : first.compareTo(second);
      case FavoriteSort.oldest:
      case FavoriteSort.custom:
        result = (added[a.identity.key] ?? a.addedAt).compareTo(
          added[b.identity.key] ?? b.addedAt,
        );
      case FavoriteSort.newest:
        result = (added[b.identity.key] ?? b.addedAt).compareTo(
          added[a.identity.key] ?? a.addedAt,
        );
    }
    return result == 0 ? a.identity.key.compareTo(b.identity.key) : result;
  });
}

Future<int> saveFavoriteList(
  FavoritesRepository store,
  FavoriteList? list,
  String name,
) async {
  final snapshot = await store.load();
  if (name.isEmpty) throw ArgumentError('列表名称不能为空');
  if (name == '全部收藏' ||
      name == '全部' ||
      snapshot.lists.any((item) => item.name == name && item.id != list?.id)) {
    throw ArgumentError('列表名称已存在');
  }
  if (list != null) {
    await store.renameList(list.id, name);
    return list.id;
  }
  return store.createList(name);
}

class FavoriteCopyViewModel extends ChangeNotifier {
  FavoriteCopyViewModel(this.store, this.service, this.folder);
  final FavoritesRepository store;
  final SourceFavoritesRepository service;
  final NetworkFavoriteFolder folder;
  late final lists = store.load();
  bool busy = false;
  bool committing = false;
  bool cancelled = false;
  bool _disposed = false;
  String? error;
  void _change(VoidCallback action) {
    action();
    if (!_disposed) notifyListeners();
  }

  Future<bool> copy(int? listId, String input) async {
    if (busy) return false;
    final name = input.trim();
    if (listId == null && name.isEmpty) {
      _change(() => error = '名称不能为空');
      return false;
    }
    _change(() {
      busy = true;
      error = null;
    });
    try {
      final snapshot = await store.load();
      if (_disposed || cancelled) return false;
      if (listId == null && snapshot.lists.any((l) => l.name == name)) {
        _change(() => error = '文件夹名称已存在');
        return false;
      }
      final comics = await service.allComics(
        folder.id,
        cancelled: () => cancelled,
      );
      if (_disposed || cancelled) return false;
      _change(() => committing = true);
      await store.copyToLocal(
        comics.map((c) => c.item).toList(),
        listId: listId,
        name: listId == null ? name : null,
      );
      return true;
    } catch (e) {
      if (!_disposed) {
        _change(
          () => error = e is SourceException
              ? e.message
              : e is ArgumentError
              ? '${e.message}'
              : '转换失败，请重试',
        );
      }
    } finally {
      if (!_disposed) {
        _change(() {
          busy = false;
          committing = false;
        });
      }
    }
    return false;
  }

  @override
  void dispose() {
    cancelled = true;
    _disposed = true;
    super.dispose();
  }
}

Future<String> saveNetworkFavoriteFolder(
  SourceFavoritesRepository service,
  NetworkFavoriteFolder? folder,
  String name,
) async {
  if (folder != null) {
    await service.rename(folder, name);
  } else {
    await service.create(name);
  }
  return name;
}
