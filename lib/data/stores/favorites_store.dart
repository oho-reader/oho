import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart';
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/domain/comic.dart';

typedef StoredFavoriteList = ({int id, String name, int sortOrder});
typedef StoredFavoriteComic = ({
  String source,
  String comicId,
  String title,
  String? metadata,
  int addedAt,
});
typedef StoredFavoriteMembership = ({
  int listId,
  String source,
  String comicId,
  int addedAt,
  int sortOrder,
});

typedef FavoritesRecords = ({
  List<StoredFavoriteList> lists,
  List<StoredFavoriteComic> comics,
  List<StoredFavoriteMembership> memberships,
  int? lastVisitedListId,
});

/// SQLite access for favorites. Business validation belongs to the favorites model.
class FavoritesStore {
  FavoritesStore(this._database);

  final AppDatabase _database;
  int _lastTime = 0;

  int _timestamp() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return _lastTime = now > _lastTime ? now : _lastTime + 1;
  }

  Stream<FavoritesRecords> watch() => _database
      .customSelect(
        // Drift caches watches by SQL and arguments, not by readsFrom.
        'SELECT 1 AS favorites_watch',
        readsFrom: {
          _database.favoriteLists,
          _database.favoriteComics,
          _database.favoriteMemberships,
          _database.favoriteSettings,
          _database.comicSnapshots,
        },
      )
      .watch()
      .asyncMap((_) => load());

  Future<FavoritesRecords> load() => _database.transaction(() async {
    final lists =
        await (_database.select(_database.favoriteLists)..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.id),
            ]))
            .get();
    final comics =
        await (_database.select(_database.favoriteComics)..orderBy([
              (t) => OrderingTerm.desc(t.addedAt),
              (t) => OrderingTerm.asc(t.source),
              (t) => OrderingTerm.asc(t.comicId),
            ]))
            .get();
    final memberships = await _database
        .select(_database.favoriteMemberships)
        .get();
    final settings = await _database
        .select(_database.favoriteSettings)
        .getSingleOrNull();
    final content = await ComicSnapshotsStore(_database)
        .loadMany(comics.map((row) => ComicIdentity(row.source, row.comicId)));
    return (
      lists: [
        for (final row in lists)
          (id: row.id, name: row.name, sortOrder: row.sortOrder),
      ],
      comics: [for (final row in comics) _canonical(row, content)],
      memberships: [
        for (final row in memberships)
          (
            listId: row.listId,
            source: row.source,
            comicId: row.comicId,
            addedAt: row.addedAt,
            sortOrder: row.sortOrder,
          ),
      ],
      lastVisitedListId: settings?.lastVisitedListId,
    );
  });

  StoredFavoriteComic _canonical(
    FavoriteComic row,
    Map<String, Map<String, Object?>> content,
  ) {
    final json = content[ComicIdentity(row.source, row.comicId).key];
    return (
      source: row.source,
      comicId: row.comicId,
      title: json?['title'] as String? ?? row.title,
      metadata: json == null ? null : jsonEncode(json),
      addedAt: row.addedAt,
    );
  }

  Future<int> createList(String name) => _database.transaction(() async {
    final lists = await _database.select(_database.favoriteLists).get();
    final order =
        lists.fold<int>(-1, (n, row) => row.sortOrder > n ? row.sortOrder : n) +
        1;
    return _database
        .into(_database.favoriteLists)
        .insert(
          FavoriteListsCompanion.insert(name: name, sortOrder: Value(order)),
        );
  });

  Future<void> reorderLists(List<int> ids) => _database.transaction(() async {
    final lists = await _database.select(_database.favoriteLists).get();
    if (ids.toSet().length != ids.length ||
        ids.length != lists.length ||
        !ids.toSet().containsAll(lists.map((l) => l.id))) {
      throw StateError('收藏文件夹已变化，请重新打开排序');
    }
    for (final (index, id) in ids.indexed) {
      await (_database.update(_database.favoriteLists)
            ..where((t) => t.id.equals(id)))
          .write(FavoriteListsCompanion(sortOrder: Value(index)));
    }
  });

  Future<void> reorderComics(int listId, List<String> keys) =>
      _database.transaction(() async {
        await _checkLists({listId});
        final rows = await (_database.select(
          _database.favoriteMemberships,
        )..where((t) => t.listId.equals(listId))).get();
        final identities = {
          for (final row in rows) _key(row.source, row.comicId): row,
        };
        if (keys.toSet().length != keys.length ||
            keys.length != rows.length ||
            !keys.toSet().containsAll(identities.keys)) {
          throw StateError('收藏内容已变化，请重新打开排序');
        }
        for (final (index, key) in keys.indexed) {
          final row = identities[key]!;
          await (_database.update(_database.favoriteMemberships)..where(
                (t) =>
                    t.listId.equals(listId) &
                    t.source.equals(row.source) &
                    t.comicId.equals(row.comicId),
              ))
              .write(FavoriteMembershipsCompanion(sortOrder: Value(index)));
        }
      });

  String _key(String source, String id) => jsonEncode([source, id]);

  Future<String?> view(String key) async => (await (_database.select(
    _database.favoriteViews,
  )..where((t) => t.key.equals(key))).getSingleOrNull())?.data;
  Future<void> saveView(String key, String data) => _database
      .into(_database.favoriteViews)
      .insertOnConflictUpdate(FavoriteView(key: key, data: data));

  Future<int> copyToLocal(
    Iterable<({String source, String id, String title})> items, {
    int? listId,
    String? name,
    Map<String, String> metadata = const {},
  }) => _database.transaction(() async {
    final target = listId ?? await createList(name!);
    await add(items, {target}, metadata: metadata);
    return target;
  });

  Future<void> renameList(int id, String name) async {
    await (_database.update(_database.favoriteLists)
          ..where((t) => t.id.equals(id)))
        .write(FavoriteListsCompanion(name: Value(name)));
  }

  Future<void> _checkLists(Set<int> ids) async {
    final lists = await (_database.select(
      _database.favoriteLists,
    )..where((t) => t.id.isIn(ids))).get();
    if (lists.length != ids.length) throw StateError('收藏列表已不存在');
  }

  Future<void> rememberList(int? listId) => _database.transaction(() async {
    if (listId != null) await _checkLists({listId});
    await _database
        .into(_database.favoriteSettings)
        .insertOnConflictUpdate(
          FavoriteSettingsCompanion(
            id: const Value(0),
            lastVisitedListId: Value(listId),
          ),
        );
  });

  Future<void> add(
    Iterable<({String source, String id, String title})> items,
    Set<int> listIds, {
    Map<String, String> metadata = const {},
  }) => _database.transaction(() async {
    await _checkLists(listIds);
    final members = await _database.select(_database.favoriteMemberships).get();
    final next = <int, int>{};
    for (final member in members) {
      final value = member.sortOrder + 1;
      if (value > (next[member.listId] ?? 0)) next[member.listId] = value;
    }
    for (final item in items) {
      final raw = metadata[_key(item.source, item.id)];
      await ComicSnapshotsStore(_database).seed(
        item.source,
        item.id,
        raw == null
            ? {'id': item.id, 'title': item.title, 'fields': {}}
            : Map<String, Object?>.from(jsonDecode(raw) as Map),
      );
      await _database
          .into(_database.favoriteComics)
          .insert(
            FavoriteComic(
              source: item.source,
              comicId: item.id,
              title: item.title,
              metadata: null,
              addedAt: _timestamp(),
            ),
            mode: InsertMode.insertOrIgnore,
          );
      for (final listId in listIds) {
        await _database
            .into(_database.favoriteMemberships)
            .insert(
              FavoriteMembership(
                listId: listId,
                sortOrder: next.update(
                  listId,
                  (value) => value + 1,
                  ifAbsent: () => 0,
                ),
                source: item.source,
                comicId: item.id,
                addedAt: _timestamp(),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    }
  });

  Future<void> setLists(
    ({String source, String id, String title}) item,
    Set<int> listIds, {
    Map<String, String> metadata = const {},
  }) => _database.transaction(() async {
    await _checkLists(listIds);
    await (_database.delete(_database.favoriteMemberships)..where(
          (t) =>
              t.source.equals(item.source) &
              t.comicId.equals(item.id) &
              t.listId.isNotIn(listIds),
        ))
        .go();
    if (listIds.isNotEmpty) await add([item], listIds, metadata: metadata);
    await _cleanOrphans();
  });

  Future<void> _cleanOrphans() async {
    await _database.customUpdate(
      'DELETE FROM favorite_comics WHERE NOT EXISTS '
      '(SELECT 1 FROM favorite_memberships m WHERE m.source = favorite_comics.source AND m.comic_id = favorite_comics.comic_id)',
      updates: {_database.favoriteComics},
    );
  }

  /// Null removes every membership, including those in other lists.
  Future<void> remove(
    Iterable<({String source, String id})> comics, {
    int? listId,
  }) => _database.transaction(() async {
    for (final comic in comics) {
      await (_database.delete(_database.favoriteMemberships)..where(
            (t) =>
                t.source.equals(comic.source) &
                t.comicId.equals(comic.id) &
                (listId == null
                    ? const Constant(true)
                    : t.listId.equals(listId)),
          ))
          .go();
    }
    await _cleanOrphans();
  });

  Future<void> deleteList(int id) => _database.transaction(() async {
    await (_database.delete(
      _database.favoriteMemberships,
    )..where((t) => t.listId.equals(id))).go();
    await (_database.delete(
      _database.favoriteLists,
    )..where((t) => t.id.equals(id))).go();
    await rememberList(null);
    await _cleanOrphans();
  });
}
