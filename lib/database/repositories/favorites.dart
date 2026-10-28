import 'package:drift/drift.dart';

import '../database.dart';

typedef FavoritesRecords = ({
  List<FavoriteList> lists,
  List<FavoriteComic> comics,
  List<FavoriteMembership> memberships,
  int? defaultListId,
});

/// SQLite access for favorites. Business validation belongs to the favorites model.
class FavoritesRepository {
  FavoritesRepository(this._database);

  final AppDatabase _database;
  int _lastTime = 0;

  int _timestamp() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return _lastTime = now > _lastTime ? now : _lastTime + 1;
  }

  Stream<FavoritesRecords> watch() => _database
      .customSelect(
        'SELECT 1',
        readsFrom: {
          _database.favoriteLists,
          _database.favoriteComics,
          _database.favoriteMemberships,
          _database.favoriteSettings,
        },
      )
      .watch()
      .asyncMap((_) => load());

  Future<FavoritesRecords> load() => _database.transaction(() async {
    final lists = await (_database.select(
      _database.favoriteLists,
    )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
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
    return (
      lists: lists,
      comics: comics,
      memberships: memberships,
      defaultListId: settings?.defaultListId,
    );
  });

  Future<int> createList(String name) => _database
      .into(_database.favoriteLists)
      .insert(FavoriteListsCompanion.insert(name: name));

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

  Future<void> setDefault(int? listId) => _database.transaction(() async {
    if (listId != null) await _checkLists({listId});
    await _database
        .into(_database.favoriteSettings)
        .insertOnConflictUpdate(FavoriteSetting(id: 0, defaultListId: listId));
  });

  Future<void> add(
    Iterable<({String source, String id, String title})> items,
    Set<int> listIds,
  ) => _database.transaction(() async {
    await _checkLists(listIds);
    for (final item in items) {
      await _database
          .into(_database.favoriteComics)
          .insert(
            FavoriteComic(
              source: item.source,
              comicId: item.id,
              title: item.title,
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
    Set<int> listIds,
  ) => _database.transaction(() async {
    await _checkLists(listIds);
    await (_database.delete(_database.favoriteMemberships)..where(
          (t) =>
              t.source.equals(item.source) &
              t.comicId.equals(item.id) &
              t.listId.isNotIn(listIds),
        ))
        .go();
    if (listIds.isNotEmpty) await add([item], listIds);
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
    await (_database.update(_database.favoriteSettings)
          ..where((t) => t.defaultListId.equals(id)))
        .write(const FavoriteSettingsCompanion(defaultListId: Value(null)));
    await _cleanOrphans();
  });
}
