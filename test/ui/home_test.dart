import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/history.dart';
import 'package:oho/models/comics.dart';
import 'package:oho/models/history.dart';
import 'package:oho/models/home.dart';
import 'package:oho/models/reader.dart';
import 'package:oho/ui/home/home_controller.dart';
import 'package:oho/ui/home/home_page.dart';
import 'package:oho/ui/home/home_settings_page.dart';
import 'package:oho/ui/shared/comic_cover.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

class _Comics extends Comics {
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
    await settings.reorder(3, 0);
    await settings.setVisible(HomeCard.downloads, false);
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<ListTile>(find.byType(ListTile))
          .map((tile) => (tile.title! as Text).data),
      ['本地漫画', '历史', '稍后再看'],
    );
    await tester.tap(find.text('本地漫画'));
    expect(opened, [HomeDestination.localComics]);
    for (final card in HomeCard.values) {
      await settings.setVisible(card, false);
    }
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(Text), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Settings switches are independent and dragging reorders cards', (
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
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(settings.isVisible(HomeCard.history), isFalse);
    await tester.tap(find.text('显示缩略图').first);
    await tester.pumpAndSettle();
    expect(settings.showsThumbnails(HomeCard.history), isFalse);
    expect(settings.showsThumbnails(HomeCard.readLater), isTrue);
    final handle = find.byIcon(Icons.drag_handle).first;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump();
    await gesture.moveBy(const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 500));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(settings.order.first, HomeCard.readLater);
    expect(settings.isVisible(HomeCard.history), isFalse);
  });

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
