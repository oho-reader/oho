import 'dart:convert';

import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';

/// Local favorites survive removal or unavailability of their content source.
class FavoritesRepository {
  FavoritesRepository(this._repository, {this.log});
  final FavoritesStore _repository;
  final AppLog? log;

  Future<T> _write<T>(String title, Future<T> Function() action) async {
    try {
      return await action();
    } catch (error, stack) {
      log?.failure('favorites', title, error, stack);
      rethrow;
    }
  }

  FavoritesSnapshot _snapshot(FavoritesRecords records) => FavoritesSnapshot(
    lists: [for (final row in records.lists) (id: row.id, name: row.name)],
    comics: [
      for (final row in records.comics)
        (
          source: row.source,
          comicId: row.comicId,
          title: row.title,
          addedAt: row.addedAt,
        ),
    ],
    memberships: [
      for (final row in records.memberships)
        (
          listId: row.listId,
          source: row.source,
          comicId: row.comicId,
          addedAt: row.addedAt,
        ),
    ],
    summaries: {
      for (final row in records.comics)
        if (row.metadata != null)
          ComicIdentity(row.source, row.comicId).key: ComicSummary.fromJson(
            row.source,
            jsonDecode(row.metadata!) as Map,
          ),
    },
    customOrders: {
      for (final list in records.lists)
        list.id:
            (records.memberships.where((m) => m.listId == list.id).toList()
                  ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)))
                .map((m) => ComicIdentity(m.source, m.comicId).key)
                .toList(),
    },
    lastVisitedListId: records.lastVisitedListId,
  );

  Stream<FavoritesSnapshot> watch() => _repository.watch().map(_snapshot);
  Future<FavoritesSnapshot> load() async => _snapshot(await _repository.load());

  String _name(String value) {
    final name = value.trim();
    if (name.isEmpty) throw ArgumentError('列表名称不能为空');
    if (name == '全部收藏' || name == '全部') throw ArgumentError('不能使用特殊列表名称');
    return name;
  }

  Future<int> createList(String name) => _write(
    'Create favorite folder failed',
    () => _repository.createList(_name(name)),
  );
  Future<void> renameList(int id, String name) => _write(
    'Rename favorite folder failed',
    () => _repository.renameList(id, _name(name)),
  );
  Future<void> rememberList(int? listId) => _write(
    'Save selected favorite folder failed',
    () => _repository.rememberList(listId),
  );

  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) async {
    if (listIds.isEmpty) throw ArgumentError('请至少选择一个列表');
    await _repository.add(
      items.map(
        (item) => (
          source: item.identity.source,
          id: item.identity.id,
          title: item.title,
        ),
      ),
      listIds,
      metadata: _metadata(items),
    );
  }

  Future<void> setLists(FavoriteItem item, Set<int> listIds) =>
      _repository.setLists(
        (source: item.identity.source, id: item.identity.id, title: item.title),
        listIds,
        metadata: _metadata([item]),
      );

  Future<void> remove(Iterable<ComicIdentity> comics, {int? listId}) =>
      _repository.remove(
        comics.map((comic) => (source: comic.source, id: comic.id)),
        listId: listId,
      );
  Future<void> deleteList(int id) =>
      _write('Delete favorite folder failed', () => _repository.deleteList(id));
  Future<void> reorderLists(List<int> ids) => _write(
    'Save favorite folder order failed',
    () => _repository.reorderLists(ids),
  );
  Future<void> reorderComics(int id, List<String> keys) => _write(
    'Save favorite comic order failed',
    () => _repository.reorderComics(id, keys),
  );
  Future<String?> view(String key) => _repository.view(key);
  Future<void> saveView(String key, String data) => _write(
    'Save favorite view settings failed',
    () => _repository.saveView(key, data),
  );

  Map<String, String> _metadata(Iterable<FavoriteItem> items) => {
    for (final item in items)
      if (item.summary case final summary?)
        item.identity.key: jsonEncode(summary.toJson()),
  };

  /// Called only after every remote page has been fetched. Target creation and
  /// membership writes share one transaction, so failures leave no partial copy.
  Future<int> copyToLocal(
    List<FavoriteItem> items, {
    int? listId,
    String? name,
  }) {
    if (listId == null && name == null) throw ArgumentError('请选择目标文件夹');
    return _write(
      'Copy network favorites to local failed',
      () => _repository.copyToLocal(
        items.map(
          (item) => (
            source: item.identity.source,
            id: item.identity.id,
            title: item.title,
          ),
        ),
        listId: listId,
        name: name == null ? null : _name(name),
        metadata: _metadata(items),
      ),
    );
  }
}
