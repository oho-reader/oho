import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/preferences/home_preferences.dart';
import 'package:oho/data/preferences/image_favorites_preferences.dart';
import 'package:oho/data/services/images/save_image.dart';
import 'package:oho/ui/image_favorites/image_favorites_view_model.dart';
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
  final removeFailures = <String>{};
  final imageBytes = <String, Uint8List>{};
  final imageReads = <String, int>{};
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
    if (removeFailures.contains(value.key)) throw StateError('Remove failed');
    items.removeWhere((v) => v.key == value.key);
    changes.add(items.toList());
  }

  @override
  Future<Uint8List> image(ImageFavorite value) async {
    imageReads.update(value.key, (count) => count + 1, ifAbsent: () => 1);
    return Uint8List.fromList(imageBytes[value.key] ?? _png);
  }

  @override
  Future<void> prune() async {}
  @override
  Future<void> get saved async {}
}

class _Destination implements ImageSaveDestination {
  int calls = 0;
  final failAt = <int>{};
  @override
  Future<void> save(Uint8List bytes) async {
    calls++;
    if (failAt.contains(calls)) throw StateError('Save failed');
  }
}

const _comic = ComicSummary(sourceId: 'source', id: 'x', title: 'Comic X');
ImageFavorite _favorite(int page, {ComicSummary comic = _comic}) =>
    ImageFavorite(
      comic: comic,
      chapterId: 'chapter-2',
      chapterTitle: 'Chapter 2',
      pageIndex: page,
      addedAt: DateTime.utc(2026),
    );
IconButton _button(WidgetTester tester, String tooltip) =>
    tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == tooltip,
      ),
    );

Future<void> _settle(WidgetTester tester) async {
  // Engine image decoding needs real async turns, not only fake clock frames.
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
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

  test(
    'layout persists and filters compose by source and comic identity',
    () async {
      final store = MemoryPreferences();
      ImageFavoritesViewModel create() => ImageFavoritesViewModel(
        repository: images,
        preferences: ImageFavoritesPreferences(store),
        pickDestination: () async => null,
      );
      final model = create();
      addTearDown(model.dispose);
      await model.ready;
      expect(model.masonry, isFalse);
      await model.toggleLayout();
      final restored = create();
      addTearDown(restored.dispose);
      await restored.ready;
      expect(restored.masonry, isTrue);
      final a = _favorite(0);
      final b = _favorite(
        1,
        comic: const ComicSummary(sourceId: 'other', id: 'x', title: 'Other X'),
      );
      final c = _favorite(
        2,
        comic: const ComicSummary(
          sourceId: 'source',
          id: 'y',
          title: 'Comic Y',
        ),
      );
      final items = [a, b, c];
      model.setComic(a.comic.identity.key);
      expect(model.filter(items), [a]);
      model.setSource('other', items);
      expect(model.comicKey, isNull);
      expect(model.filter(items), [b]);
      model.toggleSelecting();
      model.selectAll(model.filter(items));
      expect(model.selected, {b.key});
      model.setSource(null, items);
      expect(model.sourceId, 'other');
      model.toggleSelecting();
      expect(model.selected, isEmpty);
    },
  );

  test(
    'batch download picks once, continues failures and retains selection',
    () async {
      images.items.addAll([_favorite(0), _favorite(1), _favorite(2)]);
      final destination = _Destination()..failAt.add(2);
      var picks = 0;
      final model = ImageFavoritesViewModel(
        repository: images,
        preferences: ImageFavoritesPreferences(MemoryPreferences()),
        pickDestination: () async {
          picks++;
          return destination;
        },
      );
      addTearDown(model.dispose);
      model.toggleSelecting();
      model.selectAll(images.items);
      final progress = <int>[];
      model.addListener(() {
        if (model.busy) progress.add(model.completed);
      });
      final result = await model.runBatch(images.items, remove: false);
      expect(picks, 1);
      expect(destination.calls, 3);
      expect(result!.succeeded, 2);
      expect(result.failed, 1);
      expect(model.completed, 3);
      expect(progress, containsAllInOrder([0, 1, 2, 3]));
      expect(model.selected.length, 3);
      expect(model.selecting, isTrue);
      expect(model.busy, isFalse);
    },
  );

  test(
    'cancelled destination preserves selection without processing',
    () async {
      images.items.add(_favorite(0));
      final model = ImageFavoritesViewModel(
        repository: images,
        preferences: ImageFavoritesPreferences(MemoryPreferences()),
        pickDestination: () async => null,
      );
      addTearDown(model.dispose);
      model.toggleSelecting();
      model.selectAll(images.items);
      expect(await model.runBatch(images.items, remove: false), isNull);
      expect(model.completed, 0);
      expect(model.busy, isFalse);
      expect(model.selected.length, 1);
    },
  );

  test(
    'batch removal retains only failures and exits selection after retry',
    () async {
      final items = [_favorite(0), _favorite(1), _favorite(2)];
      images.items.addAll(items);
      images.removeFailures.add(items[1].key);
      final model = ImageFavoritesViewModel(
        repository: images,
        preferences: ImageFavoritesPreferences(MemoryPreferences()),
        pickDestination: () async => null,
      );
      addTearDown(model.dispose);
      model.toggleSelecting();
      model.selectAll(items);
      final result = await model.runBatch(items, remove: true);
      expect(result!.succeeded, 2);
      expect(result.failed, 1);
      expect(images.items, [items[1]]);
      expect(model.selected, {items[1].key});
      expect(model.selecting, isTrue);
      images.removeFailures.clear();
      await model.runBatch(images.items, remove: true);
      expect(model.selected, isEmpty);
      expect(model.selecting, isFalse);
      expect(images.items, isEmpty);
    },
  );

  testWidgets(
    'gallery uses portrait thumbnails, masonry uses image ratios and selection disables filters',
    (tester) async {
      images.items.addAll([_favorite(0), _favorite(1)]);
      images.imageBytes[images.items[1].key] = Uint8List.fromList(
        img.encodePng(img.Image(width: 40, height: 20)),
      );
      final store = MemoryPreferences();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageFavoritesRepositoryProvider.overrideWithValue(images),
            preferencesStoreProvider.overrideWithValue(store),
          ],
          child: const MaterialApp(home: ImageFavoritesPage()),
        ),
      );
      await _settle(tester);
      final first = find.byKey(ValueKey(images.items.first.key));
      final second = find.byKey(ValueKey(images.items.last.key));
      expect(tester.getSize(first).aspectRatio, closeTo(3 / 4, .01));
      await tester.tap(find.byTooltip('切换为瀑布流'));
      await _settle(tester);
      expect(tester.getSize(first).aspectRatio, closeTo(20 / 30, .01));
      expect(tester.getSize(second).aspectRatio, closeTo(2, .01));
      expect(await store.getBool(ImageFavoritesPreferences.layoutKey), isTrue);
      await tester.tap(find.byTooltip('多选'));
      await _settle(tester);
      expect(find.byTooltip('筛选'), findsNothing);
      expect(find.byTooltip('全选'), findsOneWidget);
      expect(find.byTooltip('全不选'), findsOneWidget);
      expect(find.byTooltip('反选'), findsOneWidget);
      await tester.tap(first);
      await _settle(tester);
      expect(find.byType(PageView), findsNothing);
      expect(find.text('已选 1 张'), findsOneWidget);
      await tester.tap(find.byTooltip('全选'));
      await _settle(tester);
      expect(find.text('已选 2 张'), findsOneWidget);
      await tester.tap(find.byTooltip('全选'));
      await _settle(tester);
      expect(find.text('已选 2 张'), findsOneWidget);
      await tester.tap(find.byTooltip('反选'));
      await _settle(tester);
      expect(find.text('已选 0 张'), findsOneWidget);
      await tester.tap(first);
      await _settle(tester);
      await tester.tap(find.byTooltip('反选'));
      await _settle(tester);
      expect(find.text('已选 1 张'), findsOneWidget);
      expect(
        tester
            .widget<Semantics>(
              find.ancestor(of: second, matching: find.byType(Semantics)).first,
            )
            .properties
            .selected,
        isTrue,
      );
      await tester.tap(find.byTooltip('全不选'));
      await _settle(tester);
      expect(find.text('已选 0 张'), findsOneWidget);
      await tester.tap(find.byTooltip('全选'));
      await _settle(tester);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
        isNull,
      );
      await tester.tap(find.byTooltip('操作'));
      await _settle(tester);
      expect(find.text('下载图片'), findsOneWidget);
      await tester.tap(find.text('取消收藏'));
      await _settle(tester);
      expect(
        tester.widget<AlertDialog>(find.byType(AlertDialog)).content,
        isNull,
      );
      await tester.tap(find.text('确认'));
      await _settle(tester);
      expect(images.items, isEmpty);
      expect(find.text('还没有收藏图片'), findsNothing);
      expect(find.byTooltip('多选'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('gallery shows three portrait thumbnails per row on mobile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    images.items.addAll(List.generate(4, _favorite));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          imageFavoritesRepositoryProvider.overrideWithValue(images),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        ],
        child: const MaterialApp(home: ImageFavoritesPage()),
      ),
    );
    await _settle(tester);
    final tiles = [
      for (final item in images.items) find.byKey(ValueKey(item.key)),
    ];
    for (final tile in tiles) {
      expect(tester.getSize(tile).aspectRatio, closeTo(3 / 4, .01));
      expect(tester.getSize(tile).width, closeTo((390 - 32 - 24) / 3, .01));
    }
    final top = tester.getTopLeft(tiles[0]).dy;
    expect(tester.getTopLeft(tiles[1]).dy, top);
    expect(tester.getTopLeft(tiles[2]).dy, top);
    expect(tester.getTopLeft(tiles[3]).dy, greaterThan(top));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'selection app bar menu downloads images and disables with no selection',
    (tester) async {
      images.items.addAll([_favorite(0), _favorite(1)]);
      final destination = _Destination();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageFavoritesRepositoryProvider.overrideWithValue(images),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            imageSaveDestinationProvider.overrideWithValue(
              () async => destination,
            ),
          ],
          child: const MaterialApp(home: ImageFavoritesPage()),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byTooltip('多选'));
      await _settle(tester);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>),
            )
            .enabled,
        isFalse,
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).bottomNavigationBar,
        isNull,
      );
      expect(find.byTooltip('下载所选图片'), findsNothing);
      expect(find.byTooltip('取消收藏所选图片'), findsNothing);
      await tester.tap(find.byTooltip('全选'));
      await _settle(tester);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>),
            )
            .enabled,
        isTrue,
      );
      await tester.tap(find.byTooltip('操作'));
      await _settle(tester);
      expect(find.text('下载图片'), findsOneWidget);
      expect(find.text('取消收藏'), findsOneWidget);
      await tester.tap(find.text('下载图片'));
      await _settle(tester);
      expect(destination.calls, 2);
      expect(images.items.length, 2);
      expect(find.text('已选 2 张'), findsOneWidget);
      expect(find.text('成功 2 张，失败 0 张'), findsOneWidget);
      await tester.tap(find.byTooltip('全不选'));
      await _settle(tester);
      expect(
        tester
            .widget<PopupMenuButton<String>>(
              find.byType(PopupMenuButton<String>),
            )
            .enabled,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('viewer zoom controls, double tap and paging reset zoom', (
    tester,
  ) async {
    images.items.addAll([_favorite(0), _favorite(1)]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          imageFavoritesRepositoryProvider.overrideWithValue(images),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        ],
        child: const MaterialApp(home: ImageFavoritesPage()),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(ValueKey(images.items.first.key)));
    await _settle(tester);
    double scale() => tester
        .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
        .transformationController!
        .value
        .getMaxScaleOnAxis();
    await tester.tap(find.byTooltip('放大'));
    await _settle(tester);
    expect(scale(), 1.5);
    expect(
      tester.widget<PageView>(find.byType(PageView)).physics,
      isA<NeverScrollableScrollPhysics>(),
    );
    await tester.tap(find.byTooltip('下一张'));
    await _settle(tester);
    expect(scale(), 1);
    expect(_button(tester, '下一张').onPressed, isNull);
    final viewport = find.byType(InteractiveViewer).first;
    await tester.tap(viewport);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(viewport);
    await _settle(tester);
    expect(scale(), 2.5);
    await tester.tap(find.byTooltip('重置缩放'));
    await _settle(tester);
    expect(scale(), 1);
    final center = tester.getCenter(viewport);
    final left = await tester.startGesture(
      center - const Offset(40, 0),
      pointer: 1,
    );
    final right = await tester.startGesture(
      center + const Offset(40, 0),
      pointer: 2,
    );
    await tester.pump();
    await left.moveTo(center - const Offset(70, 0));
    await right.moveTo(center + const Offset(70, 0));
    await tester.pump();
    await left.moveTo(center - const Offset(100, 0));
    await right.moveTo(center + const Offset(100, 0));
    await tester.pump();
    expect(scale(), greaterThan(1));
    await left.up();
    await right.up();
    await _settle(tester);
    expect(find.text('Chapter 2'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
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
      HomeCard.following,
    ]);
    expect(settings.isVisible(HomeCard.following), isTrue);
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
    expect(find.text('还没有收藏图片'), findsNothing);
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

  testWidgets('source and comic filters constrain the viewer and select all', (
    tester,
  ) async {
    final a = _favorite(0);
    final b = _favorite(
      1,
      comic: const ComicSummary(sourceId: 'other', id: 'x', title: 'Other X'),
    );
    final c = _favorite(
      2,
      comic: const ComicSummary(sourceId: 'source', id: 'y', title: 'Comic Y'),
    );
    images.items.addAll([a, b, c]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          imageFavoritesRepositoryProvider.overrideWithValue(images),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        ],
        child: const MaterialApp(home: ImageFavoritesPage()),
      ),
    );
    await _settle(tester);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.text('全部来源'), findsNothing);
    await tester.tap(find.byTooltip('筛选'));
    await _settle(tester);
    await tester.tap(find.text('source'));
    await _settle(tester);
    expect(find.text('Other X'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Comic Y'),
      150,
      scrollable: find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.text('Comic Y'));
    await tester.tap(find.text('应用'));
    await _settle(tester);
    expect(find.byKey(ValueKey(b.key)), findsNothing);
    expect(find.byKey(ValueKey(a.key)), findsNothing);
    await tester.tap(find.byKey(ValueKey(c.key)));
    await _settle(tester);
    expect(_button(tester, '上一张').onPressed, isNull);
    expect(_button(tester, '下一张').onPressed, isNull);
    await tester.tap(find.byType(BackButton).last);
    await _settle(tester);
    await tester.tap(find.byTooltip('多选'));
    await _settle(tester);
    await tester.tap(find.byTooltip('全选'));
    await _settle(tester);
    expect(find.text('已选 1 张'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'filter dialog wraps long titles on mobile and stages changes until applied',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const title =
          'A very long comic title that should remain fully readable across multiple lines in the image favorites filter dialog';
      final a = _favorite(
        0,
        comic: const ComicSummary(sourceId: 'source', id: 'long', title: title),
      );
      final b = _favorite(
        1,
        comic: const ComicSummary(
          sourceId: 'other',
          id: 'other',
          title: 'Other',
        ),
      );
      images.items.addAll([a, b]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageFavoritesRepositoryProvider.overrideWithValue(images),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
          ],
          child: const MaterialApp(home: ImageFavoritesPage()),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byTooltip('筛选'));
      await _settle(tester);
      await tester.tap(find.text('source'));
      await _settle(tester);
      await tester.ensureVisible(find.text(title));
      final text = tester.widget<Text>(find.text(title));
      expect(text.maxLines, isNull);
      expect(text.overflow, isNot(TextOverflow.ellipsis));
      expect(tester.getSize(find.text(title)).width, greaterThan(240));
      expect(tester.getSize(find.text(title)).height, greaterThan(40));
      await tester.tap(find.text('取消'));
      await _settle(tester);
      expect(find.byKey(ValueKey(a.key)), findsOneWidget);
      expect(find.byKey(ValueKey(b.key)), findsOneWidget);
      await tester.tap(find.byTooltip('筛选'));
      await _settle(tester);
      await tester.tap(find.text('source'));
      await tester.tap(find.text('应用'));
      await _settle(tester);
      expect(find.byKey(ValueKey(b.key)), findsNothing);
      expect((_button(tester, '筛选').icon as Icon).icon, Icons.filter_alt);
      await tester.tap(find.byTooltip('筛选'));
      await _settle(tester);
      await tester.tap(find.text('重置'));
      await tester.tap(find.text('应用'));
      await _settle(tester);
      expect(find.byKey(ValueKey(b.key)), findsOneWidget);
      expect(
        (_button(tester, '筛选').icon as Icon).icon,
        Icons.filter_alt_outlined,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'warm thumbnails survive filtering and layout changes without rereading or loading frames',
    (tester) async {
      final a = _favorite(0);
      final b = _favorite(
        1,
        comic: const ComicSummary(
          sourceId: 'other',
          id: 'other',
          title: 'Other',
        ),
      );
      images.items.addAll([a, b]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            imageFavoritesRepositoryProvider.overrideWithValue(images),
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
          ],
          child: const MaterialApp(home: ImageFavoritesPage()),
        ),
      );
      await _settle(tester);
      expect(images.imageReads, {a.key: 1, b.key: 1});
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ImageFavoritesPage)),
      );
      final model = container.read(imageFavoritesViewModelProvider);
      model.setSource('other', images.items);
      await _settle(tester);
      expect(find.byKey(ValueKey(a.key)), findsNothing);
      model.setSource(null, images.items);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(images.imageReads, {a.key: 1, b.key: 1});
      await model.toggleLayout();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(images.imageReads, {a.key: 1, b.key: 1});
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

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
        overrides: [
          imageFavoritesRepositoryProvider.overrideWithValue(images),
          preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
        ],
        child: const MaterialApp(home: ImageFavoritesPage()),
      ),
    );
    await _settle(tester);
    expect(find.text('Comic X'), findsNothing);
    expect(find.text('Chapter 2'), findsNothing);
    await tester.tap(find.byKey(ValueKey(images.items.first.key)));
    await _settle(tester);
    expect(find.text('Comic X'), findsOneWidget);
    expect(find.text('1 / 2'), findsNothing);
    expect(_button(tester, '上一张').onPressed, isNull);
    await tester.drag(find.byType(PageView), const Offset(-700, 0));
    await _settle(tester);
    expect(_button(tester, '下一张').onPressed, isNull);
    expect(_button(tester, '上一张').onPressed, isNotNull);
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
            preferencesStoreProvider.overrideWithValue(MemoryPreferences()),
            comicRepositoryProvider.overrideWithValue(_Comics()),
            readerSettingsProvider.overrideWith(_Settings.new),
          ],
          child: const MaterialApp(home: ImageFavoritesPage()),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(ValueKey(images.items.single.key)));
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
      expect(find.text('确定取消收藏吗？'), findsOneWidget);
      await tester.tap(find.text('确认'));
      await _settle(tester);
      expect(find.text('还没有收藏图片'), findsNothing);
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
