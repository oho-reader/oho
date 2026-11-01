import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/models/comics/comics.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';

import 'dart:async';

import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/favorites/network_favorites.dart';
import 'package:oho/ui/favorites/single_favorite_controller.dart';
import 'package:oho/ui/favorites/single_network_favorites.dart';

import '../../support/ui_source.dart';

FavoriteItem item(String id) =>
    FavoriteItem(ComicIdentity('example.demo', id), '漫画$id');
NetworkFavoriteFolder folder(String id) => NetworkFavoriteFolder({
  'id': id,
  'name': '夹$id',
  'capabilities': ['add', 'remove'],
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late UiSourceHarness h;
  late NetworkFavorites service;
  setUp(() async {
    h = await UiSourceHarness.create();
    service = NetworkFavorites(await h.sources.load('example.demo'));
  });
  tearDown(() => h.close());

  for (final sequence in <List<String?>>[
    ['7', null, '7'],
    ['7', '8', '7'],
    [null, '7', null],
  ]) {
    test(
      'Receipts allow new intent sequence $sequence with unknown folder assignment',
      () async {
        var favorited = sequence.first == null;
        h.runtime.handlers['getFavoriteStates'] = (_) => [
          {'comicId': '1', 'isFavorited': favorited, 'folderIds': null},
        ];
        h.runtime.handlers['setFavorite'] = (args) {
          favorited = args['folderId'] != null;
          return null;
        };
        final controller = SingleFavoriteController(service, [
          item('1'),
        ], canRemove: true);
        addTearDown(controller.dispose);
        await controller.load();
        for (final target in sequence) {
          expect(controller.canWrite(target), isTrue);
          await controller.submit(
            folder: target == null ? null : folder(target),
          );
        }
        expect(
          h.runtime.calls
              .where((c) => c.$1 == 'setFavorite')
              .map((c) => c.$2['folderId']),
          sequence,
        );
      },
    );
  }

  test('Batch retries skip success and unknown receipts; membership unknown never writes', () async {
    var secondFailed = true;
    h.runtime.handlers['getFavoriteStates'] = (_) => [
      for (final id in ['1', '2', '3', '4'])
        {
          'comicId': id,
          'isFavorited': id == '4' ? null : true,
          'folderIds': null,
        },
    ];
    h.runtime.handlers['setFavorite'] = (args) {
      if (args['comicId'] == '2' && secondFailed) {
        throw const SourceException('requestFailed', '服务器拒绝');
      }
      if (args['comicId'] == '3') {
        throw const SourceException('outcomeUnknown', '移动结果未知');
      }
      return null;
    };
    final controller = SingleFavoriteController(service, [
      for (final id in ['1', '2', '3', '4']) item(id),
    ], canRemove: true);
    addTearDown(controller.dispose);
    await controller.load();
    await controller.submit(folder: folder('7'));
    secondFailed = false;
    await controller
        .load(); // True/null cannot prove an uncertain move succeeded.
    await controller.submit(folder: folder('7'));
    expect(
      h.runtime.calls
          .where((c) => c.$1 == 'setFavorite')
          .map((c) => c.$2['comicId']),
      ['1', '2', '3', '2'],
    );
    expect(controller.results[('7', '3')]!.status, FavoriteWriteStatus.unknown);
    expect(controller.results[('7', '4')]!.status, FavoriteWriteStatus.failed);
    // A successful different intent does not discard unresolved unknown outcomes.
    await controller.submit(folder: folder('8'));
    expect(controller.results[('7', '3')]!.status, FavoriteWriteStatus.unknown);
  });

  test(
    'Read failure clears previous membership and remove capability is enforced',
    () async {
      final controller = SingleFavoriteController(service, [
        item('1'),
      ], canRemove: false);
      addTearDown(controller.dispose);
      await controller.load();
      expect(controller.canWrite(null), isFalse);
      await controller.submit();
      expect(h.runtime.calls.where((c) => c.$1 == 'setFavorite'), isEmpty);
      h.runtime.handlers['getFavoriteStates'] = (_) =>
          throw const SourceException('networkError', '读取失败');
      await controller.load();
      expect(controller.states, isEmpty);
      expect(controller.canWrite('7'), isFalse);
    },
  );

  testWidgets(
    'Unknown assignment is not preselected; read-only remove is disabled and uncertain move stays blocked',
    (tester) async {
      await tester.runAsync(() async {
        h.runtime.handlers['setFavorite'] = (_) =>
            throw const SourceException('outcomeUnknown', '未知');
        final folders = [
          NetworkFavoriteFolder({'id': '0', 'name': '全部', 'capabilities': []}),
          NetworkFavoriteFolder({
            'id': '7',
            'name': '夹7',
            'capabilities': ['add'],
          }),
        ];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: SingleNetworkFavorites(
                    service: service,
                    items: [item('1')],
                    folders: folders,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('已收藏，所在收藏夹未知'), findsOneWidget);
        expect(find.byIcon(Icons.radio_button_checked), findsNothing);
        final remove = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, '取消网络收藏'),
        );
        expect(remove.onPressed, isNull);
        expect(
          tester.widget<ListTile>(find.widgetWithText(ListTile, '全部')).enabled,
          isFalse,
        );
        await tester.tap(find.text('夹7'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('移至此文件夹'));
        await tester.tap(find.text('移至此文件夹'));
        await tester.pumpAndSettle();
        expect(find.textContaining('结果未知，需核对'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '移至此文件夹'))
              .onPressed,
          isNull,
        );
        await tester.ensureVisible(find.text('重新读取 / 核对远程状态'));
        await tester.tap(find.text('重新读取 / 核对远程状态'));
        await tester.pumpAndSettle();
        expect(
          h.runtime.calls.where((c) => c.$1 == 'setFavorite'),
          hasLength(1),
        );
        expect(find.text('已收藏，所在收藏夹未知'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );
  testWidgets(
    'Full single selection reads selected IDs, locks navigation while writing, and refreshes state',
    (tester) async {
      await tester.runAsync(() async {
        final gate = Completer<Object?>();
        h.runtime.handlers['setFavorite'] = (_) => gate.future;
        var result = false;
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await openAddToFavorites(
                        context,
                        Favorites(FavoritesRepository(h.database)),
                        [item('1')],
                        sources: h.sources,
                      );
                    },
                    child: const Text('打开收藏'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开收藏'));
        await tester.pumpAndSettle();
        expect(find.text('已收藏，所在收藏夹未知'), findsOneWidget);
        expect(
          h.runtime.calls
              .lastWhere((c) => c.$1 == 'getFavoriteStates')
              .$2['comicIds'],
          ['1'],
        );
        expect(find.byType(CheckboxListTile), findsNothing);
        await tester.ensureVisible(find.text('目标文件夹'));
        await tester.tap(find.text('目标文件夹'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('移至此文件夹'));
        await tester.tap(find.text('移至此文件夹'));
        await tester.pump();
        expect(
          tester.widget<PopScope>(find.byType(PopScope).last).canPop,
          isFalse,
        );
        gate.complete(null);
        await tester.pumpAndSettle();
        expect(
          h.runtime.calls.where((c) => c.$1 == 'getFavoriteStates').length,
          2,
        );
        expect(find.text('完成'), findsOneWidget);
        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
        expect(result, isTrue);
        expect(find.text('打开收藏'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );

  testWidgets(
    'Multiple-folder selection still uses checkboxes and existing addFavorite hooks',
    (tester) async {
      await tester.runAsync(() async {
        h.runtime.single = false;
        h.runtime.handlers['getFavoriteFolders'] = (_) => [
          {
            'id': 'a',
            'name': '夹A',
            'capabilities': ['add', 'remove'],
          },
          {
            'id': 'b',
            'name': '夹B',
            'capabilities': ['add', 'remove'],
          },
        ];
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => openAddToFavorites(
                      context,
                      Favorites(FavoritesRepository(h.database)),
                      [item('1')],
                      sources: h.sources,
                    ),
                    child: const Text('打开收藏'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('打开收藏'));
        await tester.pumpAndSettle();
        expect(find.byType(CheckboxListTile), findsNWidgets(2));
        await tester.tap(find.text('夹A'));
        await tester.tap(find.text('夹B'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('添加'));
        await tester.pumpAndSettle();
        expect(
          h.runtime.calls
              .where((c) => c.$1 == 'addFavorite')
              .map((c) => c.$2['folderId']),
          ['a', 'b'],
        );
        expect(
          h.runtime.calls.where(
            (c) => c.$1 == 'setFavorite' || c.$1 == 'getFavoriteStates',
          ),
          isEmpty,
        );
        await tester.pumpWidget(const SizedBox());
      });
    },
  );
}
