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
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/ui/favorites/favorites_page.dart';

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
    'Detail favorite action chooses network and edits remote membership',
    (tester) async {
      await start(tester);
      await tester.tap(find.text('Remote 1'));
      await settle(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, '收藏'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('网络收藏'));
      await settle(tester);
      final remote = find.widgetWithText(CheckboxListTile, 'Remote folder');
      expect(tester.widget<CheckboxListTile>(remote).value, isTrue);
      final readonly = tester.widget<CheckboxListTile>(
        find.widgetWithText(CheckboxListTile, 'Read only'),
      );
      expect(readonly.onChanged, isNull);
      await tester.tap(remote);
      await tester.tap(find.widgetWithText(FilledButton, '保存'));
      await settle(tester);
      expect(fixture.comics['remote']!.any((c) => c['id'] == '1'), isFalse);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('Remote 1'), findsNothing);
      expect(find.text('Remote 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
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
      expect(find.text('排序'), findsNothing);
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
