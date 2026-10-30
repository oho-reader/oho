import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/ui/favorites/favorites_page.dart';

import '../../support/reader_settings.dart';
import '../../support/test_app.dart';

void main() {
  late AppDatabase database;
  late Favorites favorites;
  late History history;
  late ReaderSettingsModel settings;
  late int a;
  late int b;
  const first = FavoriteItem(ComicIdentity('online', 'first'), 'First');
  const second = FavoriteItem(ComicIdentity('online', 'second'), 'Second');

  setUp(() async {
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    favorites = Favorites(FavoritesRepository(database));
    history = History(HistoryRepository(database));
    settings = await createReaderSettings();
    a = await favorites.createList('A');
    b = await favorites.createList('B');
    await favorites.add([first], {a, b});
    await favorites.add([second], {a});
    await history.save(
      comic: first.identity,
      chapterId: 'main',
      title: first.title,
      pageCount: 10,
      position: const ReadingPosition(pageIndex: 4),
    );
  });
  tearDown(() async {
    await database.close();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      OhoApp(readerSettings: settings, favorites: favorites, history: history),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, '收藏'));
    await settle(tester);
  }

  Future<void> chooseList(WidgetTester tester, String name) async {
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, name));
    await settle(tester);
  }

  Future<void> deleteFirst(WidgetTester tester) async {
    await tester.longPress(find.text('First'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
  }

  testWidgets(
    'Drawer, all-list deduplication, badges and membership deletion',
    (tester) async {
      await start(tester);
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('5/10'), findsOneWidget);
      expect(find.text('0/10'), findsNothing);
      expect(find.textContaining('第1章'), findsNothing);
      expect(find.byIcon(Icons.favorite), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.byIcon(Icons.favorite).last).dx,
        lessThan(tester.getTopLeft(find.text('5/10')).dx),
      );
      expect(find.byType(AppBar), findsOneWidget);
      await chooseList(tester, 'B');
      expect(find.text('Second'), findsNothing);
      await deleteFirst(tester);
      expect(find.text('暂无收藏'), findsOneWidget);
      expect(
        (await tester.runAsync(favorites.load))!.contains(first.identity),
        isTrue,
      );
      await chooseList(tester, 'A');
      await deleteFirst(tester);
      expect(
        (await tester.runAsync(favorites.load))!.contains(first.identity),
        isFalse,
      );
      expect(
        (await tester.runAsync(() => history.find(first.identity)))!.pageIndex,
        4,
      );
      await chooseList(tester, '全部收藏');
      expect(find.text('Second'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets('Default, rename and delete list use icon menus', (tester) async {
    await tester.runAsync(() => favorites.setDefault(b));
    await start(tester);
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsNothing);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('B菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Renamed');
    await tester.tap(find.text('保存'));
    await settle(tester);
    expect(find.text('Renamed'), findsWidgets);
    await tester.tap(find.byTooltip('Renamed菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除列表'));
    await settle(tester);
    final snapshot = (await tester.runAsync(favorites.load))!;
    expect(snapshot.defaultListId, isNull);
    expect(snapshot.lists.map((list) => list.name), ['A']);
    // Changing the active list may close the drawer as its scaffold is replaced.
    if (find.text('收藏列表').evaluate().isNotEmpty) {
      await tester.binding.handlePopRoute();
      await settle(tester);
    }
    expect(find.text('Second'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets(
    'History action menu adds to unchecked targets and creates lists',
    (tester) async {
      await tester.pumpWidget(
        OhoApp(
          readerSettings: settings,
          favorites: favorites,
          history: history,
        ),
      );
      await tester.tap(find.text('历史'));
      await settle(tester);
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      expect(find.text('第1章-第5页'), findsOneWidget);
      await tester.longPress(find.text('First'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加到收藏'));
      await settle(tester);
      expect(find.byType(FavoriteSelectionPage), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(TextButton).hitTestable(), findsNothing);
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every(
              (box) =>
                  box.value == false &&
                  box.controlAffinity == ListTileControlAffinity.trailing,
            ),
        isTrue,
      );
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '添加'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.widgetWithText(CheckboxListTile, 'A'));
      await tester.tap(find.byTooltip('新建列表'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'C');
      await tester.tap(find.text('保存'));
      await settle(tester);
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'C'),
            )
            .value,
        isTrue,
      );
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(find.text('已选 1'), findsNothing);
      expect(find.text('已添加到收藏'), findsOneWidget);
      final snapshot = (await tester.runAsync(favorites.load))!;
      expect(snapshot.comics, hasLength(2));
      expect(snapshot.memberships, hasLength(4));
      await tester.pageBack();
      await settle(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, '收藏'));
      await settle(tester);
      await chooseList(tester, 'C');
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets(
    'All-list deletion cancels every membership without touching progress',
    (tester) async {
      await tester.pumpWidget(
        testApp(
          readerSettings: settings,
          favorites: favorites,
          history: history,
          home: const FavoritesPage(),
        ),
      );
      await settle(tester);
      await deleteFirst(tester);
      final snapshot = (await tester.runAsync(favorites.load))!;
      expect(snapshot.contains(first.identity), isFalse);
      expect(
        snapshot.memberships.any(
          (member) => member.comicId == first.identity.id,
        ),
        isFalse,
      );
      expect(
        await tester.runAsync(() => history.find(first.identity)),
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets('Edit page restores memberships and allows clearing all lists', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => openEditFavoriteLists(context, favorites, first),
              child: const Text('edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('edit'));
    await settle(tester);
    expect(find.byType(FavoriteSelectionPage), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('编辑收藏列表'), findsOneWidget);
    expect(
      tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .every((tile) => tile.value == true),
      isTrue,
    );
    await tester.tap(find.widgetWithText(CheckboxListTile, 'A'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'B'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(tester);
    expect(find.byType(FavoriteSelectionPage), findsNothing);
    final snapshot = (await tester.runAsync(favorites.load))!;
    expect(snapshot.contains(first.identity), isFalse);
    expect(snapshot.contains(second.identity), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets('Canceling the add page does not change membership', (
    tester,
  ) async {
    final before = await favorites.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openAddToFavorites(context, favorites, [second]),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.widgetWithText(CheckboxListTile, 'B'));
    await tester.tap(find.text('取消'));
    await settle(tester);
    expect(
      (await tester.runAsync(favorites.load))!.memberships,
      before.memberships,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });
}
