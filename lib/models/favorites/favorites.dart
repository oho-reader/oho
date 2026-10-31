import 'dart:convert';

import '../../database/repositories/favorites.dart';
import '../comics/comics.dart';

class FavoriteItem {
  const FavoriteItem(this.identity, this.title, {this.summary});
  final ComicIdentity identity;
  final String title;
  final ComicSummary? summary;
}

// Immutable business values, independent of Drift-generated row types.
typedef FavoriteList = ({int id, String name});
typedef FavoriteMembership = ({
  int listId,
  String source,
  String comicId,
  int addedAt,
});
typedef FavoriteComic = ({
  String source,
  String comicId,
  String title,
  int addedAt,
});

extension FavoriteComicIdentity on FavoriteComic {
  ComicIdentity get identity => ComicIdentity(source, comicId);
}

class FavoritesSnapshot {
  const FavoritesSnapshot({
    this.lists = const [],
    this.comics = const [],
    this.memberships = const [],
    this.lastVisitedListId,
    this.summaries = const {},
    this.customOrders = const {},
  });

  final List<FavoriteList> lists;
  final List<FavoriteComic> comics;
  final List<FavoriteMembership> memberships;
  final int? lastVisitedListId;
  final Map<String, ComicSummary> summaries;
  final Map<int, List<String>> customOrders;

  ComicSummary summary(FavoriteComic comic) =>
      summaries[comic.identity.key] ??
      ComicSummary(
        sourceId: comic.source,
        id: comic.comicId,
        title: comic.title,
      );

  bool contains(ComicIdentity comic) =>
      comics.any((entry) => entry.identity.key == comic.key);

  List<FavoriteComic> inList(int? listId) {
    if (listId == null) return comics;
    final order = {
      for (final member in memberships.where((m) => m.listId == listId))
        ComicIdentity(member.source, member.comicId).key: member.addedAt,
    };
    return comics
        .where((comic) => order.containsKey(comic.identity.key))
        .toList()
      ..sort(
        (a, b) => order[b.identity.key]!.compareTo(order[a.identity.key]!),
      );
  }
}

/// Local favorites survive removal or unavailability of their content source.
class Favorites {
  Favorites(this._repository);
  final FavoritesRepository _repository;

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

  Future<int> createList(String name) => _repository.createList(_name(name));
  Future<void> renameList(int id, String name) =>
      _repository.renameList(id, _name(name));
  Future<void> rememberList(int? listId) => _repository.rememberList(listId);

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
  Future<void> deleteList(int id) => _repository.deleteList(id);
  Future<void> reorderLists(List<int> ids) => _repository.reorderLists(ids);
  Future<void> reorderComics(int id, List<String> keys) =>
      _repository.reorderComics(id, keys);
  Future<String?> view(String key) => _repository.view(key);
  Future<void> saveView(String key, String data) =>
      _repository.saveView(key, data);

  Map<String, String> _metadata(Iterable<FavoriteItem> items) => {
    for (final item in items)
      if (item.summary case final summary?)
        item.identity.key: jsonEncode({
          'id': summary.id,
          'title': summary.title,
          'coverUrl': summary.coverUrl,
          'tags': [for (final tag in summary.tags) tag.toJson()],
        }),
  };

  /// Called only after every remote page has been fetched. Target creation and
  /// membership writes share one transaction, so failures leave no partial copy.
  Future<int> copyToLocal(
    List<FavoriteItem> items, {
    int? listId,
    String? name,
  }) {
    if (listId == null && name == null) throw ArgumentError('请选择目标文件夹');
    return _repository.copyToLocal(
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
    );
  }
}
