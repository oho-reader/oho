import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/favorites/view_settings.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/ui/favorites/favorites_page.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:oho/ui/shared/comic_list.dart';

import '../../support/network_favorites_fixture.dart';
import '../../support/source_secrets.dart';

void main() {
  late AppDatabase database;
  late Favorites favorites;
  late Directory directory;
  late SourceService sources;
  late NetworkFavoritesFixture fixture;
  var closedInTest = false;
  setUp(() async {
    closedInTest = false;
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    favorites = Favorites(FavoritesRepository(database));
    fixture = NetworkFavoritesFixture();
    directory = await Directory.systemTemp.createTemp('oho_remote_ui');
    sources = SourceService(
      SourcesModel(SourcesRepository(database), secrets: MemorySourceSecrets()),
      directory,
      runtimeFactory: fixture.start,
    );
    await sources.initialize();
    await sources.install(
      await SourceImport.read(
        'fake.js',
        Stream.value(utf8.encode(networkFavoriteScript)),
      ),
    );
  });
  tearDown(() async {
    if (!closedInTest) await sources.close();
    await database.close();
    await directory.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    var closed = false;
    final closing = sources.close().then((_) => closed = true);
    for (var i = 0; i < 100 && !closed; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(closed, isTrue);
    await closing;
    await tester.pump();
    closedInTest = true;
  }

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          favoritesProvider.overrideWithValue(favorites),
          sourceCatalogProvider.overrideWithValue(sources),
        ],
        child: const MaterialApp(home: FavoritesPage()),
      ),
    );
    await settle(tester);
    await tester.tap(find.byTooltip('打开文件夹'));
    await settle(tester);
    await tester.tap(find.text('Network fake'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Remote folder'));
    await settle(tester);
  }

  const first = FavoriteItem(ComicIdentity('network.fake', '1'), 'Remote 1');
  const second = FavoriteItem(ComicIdentity('network.fake', '2'), 'Remote 2');

  Future<void> openSelection(
    WidgetTester tester, {
    List<FavoriteItem> items = const [first],
    bool editing = false,
  }) async {
    tester.view.physicalSize = const Size(440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: FilledButton(
              onPressed: () => editing
                  ? openEditFavoriteLists(
                      context,
                      favorites,
                      items.single,
                      sources: sources,
                    )
                  : openAddToFavorites(
                      context,
                      favorites,
                      items,
                      sources: sources,
                    ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
  }

  Finder checkbox(String name) => find.widgetWithText(CheckboxListTile, name);

  void testNetwork(String description, WidgetTesterCallback body) {
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } finally {
        if (!closedInTest) await finish(tester);
      }
    });
  }

  testNetwork(
    'Detail opens unified selection without reading or removing remote membership',
    (tester) async {
      await start(tester);
      await tester.tap(find.text('Remote 1'));
      await settle(tester);
      fixture.calls.clear();
      await tester.tap(find.widgetWithText(OutlinedButton, '收藏'));
      await settle(tester);
      expect(find.byType(FavoriteSelectionPage), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('本地收藏'), findsOneWidget);
      expect(find.text('网络收藏'), findsOneWidget);
      expect(find.textContaining('不读取已收藏状态'), findsNothing);
      expect(
        tester
            .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
            .every((tile) => tile.subtitle == null),
        isTrue,
      );
      expect(
        fixture.calls.where((c) => c.method == 'getFavoriteComics'),
        isEmpty,
      );
      final remote = checkbox('Remote folder');
      expect(tester.widget<CheckboxListTile>(remote).value, isFalse);
      final readonly = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'Read only'),
      );
      expect(readonly.onChanged, isNull);
      await tester.tap(remote);
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(fixture.comics['remote']!.any((c) => c['id'] == '1'), isTrue);
      expect(
        fixture.calls.where((c) => c.method == 'addFavorite'),
        hasLength(1),
      );
      expect(fixture.calls.where((c) => c.method == 'removeFavorite'), isEmpty);
      expect((await tester.runAsync(favorites.load))!.comics, isEmpty);
      expect(find.widgetWithText(OutlinedButton, '收藏'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testNetwork(
    'Network favorites always use list layout without a layout switch',
    (tester) async {
      await tester.runAsync(
        () =>
            favorites.saveView('network/network.fake/remote', '{"grid":true}'),
      );
      await start(tester);
      expect(find.byTooltip('切换网格'), findsNothing);
      expect(find.byTooltip('切换列表'), findsNothing);
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.byType(ComicGrid), findsNothing);
      expect(find.text('Remote 1'), findsOneWidget);
    },
  );

  testNetwork('List bulk action opens the same unified selection', (
    tester,
  ) async {
    final list = await favorites.createList('Local');
    await favorites.add([first], {list});
    await start(tester);
    await tester.longPress(find.text('Remote 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('添加到收藏'));
    await settle(tester);
    expect(find.byType(FavoriteSelectionPage), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.widget<CheckboxListTile>(checkbox('Local')).value, isFalse);
    expect(
      tester.widget<CheckboxListTile>(checkbox('Remote folder')).value,
      isFalse,
    );
    await tester.tap(checkbox('Local'));
    await tester.tap(checkbox('Remote folder'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await settle(tester);
    expect(find.byType(FavoriteSelectionPage), findsNothing);
    expect(find.text('已添加到收藏'), findsOneWidget);
    expect(fixture.calls.where((c) => c.method == 'addFavorite'), hasLength(1));
  });

  testNetwork(
    'Bulk add preserves existing local memberships and sends all remote IDs',
    (tester) async {
      final existing = await favorites.createList('Existing');
      final target = await favorites.createList('Target');
      await favorites.add([first], {existing});
      await openSelection(tester, items: [first, second]);
      expect(
        tester.widget<CheckboxListTile>(checkbox('Existing')).value,
        isFalse,
      );
      await tester.tap(checkbox('Target'));
      await tester.tap(checkbox('Remote folder'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      final snapshot = (await tester.runAsync(favorites.load))!;
      expect(snapshot.inList(existing).map((c) => c.identity.key), [
        first.identity.key,
      ]);
      expect(snapshot.inList(target), hasLength(2));
      final add = fixture.calls.singleWhere((c) => c.method == 'addFavorite');
      expect(add.args['comicIds'], ['1', '2']);
      expect(
        fixture.calls.where((c) => c.method == 'getFavoriteComics'),
        isEmpty,
      );
    },
  );

  testNetwork(
    'Local editing restores and clears memberships while network only adds',
    (tester) async {
      final list = await favorites.createList('Local');
      await favorites.add([first], {list});
      await openSelection(tester, editing: true);
      expect(tester.widget<CheckboxListTile>(checkbox('Local')).value, isTrue);
      expect(
        tester.widget<CheckboxListTile>(checkbox('Remote folder')).value,
        isFalse,
      );
      await tester.tap(checkbox('Local'));
      await tester.tap(checkbox('Remote folder'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await settle(tester);
      expect(
        (await tester.runAsync(favorites.load))!.contains(first.identity),
        isFalse,
      );
      expect(
        fixture.calls.where((c) => c.method == 'addFavorite'),
        hasLength(1),
      );
      expect(fixture.calls.where((c) => c.method == 'removeFavorite'), isEmpty);
      expect(
        fixture.calls.where((c) => c.method == 'getFavoriteComics'),
        isEmpty,
      );
    },
  );

  testNetwork('Network loading failure does not block local saving', (
    tester,
  ) async {
    final list = await favorites.createList('Local');
    fixture.failFolders = true;
    await openSelection(tester);
    expect(find.textContaining('无法加载网络收藏'), findsOneWidget);
    expect(find.text('重试网络收藏'), findsOneWidget);
    await tester.tap(checkbox('Local'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await settle(tester);
    expect(find.byType(FavoriteSelectionPage), findsNothing);
    expect((await tester.runAsync(favorites.load))!.inList(list), hasLength(1));
    expect(fixture.calls.where((c) => c.method == 'addFavorite'), isEmpty);
  });

  testNetwork(
    'Network refresh failure preserves pending choices without blocking local writes',
    (tester) async {
      final list = await favorites.createList('Local');
      await openSelection(tester);
      await tester.tap(checkbox('Remote folder'));
      await tester.pump();
      fixture.failFolders = true;
      await tester.tap(find.byTooltip('新建文件夹'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Created');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await settle(tester);
      expect(find.textContaining('无法加载网络收藏'), findsOneWidget);
      await tester.tap(checkbox('Local'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(
        (await tester.runAsync(favorites.load))!.inList(list),
        hasLength(1),
      );
      expect(find.byType(FavoriteSelectionPage), findsOneWidget);
      expect(fixture.calls.where((c) => c.method == 'addFavorite'), isEmpty);
      fixture.failFolders = false;
      await tester.tap(find.text('重试网络收藏'));
      await settle(tester);
      expect(
        tester.widget<CheckboxListTile>(checkbox('Remote folder')).value,
        isTrue,
      );
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(find.byType(FavoriteSelectionPage), findsNothing);
      expect(
        fixture.calls.where((c) => c.method == 'addFavorite'),
        hasLength(1),
      );
    },
  );

  testNetwork('Network folder retry recovers independently', (tester) async {
    fixture.failFolders = true;
    await openSelection(tester);
    fixture.failFolders = false;
    await tester.tap(find.text('重试网络收藏'));
    await settle(tester);
    expect(find.textContaining('无法加载网络收藏'), findsNothing);
    expect(checkbox('Remote folder'), findsOneWidget);
    expect(
      fixture.calls.where((c) => c.method == 'getFavoriteComics'),
      isEmpty,
    );
  });

  testNetwork(
    'Partial failure preserves local and remote successes and retries only pending writes',
    (tester) async {
      final list = await favorites.createList('Local');
      fixture.folders.add({
        'id': 'other',
        'name': 'Other',
        'capabilities': ['add'],
      });
      fixture.comics['other'] = [];
      fixture.failAddFolder = 'other';
      await openSelection(tester);
      await tester.tap(checkbox('Local'));
      await tester.tap(checkbox('Remote folder'));
      // A newly selected add-only folder can be deselected without remove support.
      await tester.tap(checkbox('Other'));
      await tester.pump();
      expect(
        tester.widget<CheckboxListTile>(checkbox('Other')).onChanged,
        isNotNull,
      );
      await tester.tap(checkbox('Other'));
      await tester.pump();
      await tester.tap(checkbox('Other'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(find.byType(FavoriteSelectionPage), findsOneWidget);
      expect(find.textContaining('网络收藏“Other”添加失败'), findsOneWidget);
      expect(
        (await tester.runAsync(favorites.load))!.inList(list),
        hasLength(1),
      );
      expect(
        tester.widget<CheckboxListTile>(checkbox('Remote folder')).subtitle,
        isNull,
      );
      expect(
        tester.widget<CheckboxListTile>(checkbox('Remote folder')).onChanged,
        isNull,
      );
      fixture.failAddFolder = null;
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(find.byType(FavoriteSelectionPage), findsNothing);
      final calls = fixture.calls
          .where((c) => c.method == 'addFavorite')
          .toList();
      expect(calls.where((c) => c.args['folderId'] == 'remote'), hasLength(1));
      expect(calls.where((c) => c.args['folderId'] == 'other'), hasLength(2));
      expect(fixture.comics['other']!.single['id'], '1');
      expect(
        fixture.calls.where((c) => c.method == 'getFavoriteComics'),
        isEmpty,
      );
    },
  );

  testNetwork(
    'Local failure does not block network add or repeat it on retry',
    (tester) async {
      final failing = _FailingFavorites(FavoritesRepository(database));
      favorites = failing;
      final list = await favorites.createList('Local');
      await openSelection(tester);
      await tester.tap(checkbox('Local'));
      await tester.tap(checkbox('Remote folder'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(find.textContaining('本地收藏保存失败'), findsOneWidget);
      expect(
        tester.widget<CheckboxListTile>(checkbox('Remote folder')).onChanged,
        isNull,
      );
      expect((await tester.runAsync(favorites.load))!.comics, isEmpty);
      failing.fail = false;
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await settle(tester);
      expect(find.byType(FavoriteSelectionPage), findsNothing);
      expect(
        (await tester.runAsync(favorites.load))!.inList(list),
        hasLength(1),
      );
      expect(
        fixture.calls.where((c) => c.method == 'addFavorite'),
        hasLength(1),
      );
      expect(
        fixture.calls.where((c) => c.method == 'getFavoriteComics'),
        isEmpty,
      );
    },
  );

  testNetwork('Mixed sources show only local destinations', (tester) async {
    await favorites.createList('Local');
    await openSelection(
      tester,
      items: [
        first,
        const FavoriteItem(ComicIdentity('another.source', '2'), 'Another'),
      ],
    );
    expect(find.text('本地收藏'), findsOneWidget);
    expect(find.text('网络收藏'), findsNothing);
    expect(fixture.calls, isEmpty);
    await tester.tap(checkbox('Local'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await settle(tester);
    expect((await tester.runAsync(favorites.load))!.comics, hasLength(2));
  });

  testNetwork('New network folders are selected without reading membership', (
    tester,
  ) async {
    await openSelection(tester);
    await tester.tap(find.byTooltip('新建文件夹'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Created');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await settle(tester);
    expect(tester.widget<CheckboxListTile>(checkbox('Created')).value, isTrue);
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await settle(tester);
    final folder = fixture.folders.singleWhere((f) => f['name'] == 'Created');
    expect(fixture.comics[folder['id']]!.single['id'], '1');
    expect(
      fixture.calls.where((c) => c.method == 'getFavoriteComics'),
      isEmpty,
    );
  });

  testNetwork(
    'Network filter forwards only the selected website sort and remembers it',
    (tester) async {
      fixture.folders.first['sorts'] = [
        {'value': 'title:desc', 'label': '名称降序'},
      ];
      await start(tester);
      fixture.calls.clear();
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      expect(find.text('作者'), findsNothing);
      expect(find.text('自定义'), findsNothing);
      await tester.tap(find.text('名称降序').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('应用'));
      await settle(tester);
      final reads = fixture.calls.where(
        (call) => call.method == 'getFavoriteComics',
      );
      expect(reads, hasLength(2));
      expect(reads.every((call) => call.args['sort'] == 'title:desc'), isTrue);
      final saved = await tester.runAsync(
        () => favorites.view('network/network.fake/remote'),
      );
      expect(FavoriteViewSettings.decode(saved).remoteSort, 'title:desc');
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DropdownButtonFormField<String>>(
              find.byType(DropdownButtonFormField<String>),
            )
            .initialValue,
        'title:desc',
      );
      await tester.tap(find.text('取消'));
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testNetwork(
    'Remote folder reflects website order; unsupported sorting is absent; conversion copies every page',
    (tester) async {
      await start(tester);
      expect(find.text('Remote 1'), findsOneWidget);
      expect(find.text('Remote 3'), findsOneWidget);
      expect(find.text('Tag 1'), findsOneWidget);
      expect(
        find.text(
          '${DateTime.utc(2026, 10, 30).toLocal().toIso8601String().substring(0, 10)} | Network fake',
        ),
        findsNWidgets(3),
      );
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      expect(find.text('阅读状态'), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('排序方式'), findsNothing);
      await tester.tap(find.text('应用'));
      await settle(tester);
      await tester.tap(find.byTooltip('文件夹菜单'));
      await tester.pumpAndSettle();
      expect(find.text('漫画自定义排序'), findsNothing);
      await tester.tap(find.text('转换为本地'));
      await settle(tester);
      await tester.tap(find.widgetWithText(FilledButton, '复制'));
      await settle(tester);
      final snapshot = (await tester.runAsync(favorites.load))!;
      expect(snapshot.lists.single.name, 'Remote folder');
      expect(snapshot.comics, hasLength(3));
      expect(fixture.comics['remote'], hasLength(3));
      expect(find.text('已复制为本地收藏'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testNetwork(
    'Rename updates server; deletion confirmation can cancel; readonly folders hide mutations',
    (tester) async {
      await start(tester);
      await tester.tap(find.byTooltip('文件夹菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('重命名'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Renamed remote');
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await settle(tester);
      expect(fixture.folders.first['name'], 'Renamed remote');
      expect(find.text('Renamed remote'), findsOneWidget);
      await tester.tap(find.byTooltip('文件夹菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除文件夹'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await settle(tester);
      expect(fixture.folders, hasLength(2));
      await tester.tap(find.byTooltip('打开文件夹'));
      await settle(tester);
      await tester.tap(find.widgetWithText(ListTile, 'Read only'));
      await settle(tester);
      await tester.tap(find.byTooltip('文件夹菜单'));
      await tester.pumpAndSettle();
      expect(find.text('重命名'), findsNothing);
      expect(find.text('删除文件夹'), findsNothing);
      expect(find.text('转换为本地'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );
}

class _FailingFavorites extends Favorites {
  _FailingFavorites(super.repository);

  bool fail = true;

  @override
  Future<void> add(Iterable<FavoriteItem> items, Set<int> listIds) async {
    if (fail) throw StateError('Local write failed');
    await super.add(items, listIds);
  }
}
