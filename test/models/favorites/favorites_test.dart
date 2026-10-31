import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/favorites/favorites.dart';

void main() {
  // 保留理由：修改归属会先移除旧收藏；无效目标不能导致用户原有收藏丢失。
  // 成本：内存 SQLite，无 Widget、网络或等待。
  test('Editing memberships is atomic and preserves retained membership timestamps', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final store = Favorites(FavoritesRepository(database));
    const item = FavoriteItem(ComicIdentity('online', 'one'), 'Saved');
    final a = await store.createList('A');
    final b = await store.createList('B');
    await store.add([item], {a, b});
    final before = await store.load();
    final retained = before.memberships.singleWhere((m) => m.listId == b);
    await expectLater(store.setLists(item, {-1}), throwsStateError);
    expect(
      (await store.load()).memberships.toSet(),
      before.memberships.toSet(),
    );
    await store.setLists(item, {b});
    expect((await store.load()).memberships.single, retained);
    await store.setLists(item, {});
    expect((await store.load()).contains(item.identity), isFalse);
  });
}
