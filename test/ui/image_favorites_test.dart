import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/preferences/home_preferences.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/home/home_page.dart';

import '../helpers/memory_preferences.dart';

import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/repositories/image_favorites_repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/image_favorite.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/image_favorites/image_favorites_page.dart';
import 'package:oho/ui/reader/reader_page.dart';
import 'package:oho/ui/reader/reader_preferences_provider.dart';

class _Settings extends ReaderPreferencesNotifier {
  @override
  ReaderSettings build() => const ReaderSettings(mode: ReadingMode.leftToRight);
}

final _png = Uint8List.fromList(
  img.encodePng(img.Image(width: 20, height: 30)),
);

class _Chapter implements ChapterContent {
  @override
  int get pageCount => 3;
  @override
  String get title => 'Chapter 2';
  @override
  Future<Uint8List> readPage(int index) async => _png;
}

class _Comics extends ComicRepository {
  @override
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      ChapterDirectory(
        (_) async => {
          'items': [
            {'id': 'chapter-2', 'title': 'Chapter 2', 'order': 0},
          ],
          'nextCursor': null,
        },
      );
  @override
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    expect(comic.id, 'x');
    expect(chapterId, 'chapter-2');
    return _Chapter();
  }
}

class _Images implements ImageFavoritesRepository {
  final items = <ImageFavorite>[];
  final changes = StreamController<List<ImageFavorite>>.broadcast();
  @override
  Stream<List<ImageFavorite>> watch() async* {
    yield items.toList();
    yield* changes.stream;
  }

  @override
  Future<bool> contains(ImageFavorite value) async =>
      items.any((v) => v.key == value.key);
  @override
  Future<void> add(
    ImageFavorite value,
    Future<Uint8List> Function() read,
  ) async {
    await read();
    items.add(value);
    changes.add(items.toList());
  }

  @override
  Future<void> remove(ImageFavorite value) async {
    items.removeWhere((v) => v.key == value.key);
    changes.add(items.toList());
  }

  @override
  Future<Uint8List> image(ImageFavorite value) async => _png;
  @override
  Future<void> prune() async {}
  @override
  Future<void> get saved async {}
}

const _comic = ComicSummary(sourceId: 'source', id: 'x', title: 'Comic X');
Future<void> _settle(WidgetTester tester) async {
  // Engine image decoding needs real async turns, not only fake clock frames.
  for (var i = 0; i < 3; i++) {
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 30)),
    );
  }
  await tester.pumpAndSettle();
}

void main() {
  late _Images images;
  setUp(() {
    images = _Images();
    addTearDown(images.changes.close);
  });

  test('old home settings append the new visible card without changing old choices', () async {
    final store = MemoryPreferences();
    await store.setString(
      HomePreferences.storageKey,
      '{"order":["localComics","history","readLater"],"hidden":["history"],"withoutThumbnails":["localComics"]}',
    );
    final settings = await HomePreferences.load(store: store);
    addTearDown(settings.dispose);
    expect(settings.order, [
      HomeCard.localComics,
      HomeCard.history,
      HomeCard.readLater,
      HomeCard.imageFavorites,
    ]);
    expect(settings.isVisible(HomeCard.imageFavorites), isTrue);
    expect(settings.isVisible(HomeCard.history), isFalse);
    expect(settings.showsThumbnails(HomeCard.localComics), isFalse);
  });

  testWidgets('home exposes the new card and its empty state', (tester) async {
    final settings = HomePreferences(store: MemoryPreferences());
    addTearDown(settings.dispose);
    final destinations = <HomeDestination>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          imageFavoritesRepositoryProvider.overrideWithValue(images),
          homePreferencesProvider.overrideWithValue(settings),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        ],
        child: MaterialApp(
          home: Scaffold(body: HomePage(onOpen: destinations.add)),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('还没有收藏图片'), findsOneWidget);
    await tester.tap(find.text('图片收藏'));
    expect(destinations, [HomeDestination.imageFavorites]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reader adds and removes the explicitly selected page', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          imageFavoritesRepositoryProvider.overrideWithValue(images),
          readerSettingsProvider.overrideWith(_Settings.new),
        ],
        child: MaterialApp(
          home: ReaderPage(
            chapter: _Chapter(),
            comic: _comic,
            chapterId: 'chapter-2',
            initialPosition: const ReadingPosition(pageIndex: 2),
          ),
        ),
      ),
    );
    await _settle(tester);
    expect(find.text('3 / 3'), findsOneWidget);
    await tester.tap(find.byTooltip('图片操作'));
    await _settle(tester);
    expect(find.text('第 3 页'), findsOneWidget);
    await tester.tap(find.text('收藏图片'));
    await _settle(tester);
    expect(images.items.single.pageIndex, 2);
    expect(images.items.single.chapterId, 'chapter-2');
    await tester.tap(find.byTooltip('图片操作'));
    await _settle(tester);
    await tester.tap(find.text('取消收藏'));
    await _settle(tester);
    expect(images.items, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('imported comics only expose download', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [readerSettingsProvider.overrideWith(_Settings.new)],
        child: MaterialApp(
          home: ReaderPage(
            chapter: _Chapter(),
            comic: const ComicSummary(
              sourceId: 'local',
              id: 'import',
              title: 'Imported',
            ),
            chapterId: 'chapter',
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byTooltip('图片操作'));
    await _settle(tester);
    expect(find.text('下载图片'), findsOneWidget);
    expect(find.text('收藏图片'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('viewer swipes between collected images', (tester) async {
    for (final page in [0, 1]) {
      images.items.add(
        ImageFavorite(
          comic: _comic,
          chapterId: 'chapter-2',
          chapterTitle: 'Chapter 2',
          pageIndex: page,
          addedAt: DateTime.utc(2026),
        ),
      );
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [imageFavoritesRepositoryProvider.overrideWithValue(images)],
        child: const MaterialApp(home: ImageFavoritesPage()),
      ),
    );
    await _settle(tester);
    await tester.tap(find.text('Comic X').first);
    await _settle(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await _settle(tester);
    expect(find.text('2 / 2'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'viewer opens exact chapter/page and removing last image empties grid',
    (tester) async {
      images.items.add(
        ImageFavorite(
          comic: _comic,
          chapterId: 'chapter-2',
          chapterTitle: 'Chapter 2',
          pageIndex: 2,
          addedAt: DateTime.utc(2026),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageFavoritesRepositoryProvider.overrideWithValue(images),
            comicRepositoryProvider.overrideWithValue(_Comics()),
            readerSettingsProvider.overrideWith(_Settings.new),
          ],
          child: const MaterialApp(home: ImageFavoritesPage()),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('Comic X'));
      await _settle(tester);
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await _settle(tester);
      await tester.tap(find.text('在作品中打开'));
      await _settle(tester);
      expect(find.byType(ReaderPage), findsOneWidget);
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.tap(find.byType(BackButton).last);
      await _settle(tester);
      await tester.tap(find.byType(PopupMenuButton<String>));
      await _settle(tester);
      await tester.tap(find.text('取消收藏'));
      await _settle(tester);
      expect(find.text('还没有收藏图片'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
