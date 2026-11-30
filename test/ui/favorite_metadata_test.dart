import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/models/comic_cursor_cache.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/source_favorites_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_rating_stars.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/favorites/favorites_page.dart';
import 'package:oho/ui/favorites/favorite_providers.dart';

import '../helpers/reorder.dart';
import '../helpers/memory_preferences.dart';

final _display = SourceDisplay.fromJson({
  'fields': {
    for (final id in ['subtitle', 'pages', 'likes', 'language', 'genre'])
      id: {'label': id, 'type': 'text', 'action': 'none'},
    'rating': {'label': 'Rating', 'type': 'rating', 'action': 'none'},
  },
  'list': {
    'subtitle': ['subtitle'],
    'tags': ['genre'],
    'stats': ['pages', 'likes'],
    'badge': ['language'],
    'rating': ['rating'],
  },
  'detail': ['pages', 'likes', 'language', 'genre', 'rating'],
  'capabilities': {},
});

ComicSummary _comic(String source) => ComicSummary.fromJson(source, {
  'id': 'one',
  'title': 'Fixture comic',
  'fields': {
    for (final entry in {
      'subtitle': source == 'wnacg' ? '2026-02-03 04:05' : 'Fixture author',
      'pages': '230P',
      'likes': '936 likes',
      'language': 'English',
      'genre': 'Adventure',
    }.entries)
      entry.key: {
        'state': 'value',
        'items': [
          {'text': entry.value},
        ],
      },
    'rating': {
      'state': 'value',
      'items': [
        {'value': 4, 'max': 5},
      ],
    },
  },
});

class _DisplayRegistry extends ChangeNotifier implements SourceRegistry {
  @override
  SourceDisplay? display(String id) => _display;
  @override
  String? tagSystem(String id) => null;
  @override
  List<SearchSource> get searchable => const [];
  @override
  List<CategorySource> get categorySources => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DisplaySources extends ChangeNotifier implements SourceRepository {
  @override
  final SourceRegistry registry = _DisplayRegistry();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  void dispose() {
    registry.dispose();
    super.dispose();
  }
}

class _Comics extends ComicRepository {
  @override
  Future<Uint8List?> thumbnail(ComicSummary summary) async =>
      summary.id == 'one'
      ? base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aB1cAAAAASUVORK5CYII=',
        )
      : null;
}

class _NetworkFavorites implements SourceFavoritesRepository {
  _NetworkFavorites(this.sourceId);

  @override
  final String sourceId;
  @override
  bool get hasFolders => false;
  @override
  bool get canCreate => false;
  @override
  String get pagination => 'page';
  @override
  ComicCursorCache? listCache(String folderId) => null;
  @override
  void refreshListHeads() {}

  @override
  Future<NetworkFavoritePage> page(
    String folderId,
    int page, {
    String? cursor,
    ComicSeekRequest? seek,
  }) async => NetworkFavoritePage(
    items: [
      NetworkFavoriteComic(sourceId, {
        ..._comic(sourceId).toJson(),
        'addedAt': '2026-01-02T00:00:00Z',
      }),
    ],
    totalPages: 1,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'favorite taps show opening choices without changing card metadata',
    (tester) async {
      await _mount(tester, 'picacg', folder: true);
      await tester.tap(find.text('Fixture comic'));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsOneWidget);
      expect(find.text('查看详情'), findsOneWidget);
      expect(find.text('阅读'), findsOneWidget);
      expect(
        tester.widget<ListTile>(find.widgetWithText(ListTile, '离线阅读')).enabled,
        isFalse,
      );
      expect(find.text('已选 1'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'favorite long presses open the menu while the toolbar starts multi-select',
    (tester) async {
      await _mount(tester, 'picacg', folder: true);
      await tester.longPress(find.text('Fixture comic'));
      await tester.pumpAndSettle();
      expect(find.text('查看详情'), findsOneWidget);
      expect(find.text('阅读'), findsOneWidget);
      expect(find.text('已选 1'), findsNothing);
      await tester.tapAt(const Offset(790, 590));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('多选'));
      await tester.pumpAndSettle();
      expect(find.text('已选 0'), findsOneWidget);
      await tester.tapAt(tester.getCenter(find.text('Fixture comic')));
      await tester.pumpAndSettle();
      expect(find.text('已选 1'), findsOneWidget);
      expect(find.text('查看详情'), findsNothing);
      await tester.longPressAt(tester.getCenter(find.text('Second comic')));
      await tester.pumpAndSettle();
      expect(find.text('已选 2'), findsOneWidget);
      expect(find.text('查看详情'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('custom comic ordering shows covers and supports dragging them', (
    tester,
  ) async {
    await _mount(tester, 'picacg', folder: true);
    await tester.tap(find.byTooltip('文件夹菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义排序'));
    await tester.pumpAndSettle();
    expect(find.text('漫画自定义排序'), findsOneWidget);
    final thumbnails = find.byType(ComicThumbnail);
    expect(thumbnails, findsNWidgets(2));
    expect(tester.widget<ComicThumbnail>(thumbnails.first).summary.id, 'one');
    expect(
      tester.widget<ComicThumbnail>(thumbnails.first).summary.coverUrl,
      'https://example.com/cover.jpg',
    );
    expect(tester.getSize(thumbnails.first), const Size(96, 128));
    expect(
      tester
          .widget<ComicCover>(
            find.descendant(
              of: thumbnails.first,
              matching: find.byType(ComicCover),
            ),
          )
          .image,
      isNotNull,
    );
    expect(
      tester
          .widget<ComicCover>(
            find.descendant(
              of: thumbnails.last,
              matching: find.byType(ComicCover),
            ),
          )
          .image,
      isNull,
    );
    await holdAndDragRow(tester, thumbnails.first, 160);
    expect(
      tester.getTopLeft(find.text('Second comic')).dy,
      lessThan(tester.getTopLeft(find.text('Fixture comic')).dy),
    );
    expect(
      tester
          .widget<ComicThumbnail>(find.byType(ComicThumbnail).first)
          .summary
          .id,
      'two',
    );
    expect(tester.takeException(), isNull);
  });
  for (final source in ['picacg', 'ehentai', 'wnacg', 'custom']) {
    testWidgets('$source network favorites use source browsing metadata', (
      tester,
    ) async {
      await _mount(tester, source);
      await tester.tap(find.byTooltip('打开文件夹'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(Drawer),
          matching: find.text('Fixture source'),
        ),
      );
      await tester.pumpAndSettle();

      final entry = tester
          .widget<ComicListItem>(find.byType(ComicListItem))
          .entry;
      expect(entry.scene, ComicListScene.source);
      expect(
        find.text(source == 'wnacg' ? '2026-02-03 04:05' : 'Fixture author'),
        findsOneWidget,
      );
      expect(find.text('230P | 936 likes'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('english'), findsNothing);
      expect(find.text('Adventure'), findsOneWidget);
      expect(find.text('230'), findsNothing);
      expect(find.byType(ComicRatingStars), findsOneWidget);
      expect(find.text('2026-01-02'), findsNothing);
      expect(entry.badge, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('local favorites retain their date and source name', (
    tester,
  ) async {
    await _mount(tester, 'picacg');
    final entry = tester
        .widget<ComicListItem>(find.byType(ComicListItem))
        .entry;
    expect(entry.scene, ComicListScene.library);
    expect(find.text('2026-01-02'), findsOneWidget);
    expect(find.text('Fixture source'), findsOneWidget);
    expect(find.text('230P | 936 likes'), findsNothing);
    expect(find.text('English'), findsNothing);
    expect(find.text('english'), findsNothing);
    expect(find.byType(ComicRatingStars), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _mount(
  WidgetTester tester,
  String source, {
  bool folder = false,
}) async {
  final comic = folder
      ? ComicSummary(
          sourceId: source,
          id: 'one',
          title: 'Fixture comic',
          coverUrl: 'https://example.com/cover.jpg',
        )
      : _comic(source);
  final second = ComicSummary(
    sourceId: source,
    id: 'two',
    title: 'Second comic',
  );
  final snapshot = FavoritesSnapshot(
    lists: folder ? const [(id: 1, name: 'Folder')] : const [],
    lastVisitedListId: folder ? 1 : null,
    memberships: folder
        ? [
            (listId: 1, source: source, comicId: 'one', addedAt: 2),
            (listId: 1, source: source, comicId: 'two', addedAt: 1),
          ]
        : const [],
    comics: [
      if (folder)
        (source: source, comicId: 'two', title: second.title, addedAt: 1),
      (
        source: source,
        comicId: comic.id,
        title: comic.title,
        addedAt: DateTime(2026, 1, 2).microsecondsSinceEpoch,
      ),
    ],
    summaries: {
      comic.identity.key: comic,
      if (folder) second.identity.key: second,
    },
  );
  final sources = _DisplaySources();
  addTearDown(sources.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        sourceRepositoryProvider.overrideWithValue(sources),
        comicRepositoryProvider.overrideWithValue(
          folder ? _Comics() : ComicRepository(),
        ),
        readingContentProvider.overrideWith((ref) async => ComicRepository()),
        sourceNamesProvider.overrideWithValue({source: 'Fixture source'}),
        favoritesSnapshotProvider.overrideWith((ref) => Stream.value(snapshot)),
        comicAnnotationsProvider.overrideWithValue(
          ComicAnnotations(
            favorites: snapshot,
            history: const [],
            loading: false,
          ),
        ),
        networkFavoriteSourcesProvider.overrideWith(
          (ref) =>
              Stream.value([CategorySource(source, 'Fixture source', 'test')]),
        ),
        networkFavoriteServiceProvider.overrideWith(
          (ref, key) async => _NetworkFavorites(key.source),
        ),
        networkFavoriteFoldersProvider.overrideWith(
          (ref, key) async => (
            service: _NetworkFavorites(key.source),
            folders: [
              NetworkFavoriteFolder({'id': 'all', 'name': 'All'}),
            ],
          ),
        ),
      ],
      child: const MaterialApp(home: FavoritesPage()),
    ),
  );
  await tester.pumpAndSettle();
}
