import 'package:oho/app/providers.dart';

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/oho_app.dart';
import 'package:oho/models/reader/reader.dart';
import 'package:oho/ui/explore/explore_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/explore/explore_settings_page.dart';
import 'package:oho/ui/settings/settings_page.dart';
import 'package:oho/ui/shared/comic_list.dart';
import 'package:oho/ui/shared/comic_pagination_bar.dart';
import 'package:oho/models/explore/explore.dart';

import '../../support/explore_fixture.dart';
import '../../support/reader_settings.dart';

void main() {
  late ExploreFixture fixture;
  late ReaderSettingsModel readerSettings;
  var closed = false;
  setUp(() async {
    closed = false;
    readerSettings = await createReaderSettings();
    fixture = ExploreFixture();
    fixture.listFilters.add({
      'key': 'sort',
      'label': '排序',
      'type': 'dropdown',
      'default': 'new',
      'options': [
        {'value': 'new', 'label': '最新'},
        {'value': 'popular', 'label': '热门'},
      ],
    });
    await fixture.initialize();
  });
  tearDown(() async {
    if (!closed) await fixture.close();
  });

  Future<void> finish(WidgetTester tester) async {
    if (closed) return;
    await tester.pumpWidget(const SizedBox.shrink());
    final closing = fixture.close().then((_) => closed = true);
    for (var i = 0; i < 100 && !closed; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(closed, isTrue);
    await closing;
  }

  void testExplore(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await finish(tester);
      }
    });
  }

  Widget app() => ProviderScope(
    overrides: [
      exploreCatalogProvider.overrideWith((ref) async => fixture.explore),
    ],
    child: OhoApp(readerSettings: readerSettings, sources: fixture.sources),
  );

  Future<void> openExplore(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.widgetWithText(NavigationDestination, '探索'));
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));

      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();
  }

  testExplore(
    'Column filters apply atomically, reset pagination and persist independently',
    (tester) async {
      await openExplore(tester);
      await tester.tap(find.text('下一页'));
      await tester.pumpAndSettle();
      final before = fixture.calls.length;
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '热门'));
      await tester.pump();
      expect(fixture.calls.length, before);
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(fixture.calls.length, before + 1);
      expect(fixture.calls.last.args['page'], 1);
      expect(fixture.calls.last.args['filters'], {'sort': 'popular'});
      expect(find.text('第1/2页'), findsOneWidget);
      await tester.tap(find.text('下一页'));
      await tester.pumpAndSettle();
      expect(fixture.calls.last.args['filters'], {'sort': 'popular'});
      await tester.tap(find.text('alpha · popular'));
      await tester.pumpAndSettle();
      expect(fixture.calls.last.args['filters'], {'sort': 'new'});
      await tester.tap(find.text('alpha · latest'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('筛选与排序'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '热门'))
            .selected,
        isTrue,
      );
      await tester.tap(find.widgetWithText(ChoiceChip, '最新'));
      await tester.pump();
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      await tester.runAsync(() => fixture.explore.saved);
      final reloaded = await tester.runAsync(
        () => ExploreCatalogModel.load(fixture.sources.model),
      );
      expect(reloaded!.filtersFor(reloaded.entries.first)['sort'], 'popular');
      reloaded.dispose();
      expect(tester.takeException(), isNull);
    },
  );

  for (final itemCount in [20, 1, 0]) {
    testExplore('Refresh follows swipe direction with $itemCount comics', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.itemCount = itemCount;
      await openExplore(tester);
      expect(find.byType(FloatingActionButton), findsNothing);
      final pagination = tester.getRect(find.byType(ComicPaginationBar));
      final content = itemCount == 0
          ? find.text('暂无漫画')
          : find.byType(ComicList);
      final calls = fixture.calls.length;
      await tester.drag(content, const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(find.byType(FloatingActionButton), findsNothing);
      await tester.drag(content, const Offset(0, 80));
      await tester.pumpAndSettle();
      final fab = find.byType(FloatingActionButton);
      expect(fab, findsOneWidget);
      final rect = tester.getRect(fab);
      expect(rect.bottom, closeTo(pagination.top - 16, 1));
      expect(rect.right, closeTo(pagination.right - 16, 1));
      expect(tester.getRect(find.byType(ComicPaginationBar)), pagination);
      expect(fixture.calls.length, calls);
      await tester.drag(content, const Offset(0, -80));
      await tester.pumpAndSettle();
      expect(fab, findsNothing);
      await tester.drag(content, const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(fab, findsOneWidget);
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(fixture.calls.length, calls + 1);
      expect(fixture.calls.last.args['page'], 1);
      expect(tester.takeException(), isNull);
    });
  }

  testExplore(
    'Explore reuses the comic list, truncates metadata and has no selection actions',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openExplore(tester);
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.text('alpha latest first 0'), findsOneWidget);
      expect(find.text('Author 0'), findsOneWidget);
      expect(find.text('Adventure'), findsWidgets);
      expect(find.text('Details must stay hidden'), findsNothing);
      final author = tester.widget<Text>(find.text('Author 0'));
      expect(author.maxLines, 1);
      expect(author.overflow, TextOverflow.ellipsis);
      final tag = tester.widget<Text>(find.text('Adventure').first);
      expect(tag.maxLines, 2);
      await tester.tap(find.text('alpha latest first 0'));
      await tester.pumpAndSettle();
      expect(find.byType(ComicDetailPage), findsOneWidget);
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(
        find.text('Full description'),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .join(' | '),
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(ExplorePage), findsOneWidget);
      expect(find.text('alpha latest first 0'), findsOneWidget);
      expect(find.byTooltip('全选'), findsNothing);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testExplore('Jump errors and empty pages retain target navigation', (
    tester,
  ) async {
    fixture.onList = (source, args) => {
      ...fixture.page(source, args) as Map,
      'totalPages': 50,
    };
    await openExplore(tester);
    final count = fixture.calls.length;
    fixture.onList = (_, _) => throw StateError('jump failed');
    await tester.tap(find.text('第1/50页'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '40');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.textContaining('jump failed'), findsOneWidget);
    expect(find.text('第40/50页'), findsOneWidget);
    expect(find.text('alpha latest first 0'), findsNothing);
    expect(fixture.calls, hasLength(count + 1));
    expect(fixture.calls.last.args['page'], 40);
    fixture.onList = (_, _) => {'items': [], 'totalPages': 50};
    await tester.tap(find.text('第40/50页'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '41');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(find.text('第41/50页'), findsOneWidget);
    expect(find.text('暂无漫画'), findsOneWidget);
    expect(find.textContaining('jump failed'), findsNothing);
    expect(fixture.calls.last.args['page'], 41);
  });

  testExplore(
    'Columns keep scroll and page positions; refresh returns to page one',
    (tester) async {
      await openExplore(tester);
      await tester.drag(find.byType(ComicList), const Offset(0, -450));
      await tester.pumpAndSettle();
      final position = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ComicList),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;
      expect(position, greaterThan(0));
      await tester.tap(find.text('alpha · popular'));
      await tester.pumpAndSettle();
      expect(find.text('alpha popular first 0'), findsOneWidget);
      await tester.tap(find.text('alpha · latest'));
      await tester.pumpAndSettle();
      final restored = tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(ComicList),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .pixels;
      expect(restored, closeTo(position, 1));
      await tester.tap(find.text('下一页'));
      await tester.pumpAndSettle();
      expect(find.text('第2/2页'), findsOneWidget);
      await tester.drag(find.byType(ComicList), const Offset(0, 80));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(find.text('第1/2页'), findsOneWidget);
      expect(find.text('alpha latest first 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testExplore(
    'Scrolling offscreen and back downloads each thumbnail only once',
    (tester) async {
      final previous = HttpOverrides.current;
      HttpOverrides.global = null;
      final server = (await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      ))!;
      final downloads = <String, int>{};
      server.listen((request) async {
        final path = request.uri.path;
        downloads[path] = (downloads[path] ?? 0) + 1;
        request.response.headers.contentType = ContentType('image', 'png');
        request.response.add(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        );
        await request.response.close();
      });
      fixture.onList = (source, args) {
        final page = fixture.page(source, args) as Map;
        for (final comic in page['items'] as List) {
          (comic as Map)['coverUrl'] =
              'http://127.0.0.1:${server.port}/cover/${comic['id']}';
        }
        return page;
      };
      Future<void> settleImages() async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      try {
        await openExplore(tester);
        await settleImages();
        expect(downloads['/cover/first-0'], 1);
        await tester.drag(find.byType(ComicList), const Offset(0, -1800));
        await tester.pumpAndSettle();
        await settleImages();
        expect(find.text('alpha latest first 0'), findsNothing);
        await tester.drag(find.byType(ComicList), const Offset(0, 2200));
        await tester.pumpAndSettle();
        await settleImages();
        expect(find.text('alpha latest first 0'), findsOneWidget);
        expect(downloads['/cover/first-0'], 1);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.runAsync(() => server.close(force: true));
        HttpOverrides.global = previous;
      }
    },
  );

  testExplore(
    'Settings button opens the hub before Explore settings; dragging updates tabs',
    (tester) async {
      await openExplore(tester);
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(find.byType(ExploreSettingsPage), findsNothing);
      await tester.tap(find.widgetWithText(ListTile, '探索'));
      await tester.pumpAndSettle();
      expect(find.byType(ExploreSettingsPage), findsOneWidget);
      expect(find.text('alpha · latest'), findsOneWidget);
      expect(find.text('alpha · popular'), findsOneWidget);
      final drag = find.descendant(
        of: find.widgetWithText(ListTile, 'beta · latest'),
        matching: find.byIcon(Icons.drag_handle),
      );
      expect(drag, findsOneWidget);
      expect(
        tester.getCenter(drag).dx,
        lessThan(tester.getCenter(find.text('beta · latest')).dx),
      );
      final gesture = await tester.startGesture(tester.getCenter(drag));
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveTo(
        tester.getCenter(find.byIcon(Icons.drag_handle).first),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(fixture.explore.entries.first.sourceId, 'beta');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.widgetList<Tab>(find.byType(Tab)).map((tab) => tab.text), [
        'beta · latest',
        'alpha · latest',
        'alpha · popular',
      ]);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );

  testExplore(
    'No columns means blank content while settings remains accessible',
    (tester) async {
      await tester.runAsync(() async {
        await fixture.sources.setEnabled('alpha', false);
        await fixture.sources.setEnabled('beta', false);
      });
      await openExplore(tester);
      expect(find.byType(ComicList), findsNothing);
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('暂无漫画'), findsNothing);
      expect(find.byTooltip('设置'), findsOneWidget);
      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      await finish(tester);
    },
  );

  testExplore(
    'A failed first request exposes retry and an empty result is distinct from no columns',
    (tester) async {
      fixture.onList = (_, _) => throw StateError('offline');
      await openExplore(tester);
      expect(find.textContaining('offline'), findsOneWidget);
      fixture.onList = null;
      fixture.itemCount = 0;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.text('暂无漫画'), findsOneWidget);
      expect(find.byType(TabBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    },
  );
}
