import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/favorites/favorite_providers.dart';
import 'package:oho/ui/favorites/favorites_page.dart';

import '../helpers/memory_preferences.dart';

const _key = (source: 'site', revision: 'test', folder: 'all');
const _folderKey = (source: 'site', revision: 'test');

class _Favorites implements SourceFavoritesRepository {
  _Favorites({
    this.pagination = 'page',
    this.hasFolders = false,
    this.duplicateRecords = false,
  });
  final bool duplicateRecords;
  final deletedRecords = <String>[];
  final _cache = ComicCache();

  @override
  ComicCursorCache? listCache(String folderId) => _cache.cursorList(
    CursorListKey.favorites(
      sourceId: 'site',
      revision: 'test',
      folderId: folderId,
    ),
  );

  @override
  void refreshListHeads() {
    _cache.refreshCursorHeads('site', kind: CursorListKind.favorites);
  }

  @override
  Future<void> removeEntries(
    NetworkFavoriteFolder folder,
    List<NetworkFavoriteComic> entries,
  ) async {
    deletedRecords.addAll(entries.map((entry) => entry.favoriteId));
  }

  @override
  final String pagination;
  @override
  final bool hasFolders;
  @override
  bool get canCreate => false;
  final requests = <int>[];
  int folderRequests = 0;
  bool fail = false;
  Completer<void>? gate;

  @override
  Future<List<NetworkFavoriteFolder>> folders() async {
    folderRequests++;
    return [
      NetworkFavoriteFolder({
        'id': 'all',
        'name': 'All',
        'capabilities': [if (duplicateRecords) 'remove'],
      }),
    ];
  }

  @override
  Future<NetworkFavoritePage> page(
    String folderId,
    int page, {
    String? cursor,
    ComicSeekRequest? seek,
  }) async {
    final number = cursor == null ? page : int.parse(cursor);
    requests.add(number);
    await gate?.future;
    if (fail) throw StateError('Offline');
    return NetworkFavoritePage(
      items: [
        if (duplicateRecords)
          for (final record in ['901', '902'])
            if (!deletedRecords.contains(record))
              NetworkFavoriteComic('site', {
                'id': 'same',
                'favoriteId': record,
                'title': 'Repeated comic',
              }),
        if (!duplicateRecords)
          for (var i = 0; i < 30; i++)
            NetworkFavoriteComic('site', {
              'id': '$number-$i',
              'title': 'Page $number comic $i',
            }),
      ],
      pagination: pagination,
      totalPages: pagination == 'page' ? 3 : null,
      nextCursor: pagination == 'cursor' ? '${number + 1}' : null,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Comics extends ComicRepository {
  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async => ComicDetails(summary);

  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      ChapterDirectory((_) async => {'items': <Object>[], 'nextCursor': null});
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Favorites favorites,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        comicRepositoryProvider.overrideWithValue(_Comics()),
        readingContentProvider.overrideWith((ref) async => _Comics()),
        sourceNamesProvider.overrideWithValue({'site': 'Site'}),
        comicDisplayProvider.overrideWithValue(const ComicDisplay(null, null)),
        comicAnnotationsProvider.overrideWithValue(
          ComicAnnotations(
            favorites: const FavoritesSnapshot(),
            history: const [],
            loading: false,
          ),
        ),
        networkFavoriteSourcesProvider.overrideWith(
          (ref) => Stream.value([const CategorySource('site', 'Site', 'test')]),
        ),
        networkFavoriteServiceProvider.overrideWith(
          (ref, key) async => favorites,
        ),
      ],
      child: const MaterialApp(home: FavoritesPage()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('打开文件夹'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(of: find.byType(Drawer), matching: find.text('Site')),
  );
  await tester.pumpAndSettle();
  if (favorites.hasFolders) {
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
  }
  return ProviderScope.containerOf(tester.element(find.byType(FavoritesPage)));
}

void main() {
  testWidgets(
    'duplicate comics remain separate selectable rows and deletion targets the selected record',
    (tester) async {
      final favorites = _Favorites(duplicateRecords: true);
      await _mount(tester, favorites);
      var page = tester.widget<ComicListPage>(find.byType(ComicListPage));
      expect(page.entries.length, 2);
      expect(page.entries.map((entry) => entry.id).toSet().length, 2);
      expect(page.entries.map((entry) => entry.identity!.id), ['same', 'same']);
      await page.onDelete({page.entries.last.id});
      await tester.pumpAndSettle();
      expect(favorites.deletedRecords, ['902']);
      page = tester.widget<ComicListPage>(find.byType(ComicListPage));
      expect(page.entries.single.id, contains('901'));
      expect(favorites.requests, [1, 1]);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mode in ['page', 'cursor']) {
    testWidgets(
      '$mode favorites retain page and scroll across detail navigation',
      (tester) async {
        final favorites = _Favorites(pagination: mode);
        final container = await _mount(tester, favorites);
        await container
            .read(networkFavoriteBrowserProvider(_key).notifier)
            .next();
        await tester.pumpAndSettle();
        final scrollable = find
            .descendant(
              of: find.byType(ComicListPage),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.drag(scrollable, const Offset(0, -350));
        await tester.pumpAndSettle();
        final position = tester.state<ScrollableState>(scrollable).position;
        final offset = position.pixels;
        expect(offset, greaterThan(0));
        final entry = tester
            .widget<ComicListPage>(find.byType(ComicListPage))
            .entries
            .first;
        entry.onOpen!();
        await tester.pumpAndSettle();
        await tester.tap(find.text('查看详情'));
        await tester.pumpAndSettle();
        expect(find.byType(ComicDetailPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(favorites.requests, [1, 2]);
        expect(favorites.folderRequests, 1);
        expect(
          container.read(networkFavoriteBrowserProvider(_key)).pagination.index,
          1,
        );
        expect(position.pixels, offset);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '$mode refresh keeps old content until success and returns to first page',
      (tester) async {
        final favorites = _Favorites(pagination: mode);
        final container = await _mount(tester, favorites);
        await container
            .read(networkFavoriteBrowserProvider(_key).notifier)
            .next();
        await tester.pumpAndSettle();
        favorites.gate = Completer<void>();
        await tester.tap(find.byTooltip('刷新'));
        await tester.pump();
        expect(
          tester
              .widget<ComicListPage>(find.byType(ComicListPage))
              .entries
              .first
              .title,
          'Page 2 comic 0',
        );
        expect(
          container.read(networkFavoriteBrowserProvider(_key)).pagination.index,
          1,
        );
        favorites.gate!.complete();
        await tester.pumpAndSettle();
        final state = container
            .read(networkFavoriteBrowserProvider(_key))
            .pagination;
        expect(state.index, 0);
        expect(state.pages.keys, [0]);
        expect(favorites.requests, [1, 2, 1]);
        expect(favorites.folderRequests, 2);
        expect(
          tester
              .widget<ComicListPage>(find.byType(ComicListPage))
              .entries
              .first
              .title,
          'Page 1 comic 0',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('$mode failed refresh retains current page and permits retry', (
      tester,
    ) async {
      final favorites = _Favorites(pagination: mode);
      final container = await _mount(tester, favorites);
      await container
          .read(networkFavoriteBrowserProvider(_key).notifier)
          .next();
      await tester.pumpAndSettle();
      favorites.fail = true;
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(
        container.read(networkFavoriteBrowserProvider(_key)).pagination.index,
        1,
      );
      expect(
        tester
            .widget<ComicListPage>(find.byType(ComicListPage))
            .entries
            .first
            .title,
        'Page 2 comic 0',
      );
      expect(find.textContaining('刷新失败'), findsOneWidget);
      favorites.fail = false;
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(
        container.read(networkFavoriteBrowserProvider(_key)).pagination.index,
        0,
      );
      expect(favorites.requests, [1, 2, 1, 1]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('folder metadata refresh does not reset the browser', (
    tester,
  ) async {
    final favorites = _Favorites(hasFolders: true);
    final container = await _mount(tester, favorites);
    await container.read(networkFavoriteBrowserProvider(_key).notifier).next();
    await tester.pumpAndSettle();
    container.invalidate(networkFavoriteFoldersProvider(_folderKey));
    await tester.pumpAndSettle();
    expect(
      container.read(networkFavoriteBrowserProvider(_key)).pagination.index,
      1,
    );
    expect(favorites.requests, [1, 2]);
    expect(favorites.folderRequests, 2);
    expect(tester.takeException(), isNull);
  });
}
