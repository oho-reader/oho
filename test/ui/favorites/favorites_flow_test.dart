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
import 'package:oho/models/favorites/view_settings.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/ui/favorites/favorites_page.dart';
import 'package:oho/ui/shared/comic_list.dart';
import 'package:oho/ui/shared/comic_source_badge.dart';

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

  Future<void> reorderFirst(WidgetTester tester) async {
    final handle = find.byIcon(Icons.drag_handle).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pumpAndSettle();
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

  testWidgets('Sources use shared badges including Local imports', (
    tester,
  ) async {
    await favorites.add(
      [const FavoriteItem(ComicIdentity.local('imported'), 'Imported')],
      {a},
    );
    await start(tester);
    expect(find.widgetWithText(ComicSourceBadge, 'online'), findsNWidgets(2));
    expect(find.widgetWithText(ComicSourceBadge, 'Local'), findsOneWidget);
    for (final comic in [
      first,
      second,
      const FavoriteItem(ComicIdentity.local('imported'), 'Imported'),
    ]) {
      final badge = find.descendant(
        of: find.byKey(ValueKey(comic.identity.key)),
        matching: find.byType(ComicSourceBadge),
      );
      expect(
        tester.getRect(badge).right,
        closeTo(
          tester.view.physicalSize.width / tester.view.devicePixelRatio - 24,
          0.01,
        ),
      );
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });

  testWidgets(
    'Folder selection persists across reopening without a default setting',
    (tester) async {
      await start(tester);
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(find.byTooltip('文件夹菜单'), findsNothing);
      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      expect(find.text('暂无支持网络收藏的漫画源'), findsNothing);
      await tester.tap(find.byTooltip('本地文件夹菜单'));
      await tester.pumpAndSettle();
      expect(find.text('默认文件夹'), findsNothing);
      expect(
        tester
            .widgetList<PopupMenuItem<String>>(
              find.byType(PopupMenuItem<String>),
            )
            .map((item) => item.value),
        ['create', 'order'],
      );
      await tester.tapAt(const Offset(350, 620));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'B'));
      await settle(tester);
      expect((await tester.runAsync(favorites.load))!.lastVisitedListId, b);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      await start(tester);
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsNothing);

      await chooseList(tester, '全部');
      expect(
        (await tester.runAsync(favorites.load))!.lastVisitedListId,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      await start(tester);
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(find.byTooltip('文件夹菜单'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets(
    'Toolbar filters and searches while all folders always use list layout',
    (tester) async {
      await tester.runAsync(() async {
        await favorites.saveView('local/all', '{"grid":true}');
        await favorites.saveView('local/$b', '{"grid":true}');
      });
      await start(tester);
      expect(find.byTooltip('切换网格'), findsNothing);
      expect(find.byTooltip('切换列表'), findsNothing);
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.byType(ComicGrid), findsNothing);
      expect(find.text('收藏'), findsWidgets);
      expect(find.byTooltip('文件夹菜单'), findsNothing);
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, '全部'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxMenuButton, '读完'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxMenuButton, '未读完'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxMenuButton), findsNWidgets(3));
      await tester.tap(find.text('阅读状态'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await settle(tester);
      expect(find.text('First'), findsNothing);
      expect(find.text('Second'), findsOneWidget);
      await chooseList(tester, 'B');
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.byType(ComicGrid), findsNothing);
      await chooseList(tester, '全部');
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.byType(ComicGrid), findsNothing);
      expect(find.text('First'), findsNothing);
      await tester.tap(find.byTooltip('搜索当前文件夹'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'absent');
      await settle(tester);
      expect(find.text('没有符合条件的漫画'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets(
    'Default custom order is available in All and appends new comics after existing order',
    (tester) async {
      await start(tester);
      List<String> titles() => tester
          .widget<ComicListPage>(find.byType(ComicListPage))
          .entries
          .map((entry) => entry.title)
          .toList();
      expect(titles(), ['First', 'Second']);
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButtonFormField<FavoriteSort>>(
              find.byType(DropdownButtonFormField<FavoriteSort>),
            )
            .initialValue,
        FavoriteSort.custom,
      );
      await tester.tap(find.text('应用'));
      await settle(tester);
      expect(find.byIcon(Icons.drag_handle), findsNothing);
      final updating = () async {
        await favorites.reorderComics(a, [
          second.identity.key,
          first.identity.key,
        ]);
        await favorites.add(
          [const FavoriteItem(ComicIdentity('online', 'third'), 'Third')],
          {a},
        );
      }();
      await settle(tester);
      await updating;
      expect(titles(), ['First', 'Second', 'Third']);
      await chooseList(tester, 'A');
      expect(titles(), ['Second', 'First', 'Third']);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets(
    'Combined sort options order local favorites and persist per folder',
    (tester) async {
      const summaries = [
        ComicSummary(
          sourceId: 'online',
          id: 'zebra',
          title: 'Zebra',
          tags: [ComicTag(kind: 'author', name: 'Alpha')],
        ),
        ComicSummary(
          sourceId: 'online',
          id: 'apple',
          title: 'Apple',
          tags: [ComicTag(kind: 'author', name: 'Zeta')],
        ),
        ComicSummary(sourceId: 'online', id: 'missing', title: 'Missing'),
      ];
      await tester.runAsync(() async {
        final list = await favorites.createList('Sorting');
        for (final summary in summaries) {
          await favorites.add(
            [FavoriteItem(summary.identity, summary.title, summary: summary)],
            {list},
          );
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
      });
      await start(tester);
      await chooseList(tester, 'Sorting');
      List<String> titles() => tester
          .widget<ComicListPage>(find.byType(ComicListPage))
          .entries
          .map((entry) => entry.title)
          .toList();
      for (final (label, expected) in [
        ('名称升序', ['Apple', 'Missing', 'Zebra']),
        ('名称降序', ['Zebra', 'Missing', 'Apple']),
        ('最早优先', ['Zebra', 'Apple', 'Missing']),
        ('最新优先', ['Missing', 'Apple', 'Zebra']),
        ('作者', ['Zebra', 'Apple', 'Missing']),
      ]) {
        await tester.tap(find.byTooltip('筛选与排序'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(DropdownButtonFormField<FavoriteSort>));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('应用'));
        await settle(tester);
        expect(titles(), expected, reason: label);
      }
      await chooseList(tester, 'A');
      await chooseList(tester, 'Sorting');
      expect(titles(), ['Zebra', 'Apple', 'Missing']);
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<FavoriteSort>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定义').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await settle(tester);
      expect(find.byIcon(Icons.drag_handle), findsNothing);
      expect(find.byType(ComicListPage), findsOneWidget);
      expect(titles(), ['Zebra', 'Apple', 'Missing']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets(
    'Custom comic and folder ordering use settings-style drag handles and save independently',
    (tester) async {
      await start(tester);
      await chooseList(tester, 'A');
      await tester.tap(find.byTooltip('文件夹菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('自定义排序'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.drag_handle), findsNWidgets(2));
      await reorderFirst(tester);
      await tester.tap(find.text('保存'));
      await settle(tester);
      final snapshot = (await tester.runAsync(favorites.load))!;
      expect(snapshot.customOrders[a], [
        second.identity.key,
        first.identity.key,
      ]);
      expect(snapshot.customOrders[b], [first.identity.key]);
      await tester.tap(find.byTooltip('打开文件夹'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('本地文件夹菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('文件夹排序'));
      await tester.pumpAndSettle();
      await reorderFirst(tester);
      await tester.tap(find.text('保存'));
      await settle(tester);
      expect((await tester.runAsync(favorites.load))!.lists.map((l) => l.id), [
        b,
        a,
      ]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets(
    'Drawer, all-list deduplication, badges and membership deletion',
    (tester) async {
      await start(tester);
      expect(find.text('First'), findsOneWidget);
      expect(find.text('Second'), findsOneWidget);
      expect(find.text('5/10'), findsOneWidget);
      expect(find.text('0/10'), findsNothing);
      expect(find.textContaining('第1章'), findsNothing);
      expect(find.byIcon(Icons.bookmark), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.byIcon(Icons.bookmark).last).dx,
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
      await chooseList(tester, '全部');
      expect(find.text('Second'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    },
  );

  testWidgets('Last visited folder, rename and delete use icon menus', (
    tester,
  ) async {
    await tester.runAsync(() => favorites.rememberList(b));
    await start(tester);
    expect(find.text('First'), findsOneWidget);
    expect(find.text('Second'), findsNothing);
    await tester.tap(find.byTooltip('文件夹菜单'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
          .map((item) => item.value),
      ['rename', 'order', 'delete'],
    );
    expect(find.text('自定义排序'), findsOneWidget);
    final deletion = find.text('删除文件夹');
    expect(
      tester.widget<Text>(deletion).style?.color,
      Theme.of(tester.element(deletion)).colorScheme.error,
    );
    await tester.tap(find.text('重命名'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Renamed');
    await tester.tap(find.text('保存'));
    await settle(tester);
    expect(find.text('Renamed'), findsWidgets);
    await tester.tap(find.byTooltip('文件夹菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除文件夹'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('是否删除文件夹“Renamed”？'), findsOneWidget);
    expect(
      tester.widget<AlertDialog>(find.byType(AlertDialog)).content,
      isNull,
    );
    final colors = Theme.of(tester.element(find.byType(AlertDialog)))
        .colorScheme;
    final deleteStyle = tester
        .widget<FilledButton>(find.widgetWithText(FilledButton, '删除'))
        .style;
    expect(deleteStyle?.backgroundColor?.resolve({}), colors.error);
    expect(deleteStyle?.foregroundColor?.resolve({}), colors.onError);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await settle(tester);
    final snapshot = (await tester.runAsync(favorites.load))!;
    expect(snapshot.lastVisitedListId, isNull);
    expect(snapshot.lists.map((list) => list.name), ['A']);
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
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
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
