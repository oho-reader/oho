import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../models/favorites/favorites.dart';

final favoritesSnapshotProvider = StreamProvider.autoDispose<FavoritesSnapshot>(
  (ref) {
    return ref.watch(favoritesProvider)?.watch() ??
        Stream.value(const FavoritesSnapshot());
  },
  dependencies: [favoritesProvider],
);

final favoritesControllerProvider =
    NotifierProvider.autoDispose<FavoritesController, int?>(
      FavoritesController.new,
      dependencies: [favoritesProvider, favoritesSnapshotProvider],
    );

class FavoritesController extends Notifier<int?> {
  bool _initialized = false;
  int? _selectedId;
  Favorites? _source;

  @override
  int? build() {
    final source = ref.watch(favoritesProvider);
    if (!identical(_source, source)) {
      _source = source;
      _initialized = false;
      _selectedId = null;
    }
    final snapshot = ref.watch(favoritesSnapshotProvider).asData?.value;
    if (snapshot == null) return _selectedId;
    if (!_initialized) {
      _selectedId = snapshot.defaultListId;
      _initialized = true;
    }
    if (_selectedId != null &&
        !snapshot.lists.any((list) => list.id == _selectedId)) {
      _selectedId = null;
    }
    return _selectedId;
  }

  void select(int? id) {
    _initialized = true;
    state = _selectedId = id;
  }

  Future<void> setDefault(int? id) async =>
      ref.read(favoritesProvider)?.setDefault(id);

  Future<void> deleteList(int id) async =>
      ref.read(favoritesProvider)?.deleteList(id);

  Future<void> remove(Iterable<ComicIdentity> comics, {int? listId}) async =>
      ref.read(favoritesProvider)?.remove(comics, listId: listId);
}
