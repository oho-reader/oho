import 'package:drift/drift.dart';

import '../../content/reading_position.dart';
import '../../database/app_database.dart';

class FavoriteItem {
  const FavoriteItem(this.identity, this.title);

  final ComicIdentity identity;
  final String title;
}

extension FavoriteComicIdentity on FavoriteComic {
  ComicIdentity get identity => ComicIdentity(source, comicId);
}

class FavoritesSnapshot {
  const FavoritesSnapshot({
    this.lists = const [],
    this.comics = const [],
    this.memberships = const [],
    this.defaultListId,
  });

  final List<FavoriteList> lists;
  final List<FavoriteComic> comics;
  final List<FavoriteMembership> memberships;
  final int? defaultListId;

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

/// Owns collection membership, orphan cleanup and the default list atomically.
/// Source/file deletion never removes these independent local records.
class FavoritesStore {
  FavoritesStore(this._database);

  final AppDatabase _database;
  int _lastTime = 0;

  int _timestamp() {
    final now = DateTime.now().microsecondsSinceEpoch;
    return _lastTime = now > _lastTime ? now : _lastTime + 1;
  }

  Stream<FavoritesSnapshot> watch() => _database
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

  Future<FavoritesSnapshot> load() => _database.transaction(() async {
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
    return FavoritesSnapshot(
      lists: lists,
      comics: comics,
      memberships: memberships,
      defaultListId: settings?.defaultListId,
    );
  });

  String _name(String value) {
    final name = value.trim();
    if (name.isEmpty) throw ArgumentError('列表名称不能为空');
    if (name == '全部收藏') throw ArgumentError('不能使用特殊列表名称');
    return name;
  }

  Future<int> createList(String name) => _database
      .into(_database.favoriteLists)
      .insert(FavoriteListsCompanion.insert(name: _name(name)));

  Future<void> renameList(int id, String name) async {
    await (_database.update(_database.favoriteLists)
          ..where((t) => t.id.equals(id)))
        .write(FavoriteListsCompanion(name: Value(_name(name))));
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

  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) =>
      _database.transaction(() async {
        if (listIds.isEmpty) throw ArgumentError('请至少选择一个列表');
        await _checkLists(listIds);
        for (final item in items) {
          final comic = item.identity;
          await _database
              .into(_database.favoriteComics)
              .insert(
                FavoriteComic(
                  source: comic.source,
                  comicId: comic.id,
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
                    source: comic.source,
                    comicId: comic.id,
                    addedAt: _timestamp(),
                  ),
                  mode: InsertMode.insertOrIgnore,
                );
          }
        }
      });

  Future<void> _cleanOrphans() async {
    await _database.customUpdate(
      'DELETE FROM favorite_comics WHERE NOT EXISTS '
      '(SELECT 1 FROM favorite_memberships m WHERE m.source = favorite_comics.source AND m.comic_id = favorite_comics.comic_id)',
      updates: {_database.favoriteComics},
    );
  }

  /// Null denotes the special all-favorites list and removes every membership.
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
    await (_database.update(_database.favoriteSettings)
          ..where((t) => t.defaultListId.equals(id)))
        .write(const FavoriteSettingsCompanion(defaultListId: Value(null)));
    await _cleanOrphans();
  });
}
