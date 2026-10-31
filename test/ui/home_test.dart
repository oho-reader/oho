import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart' show AppDatabase;
import 'package:oho/database/repositories/history.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/models/downloads/downloads.dart';
import 'package:oho/models/home/home.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/ui/downloads/downloads_controller.dart';
import 'package:oho/ui/local/local_controller.dart';
import 'package:oho/ui/home/home_controller.dart';
import 'package:oho/ui/home/home_page.dart';
import 'package:oho/ui/home/home_settings_page.dart';
import 'package:oho/ui/shared/comic_cover.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Comics extends ComicsService {
  int requests = 0;
  @override
  Future<Uint8List> thumbnail(ComicSummary summary) async {
    requests++;
    throw StateError('Cover unavailable');
  }
}

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  testWidgets('Home reflects order, hiding and a completely blank body', (
    tester,
  ) async {
    final settings = HomeSettingsModel();
    addTearDown(settings.dispose);
    final opened = <HomeDestination>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [homeSettingsModelProvider.overrideWithValue(settings)],
        child: MaterialApp(
          home: Scaffold(body: HomePage(onOpen: opened.add)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('下载'), findsNothing);
    expect(find.text('本地漫画'), findsNothing);
    await settings.reorder(2, 0);
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<ListTile>(find.byType(ListTile))
          .map((tile) => (tile.title! as Text).data),
      ['本地', '历史', '稍后再看'],
    );
    await tester.tap(find.text('本地'));
    expect(opened, [HomeDestination.localComics]);
    await settings.setVisible(HomeCard.history, false);
    await tester.pumpAndSettle();
    expect(find.text('历史'), findsNothing);
    expect(find.text('本地'), findsOneWidget);
    for (final card in HomeCard.values) {
      await settings.setVisible(card, false);
    }
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(Text), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Sortable settings use the same spacing as regular settings', (
    tester,
  ) async {
    final settings = HomeSettingsModel();
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [homeSettingsModelProvider.overrideWithValue(settings)],
        child: const MaterialApp(home: HomeSettingsPage()),
      ),
    );
    final sortableTitle = tester.getTopLeft(find.text('历史'));
    final sortableIcon = tester.getCenter(find.byIcon(Icons.drag_handle).first);
    final sortableTile = tester.getRect(find.byType(ListTile).first);
    expect(
      tester
          .widget<ReorderableListView>(find.byType(ReorderableListView))
          .padding,
      EdgeInsets.zero,
    );
    expect(
      tester.getSize(find.byType(ReorderableDragStartListener).first).height,
      48,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('设置')),
          body: ListView(
            children: const [
              ListTile(
                leading: Icon(Icons.home_outlined),
                title: Text('历史'),
                trailing: Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ),
    );
    expect(sortableTitle, tester.getTopLeft(find.text('历史')));
    expect(sortableIcon, tester.getCenter(find.byIcon(Icons.home_outlined)));
    expect(sortableTile, tester.getRect(find.byType(ListTile)));
  });

  testWidgets(
    'Home settings reorder cards and open independent display options',
    (tester) async {
      final settings = HomeSettingsModel();
      addTearDown(settings.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [homeSettingsModelProvider.overrideWithValue(settings)],
          child: const MaterialApp(home: HomeSettingsPage()),
        ),
      );
      expect(find.text('下载'), findsNothing);
      expect(find.text('本地'), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsNWidgets(3));
      expect(find.byType(Checkbox), findsNothing);
      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();
      expect(find.text('历史'), findsOneWidget);
      expect(find.byType(Checkbox), findsNWidgets(2));
      await tester.tap(find.text('显示此栏目'));
      await tester.pumpAndSettle();
      expect(settings.isVisible(HomeCard.history), isFalse);
      await tester.tap(find.text('显示缩略图'));
      await tester.pumpAndSettle();
      expect(settings.showsThumbnails(HomeCard.history), isFalse);
      expect(settings.showsThumbnails(HomeCard.readLater), isTrue);
      expect(settings.isVisible(HomeCard.readLater), isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .map((box) => box.value),
        [false, false],
      );
      await tester.tap(find.text('显示此栏目'));
      await tester.pumpAndSettle();
      expect(settings.isVisible(HomeCard.history), isTrue);
      await tester.tap(find.text('显示此栏目'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('稍后再看'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<Checkbox>(find.byType(Checkbox))
            .map((box) => box.value),
        [true, true],
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      final handle = find.byIcon(Icons.drag_handle).first;
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 90));
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(settings.order.first, HomeCard.readLater);
      expect(settings.isVisible(HomeCard.history), isFalse);
    },
  );

  testWidgets(
    'Thumbnails default on, tolerate failure and disable independently',
    (tester) async {
      final settings = HomeSettingsModel();
      addTearDown(settings.dispose);
      final comics = _Comics();
      const summary = ComicSummary(sourceId: 'fake', id: 'one', title: 'Comic');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            homeSettingsModelProvider.overrideWithValue(settings),
            comicsProvider.overrideWithValue(comics),
            homePreviewProvider(HomeCard.history)
                .overrideWith((ref) => Stream.value([summary])),
            homePreviewProvider(HomeCard.readLater)
                .overrideWith((ref) => Stream.value([summary])),
          ],
          child: MaterialApp(
            home: Scaffold(body: HomePage(onOpen: (_) {})),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ComicThumbnail), findsNWidgets(2));
      expect(comics.requests, 2);
      await settings.setThumbnails(HomeCard.history, false);
      await tester.pumpAndSettle();
      expect(find.byType(ComicThumbnail), findsOneWidget);
      expect(comics.requests, 2);
      expect(tester.takeException(), isNull);
    },
  );

  test('Local preview combines imports and completed downloads, deduplicating chapters', () async {
    final downloaded = StreamController<List<DownloadContent>>();
    addTearDown(downloaded.close);
    final local = LocalComic(
      id: 'imported',
      title: 'Imported',
      pageCount: 1,
      importedAt: DateTime(2026),
    );
    DownloadContent chapter(String comicId, int order) => DownloadContent(
      '$comicId-$order',
      ComicSummary(sourceId: 'fake', id: comicId, title: comicId),
      ComicChapter(id: '$order', title: '$order', order: order),
      1,
    );
    final container = ProviderContainer(
      overrides: [
        localComicsProvider.overrideWith((ref) => Stream.value([local])),
        downloadedChaptersProvider.overrideWith((ref) => downloaded.stream),
      ],
    );
    addTearDown(container.dispose);
    final provider = homePreviewProvider(HomeCard.localComics);
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    downloaded.add([chapter('downloaded', 1), chapter('downloaded', 2)]);
    await pumpEventQueue();
    final preview = await container.read(provider.future);
    expect(preview.map((comic) => comic.id), ['downloaded', 'imported']);
    downloaded.add([]);
    await pumpEventQueue();
    expect(container.read(provider).requireValue.map((comic) => comic.id), [
      'imported',
    ]);
  });

  test('History previews track recent reads and limit to six comics', () async {
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    addTearDown(database.close);
    final history = History(HistoryRepository(database));
    Future<void> save(int index) => history.save(
      comic: ComicIdentity('fake', '$index'),
      chapterId: 'main',
      title: 'Chapter',
      summary: ComicSummary(
        sourceId: 'fake',
        id: '$index',
        title: 'Comic $index',
      ),
      pageCount: 2,
      position: const ReadingPosition(pageIndex: 0),
    );
    for (var i = 0; i < 8; i++) {
      await save(i);
    }
    final container = ProviderContainer(
      overrides: [historyProvider.overrideWithValue(history)],
    );
    addTearDown(container.dispose);
    final provider = homePreviewProvider(HomeCard.history);
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    final preview = await container.read(provider.future);
    expect(preview.map((comic) => comic.id), ['7', '6', '5', '4', '3', '2']);
    await save(0);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(container.read(provider).requireValue.first.id, '0');
  });
}
