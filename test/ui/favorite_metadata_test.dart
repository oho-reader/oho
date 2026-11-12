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

Future<void> _mount(WidgetTester tester, String source) async {
  final comic = _comic(source);
  final snapshot = FavoritesSnapshot(
    comics: [
      (
        source: source,
        comicId: comic.id,
        title: comic.title,
        addedAt: DateTime(2026, 1, 2).microsecondsSinceEpoch,
      ),
    ],
    summaries: {comic.identity.key: comic},
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        comicsProvider.overrideWithValue(ComicRepository()),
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
