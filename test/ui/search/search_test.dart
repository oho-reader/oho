import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/app/shell.dart';
import 'package:oho/services/search/search.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/search/search_page.dart';
import 'package:oho/ui/shared/comic_list.dart';

import '../../support/explore_fixture.dart';

void main() {
  late ExploreFixture fixture;
  late SearchService catalog;
  setUp(() async {
    fixture = ExploreFixture();
    await fixture.initialize();
    catalog = SearchService(
      fixture.sources,
      await SearchCatalogModel.load(fixture.sources.model),
    );
  });

  void searchTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        var closed = false;
        final closing = () async {
          await catalog.saved;
          catalog.dispose();
          await fixture.close();
          closed = true;
        }();
        for (var i = 0; i < 100 && !closed; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(closed, isTrue);
        await closing;
      }
    });
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceCatalogProvider.overrideWithValue(fixture.sources),
          searchCatalogProvider.overrideWith((ref) async => catalog),
        ],
        child: const MaterialApp(home: AppShell()),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsOneWidget);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (i > 3 &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
  }

  searchTest(
    'Home opens search; results paginate, edit, switch sources and open details',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await open(tester);
      expect(find.text('暂无搜索记录'), findsOneWidget);
      await submit(tester, 'comic');
      expect(find.byType(SearchResultsPage), findsOneWidget);
      expect(find.byType(ComicList), findsOneWidget);
      expect(find.text('alpha comic first 0'), findsOneWidget);
      expect(find.text('Author 0'), findsOneWidget);
      expect(find.byTooltip('全选'), findsNothing);
      await tester.tap(find.text('下一页'));
      await settle(tester);
      expect(find.text('第2/2页'), findsOneWidget);
      await submit(tester, 'new');
      expect(find.text('第1/2页'), findsOneWidget);
      expect(find.text('alpha new first 0'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'unsubmitted');
      tester.testTextInput.hide();
      await tester.tap(find.byType(DropdownButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('beta').last);
      await settle(tester);
      expect(find.text('beta new first 0'), findsOneWidget);
      expect(fixture.searchCalls.last.args['query'], 'new');
      await tester.tap(find.text('beta new first 0'));
      await settle(tester);
      expect(find.byType(ComicDetailPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('beta new first 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'History uses the current source, deduplicates, deletes and clears',
    (tester) async {
      catalog.record('older');
      catalog.record('comic');
      await open(tester);
      tester.testTextInput.hide();
      catalog.select('beta');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'comic'));
      await settle(tester);
      expect(find.text('beta comic first 0'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsOneWidget);
      expect(catalog.history, ['comic', 'older']);
      await tester.longPress(find.widgetWithText(ListTile, 'comic'));
      await tester.pumpAndSettle();
      expect(find.text('复制'), findsOneWidget);
      expect(find.text('删除'), findsOneWidget);
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(catalog.history, ['older']);
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.longPress(find.widgetWithText(ListTile, 'older'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('复制'));
      await tester.pumpAndSettle();
      expect(copied, 'older');
      expect(catalog.history, ['older']);
      await tester.tap(find.byTooltip('清空全部'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('清空'));
      await tester.pumpAndSettle();
      expect(find.text('暂无搜索记录'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'Empty keywords do not search; failures retry and empty results are explicit',
    (tester) async {
      await open(tester);
      await submit(tester, '   ');
      expect(find.byType(SearchResultsPage), findsNothing);
      expect(catalog.history, isEmpty);
      fixture.onSearch = (_, _) => throw StateError('offline');
      await submit(tester, 'comic');
      expect(find.textContaining('offline'), findsOneWidget);
      fixture.onSearch = null;
      fixture.itemCount = 0;
      await tester.tap(find.text('重试'));
      await settle(tester);
      expect(find.text('暂无搜索结果'), findsOneWidget);
      expect(catalog.history, ['comic']);
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'Entry wraps source buttons, switches groups without searching and submits selected filters',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.searchFilters['alpha'] = [
        {
          'key': 'field',
          'label': '搜索选项',
          'type': 'dropdown',
          'default': 'all',
          'options': [
            {'value': 'all', 'label': '全部'},
            {'value': 'author', 'label': '作者'},
          ],
        },
      ];
      fixture.searchFilters['beta'] = [
        {
          'key': 'order',
          'label': 'order',
          'type': 'dropdown',
          'options': [
            {'value': 'asc', 'label': '升序'},
            {'value': 'desc', 'label': '降序'},
          ],
        },
      ];
      await tester.runAsync(() async {
        await fixture.install('alpha', ['latest'], replace: true);
        await fixture.install('beta', ['latest'], replace: true);
        await fixture.sources.reorder(['beta', 'alpha']);
      });
      await open(tester);
      tester.testTextInput.hide();
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .take(2)
            .map((chip) => (chip.label as Text).data),
        ['beta', 'alpha'],
      );
      await tester.enterText(find.byType(TextField), 'comic');
      await tester.tap(find.text('作者'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('beta'));
      await tester.pumpAndSettle();
      expect(find.text('作者'), findsNothing);
      expect(find.text('order'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'comic',
      );
      await tester.tap(find.text('升序'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('alpha'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '作者'))
            .selected,
        isTrue,
      );
      expect(fixture.searchCalls, isEmpty);
      await submit(tester, 'comic');
      expect(fixture.searchCalls.last.args['filters'], {'field': 'author'});
      await tester.tap(find.text('下一页'));
      await settle(tester);
      expect(fixture.searchCalls.last.args['filters'], {'field': 'author'});
      expect(tester.takeException(), isNull);
    },
  );

  searchTest('No searchable sources show empty state and disable submission', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await fixture.sources.setEnabled('alpha', false);
      await fixture.sources.setEnabled('beta', false);
    });
    await open(tester);
    expect(find.text('暂无可搜索的漫画源'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(fixture.searchCalls, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
