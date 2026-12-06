import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/favorites_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';

/// Local favorites survive removal or unavailability of their content source.
class FavoritesRepository {
  FavoritesRepository(this._store, {this.log});
  final FavoritesStore _store;
  final AppLog? log;

  Future<T> _write<T>(String title, Future<T> Function() action) async {
    try {
      return await action();
    } catch (error, stack) {
      log?.error('favorites', title, error: error, stack: stack);
      rethrow;
    }
  }

  Stream<FavoritesSnapshot> watch() => _store.watch();
  Stream<Set<String>> watchKeys() => _store.watchKeys();
  Future<FavoritesSnapshot> load() => _store.load();

  String _name(String value) {
    final name = value.trim();
    if (name.isEmpty) throw ArgumentError('列表名称不能为空');
    if (name == '全部收藏' || name == '全部') throw ArgumentError('不能使用特殊列表名称');
    return name;
  }

  Future<int> createList(String name) => _write(
    'Create favorite folder failed',
    () => _store.createList(_name(name)),
  );
  Future<void> renameList(int id, String name) => _write(
    'Rename favorite folder failed',
    () => _store.renameList(id, _name(name)),
  );
  Future<void> rememberList(int? listId) => _write(
    'Save selected favorite folder failed',
    () => _store.rememberList(listId),
  );

  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) async {
    if (listIds.isEmpty) throw ArgumentError('请至少选择一个列表');
    await _store.add(items, listIds);
  }

  Future<void> setLists(FavoriteItem item, Set<int> listIds) =>
      _store.setLists(item, listIds);

  Future<void> remove(Iterable<ComicIdentity> comics, {int? listId}) =>
      _store.remove(comics, listId: listId);
  Future<void> deleteList(int id) =>
      _write('Delete favorite folder failed', () => _store.deleteList(id));
  Future<void> reorderLists(List<int> ids) => _write(
    'Save favorite folder order failed',
    () => _store.reorderLists(ids),
  );
  Future<void> reorderComics(int id, List<String> keys) => _write(
    'Save favorite comic order failed',
    () => _store.reorderComics(id, keys),
  );
  Future<String?> view(String key) => _store.view(key);
  Future<void> saveView(String key, String data) => _write(
    'Save favorite view settings failed',
    () => _store.saveView(key, data),
  );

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
      () => _store.copyToLocal(
        items,
        listId: listId,
        name: name == null ? null : _name(name),
      ),
    );
  }
}
