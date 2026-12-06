import 'package:drift/drift.dart';
import 'package:oho/data/services/database/app_database.dart' as db;
import 'package:oho/data/stores/comic_snapshots_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';

/// SQLite access for favorites. Business validation belongs to the favorites model.
class FavoritesStore {
  FavoritesStore(this._database, [ComicSnapshotsStore? snapshots])
    : _snapshots = snapshots ?? ComicSnapshotsStore(_database);

  final db.AppDatabase _database;
  final ComicSnapshotsStore _snapshots;
  int _lastTime = 0;

  int _timestamp() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return _lastTime = now > _lastTime ? now : _lastTime + 1;
  }

  Stream<FavoritesSnapshot> watch() => _snapshots.watch({
    _database.favoriteLists,
    _database.favoriteComics,
    _database.favoriteMemberships,
    _database.favoriteSettings,
  }, _load);

  Stream<Set<String>> watchKeys() => _database
      .customSelect(
        'SELECT source, comic_id FROM favorite_comics',
        readsFrom: {_database.favoriteComics},
      )
      .watch()
      .map(
        (rows) => {
          for (final row in rows)
            ComicIdentity(
              row.read<String>('source'),
              row.read<String>('comic_id'),
            ).key,
        },
      );

  Future<FavoritesSnapshot> load() => _database.transaction(_load);

  Future<FavoritesSnapshot> _load() async {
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
    final summaries = await _snapshots.loadMany(
      comics.map((row) => ComicIdentity(row.source, row.comicId)),
    );
    final byList = <int, List<db.FavoriteMembership>>{};
    for (final membership in memberships) {
      byList.putIfAbsent(membership.listId, () => []).add(membership);
    }
    for (final entries in byList.values) {
      entries.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    }
    return FavoritesSnapshot(
      lists: [for (final row in lists) (id: row.id, name: row.name)],
      comics: [
        for (final row in comics)
          (
            source: row.source,
            comicId: row.comicId,
            title:
                summaries[ComicIdentity(row.source, row.comicId).key]?.title ??
                row.title,
            addedAt: row.addedAt,
          ),
      ],
      memberships: [
        for (final row in memberships)
          (
            listId: row.listId,
            source: row.source,
            comicId: row.comicId,
            addedAt: row.addedAt,
          ),
      ],
      summaries: summaries,
      customOrders: {
        for (final list in lists)
          list.id: [
            for (final m in byList[list.id] ?? const <db.FavoriteMembership>[])
              ComicIdentity(m.source, m.comicId).key,
          ],
      },
      lastVisitedListId: settings?.lastVisitedListId,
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
          db.FavoriteListsCompanion.insert(name: name, sortOrder: Value(order)),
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
          .write(db.FavoriteListsCompanion(sortOrder: Value(index)));
    }
  });

  Future<void> reorderComics(int listId, List<String> keys) =>
      _database.transaction(() async {
        await _checkLists({listId});
        final rows = await (_database.select(
          _database.favoriteMemberships,
        )..where((t) => t.listId.equals(listId))).get();
        final identities = {
          for (final row in rows)
            ComicIdentity(row.source, row.comicId).key: row,
        };
        if (keys.toSet().length != keys.length ||
            keys.length != rows.length ||
            !keys.toSet().containsAll(identities.keys)) {
          throw StateError('收藏内容已变化，请重新打开排序');
        }
        await _database.batch((batch) {
          for (final (index, key) in keys.indexed) {
            final row = identities[key]!;
            batch.update(
              _database.favoriteMemberships,
              db.FavoriteMembershipsCompanion(sortOrder: Value(index)),
              where: (t) =>
                  t.listId.equals(listId) &
                  t.source.equals(row.source) &
                  t.comicId.equals(row.comicId),
            );
          }
        });
      });

  Future<String?> view(String key) async => (await (_database.select(
    _database.favoriteViews,
  )..where((t) => t.key.equals(key))).getSingleOrNull())?.data;

  Future<void> saveView(String key, String data) => _database
      .into(_database.favoriteViews)
      .insertOnConflictUpdate(db.FavoriteView(key: key, data: data));

  Future<int> copyToLocal(
    Iterable<FavoriteItem> items, {
    int? listId,
    String? name,
  }) => _database.transaction(() async {
    final target = listId ?? await createList(name!);
    await add(items, {target});
    return target;
  });

  Future<void> renameList(int id, String name) async {
    await (_database.update(_database.favoriteLists)
          ..where((t) => t.id.equals(id)))
        .write(db.FavoriteListsCompanion(name: Value(name)));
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
          db.FavoriteSettingsCompanion(
            id: const Value(0),
            lastVisitedListId: Value(listId),
          ),
        );
  });

  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) =>
      _database.transaction(() async {
        await _checkLists(listIds);
        final next = <int, int>{};
        if (listIds.isNotEmpty) {
          final placeholders = List.filled(listIds.length, '?').join(',');
          final maxRows = await _database
              .customSelect(
                'SELECT list_id, MAX(sort_order) AS max_order '
                'FROM favorite_memberships '
                'WHERE list_id IN ($placeholders) '
                'GROUP BY list_id',
                variables: [for (final id in listIds) Variable.withInt(id)],
                readsFrom: {_database.favoriteMemberships},
              )
              .get();
          for (final row in maxRows) {
            final maxOrder = row.readNullable<int>('max_order');
            if (maxOrder != null) {
              next[row.read<int>('list_id')] = maxOrder + 1;
            }
          }
        }
        for (final item in items) {
          await _snapshots.seed(
            item.summary ??
                ComicSummary(
                  sourceId: item.identity.source,
                  id: item.identity.id,
                  title: item.title,
                ),
          );
          await _database
              .into(_database.favoriteComics)
              .insert(
                db.FavoriteComic(
                  source: item.identity.source,
                  comicId: item.identity.id,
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
                  db.FavoriteMembership(
                    listId: listId,
                    sortOrder: next.update(
                      listId,
                      (value) => value + 1,
                      ifAbsent: () => 0,
                    ),
                    source: item.identity.source,
                    comicId: item.identity.id,
                    addedAt: _timestamp(),
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
          }
        }
      });

  Future<void> setLists(FavoriteItem item, Set<int> listIds) =>
      _database.transaction(() async {
        await _checkLists(listIds);
        await (_database.delete(_database.favoriteMemberships)..where(
              (t) =>
                  t.source.equals(item.identity.source) &
                  t.comicId.equals(item.identity.id) &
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
  Future<void> remove(Iterable<ComicIdentity> comics, {int? listId}) =>
      _database.transaction(() async {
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
