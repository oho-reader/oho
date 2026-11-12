import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/data/repositories/source_favorites.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/favorites.dart';
import 'package:oho/domain/pagination.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/annotations.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/rating.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/favorites/page.dart';
import 'package:oho/ui/favorites/providers.dart';

import '../helpers/reorder.dart';

ComicSummary _comic(String source) => ComicSummary(
  sourceId: source,
  id: 'one',
  title: 'Fixture comic',
  subtitle: source == 'wnacg' ? '2026-02-03 04:05' : 'Fixture author',
  footer: '230P | 936 likes',
  badge: const ComicBadge(text: 'English', tagGroup: 'language'),
  rating: const ComicRating(value: 4, max: 5),
  tags: const [
    ComicTag(kind: 'genre', group: 'language', name: 'english'),
    ComicTag(kind: 'genre', name: 'Adventure'),
    ComicTag(kind: 'metadata', group: 'Pages', name: '230'),
  ],
);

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
      expect(entry.useSourceMetadata, isTrue);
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
    expect(entry.useSourceMetadata, isFalse);
    expect(find.text('2026-01-02'), findsOneWidget);
    expect(find.text('Fixture source'), findsOneWidget);
    expect(find.text('230P | 936 likes'), findsNothing);
    expect(find.text('English'), findsNothing);
    expect(find.text('english'), findsOneWidget);
    expect(find.byType(ComicRatingStars), findsNothing);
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
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        comicsProvider.overrideWithValue(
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
