import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/app/shell.dart';
import 'package:oho/models/search/search_settings.dart';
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
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byTooltip('搜索'));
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

  searchTest(
    'All main tabs open search and preserve the selected tab on return',
    (tester) async {
      await open(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      for (final tab in ['首页', '收藏', '探索', '分类']) {
        await tester.tap(find.widgetWithText(NavigationDestination, tab));
        await settle(tester);
        expect(find.byTooltip('搜索'), findsOneWidget);
        expect(find.byTooltip('设置'), findsOneWidget);
        expect(
          tester.getCenter(find.byTooltip('搜索')).dx,
          lessThan(tester.getCenter(find.byTooltip('设置')).dx),
        );
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.byTooltip('搜索'));
        await tester.pumpAndSettle();
        expect(find.byType(SearchPage), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        final navigation = tester.widget<NavigationBar>(
          find.byType(NavigationBar),
        );
        expect(
          (navigation.destinations[navigation.selectedIndex]
                  as NavigationDestination)
              .label,
          tab,
        );
        await tester.tap(find.byTooltip('设置'));
        await tester.pumpAndSettle();
        expect(find.text('设置'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> submit(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
  }

  searchTest(
    'Unknown-total jump validates positives and shows an empty target',
    (tester) async {
      fixture.onSearch = (_, _) => {
        'items': [
          {'id': 'first', 'title': 'First comic'},
        ],
      };
      await open(tester);
      await submit(tester, 'comic');
      final count = fixture.searchCalls.length;
      await tester.tap(find.text('第1页'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '0');
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(fixture.searchCalls, hasLength(count));
      expect(find.byType(AlertDialog), findsOneWidget);
      fixture.onSearch = (_, _) => {'items': []};
      await tester.enterText(find.byType(TextFormField), '400');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
      expect(fixture.searchCalls, hasLength(count + 1));
      expect(fixture.searchCalls.last.args['page'], 400);
      expect(find.text('第400页'), findsOneWidget);
      expect(find.text('暂无搜索结果'), findsOneWidget);
      expect(find.text('First comic'), findsNothing);
    },
  );

  Future<void> toggleFilter(WidgetTester tester) async {
    await tester.tap(find.byTooltip('搜索选项'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认'));
    await settle(tester);
  }

  Future<void> configureFilters(WidgetTester tester) async {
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
        'default': 'asc',
        'options': [
          {'value': 'asc', 'label': '升序'},
          {'value': 'desc', 'label': '降序'},
        ],
      },
    ];
    await tester.runAsync(() async {
      await fixture.install('alpha', ['latest'], replace: true);
      await fixture.install('beta', ['latest'], replace: true);
    });
  }

  searchTest(
    'Condition drafts cancel on close, barrier and back without changing the search',
    (tester) async {
      await configureFilters(tester);
      await open(tester);
      await submit(tester, 'comic');
      for (final dismiss in ['close', 'barrier', 'back']) {
        final calls = fixture.searchCalls.length;
        await tester.tap(find.byTooltip('搜索选项'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('作者'));
        await tester.tap(find.text('beta'));
        await tester.pumpAndSettle();
        expect(find.text('作者'), findsNothing);
        await tester.tap(find.text('降序'));
        await tester.pumpAndSettle();
        expect(catalog.selected!.id, 'alpha');
        expect(catalog.filtersFor('alpha'), {'field': 'all'});
        expect(catalog.filtersFor('beta'), {'order': 'asc'});
        expect(fixture.searchCalls.length, calls);
        if (dismiss == 'close') {
          await tester.tap(find.byTooltip('关闭'));
        } else if (dismiss == 'barrier') {
          await tester.tapAt(const Offset(4, 4));
        } else {
          await tester.binding.handlePopRoute();
        }
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
        expect(catalog.selected!.id, 'alpha');
        expect(fixture.searchCalls.length, calls);
      }
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'Confirm commits conditions once, uses edited text and resets pagination',
    (tester) async {
      await configureFilters(tester);
      await open(tester);
      await submit(tester, 'comic');
      await tester.tap(find.text('下一页'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), ' edited ');
      tester.testTextInput.hide();
      final calls = fixture.searchCalls.length;
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('beta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('降序'));
      await tester.tap(find.text('alpha'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('beta'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '降序'))
            .selected,
        isTrue,
      );
      await tester.tap(find.text('确认'));
      await settle(tester);
      expect(fixture.searchCalls.length, calls + 1);
      expect(fixture.searchCalls.last.source, 'beta');
      expect(fixture.searchCalls.last.args, {
        'query': 'edited',
        'page': 1,
        'filters': {'order': 'desc'},
      });
      expect(find.text('第1/2页'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        ' edited ',
      );
      expect(catalog.history.first, 'edited');
      await tester.tap(find.text('下一页'));
      await settle(tester);
      expect(fixture.searchCalls.last.args['filters'], {'order': 'desc'});
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '降序'))
            .selected,
        isTrue,
      );
      expect(catalog.selected!.id, 'beta');
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'An empty input cannot confirm conditions or overwrite the active search',
    (tester) async {
      await open(tester);
      await submit(tester, 'comic');
      await tester.tap(find.byTooltip('清空输入'));
      final calls = fixture.searchCalls.length;
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('beta'));
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(find.text('请输入搜索关键词'), findsOneWidget);
      expect(catalog.selected!.id, 'alpha');
      expect(fixture.searchCalls.length, calls);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      expect(find.text('alpha comic first 0'), findsOneWidget);
    },
  );

  searchTest(
    'Pagination stays pinned through scrolling, loading, errors and empty results',
    (tester) async {
      await open(tester);
      await submit(tester, 'comic');
      final results = find.byType(SearchResultsPage);
      final scaffold = find
          .descendant(of: results, matching: find.byType(Scaffold))
          .first;
      final bar = tester.widget<Scaffold>(scaffold).bottomNavigationBar!;
      final bottom = tester.getRect(find.byWidget(bar));
      expect(
        bottom.bottom,
        tester.view.physicalSize.height / tester.view.devicePixelRatio,
      );
      await tester.drag(find.byType(ComicList), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.text('下一页')).bottom, greaterThan(bottom.top));
      final response = Completer<Object?>();
      fixture.onSearch = (_, _) => response.future;
      expect(find.byTooltip('刷新'), findsNothing);
      await tester.tap(find.byType(TextField));
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(find.text('上一页'), findsOneWidget);
      expect(find.text('下一页'), findsOneWidget);
      response.completeError(StateError('offline'));
      await settle(tester);
      expect(find.textContaining('offline'), findsOneWidget);
      expect(find.text('下一页'), findsOneWidget);
      fixture.onSearch = null;
      fixture.itemCount = 0;
      await tester.tap(find.text('重试'));
      await settle(tester);
      expect(find.text('暂无搜索结果'), findsOneWidget);
      expect(find.text('上一页'), findsOneWidget);
      expect(find.text('下一页'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'Many groups scroll in a narrow dialog and unavailable draft sources cannot confirm',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      fixture.searchFilters['beta'] = [
        for (var i = 0; i < 12; i++)
          {
            'key': 'group$i',
            'label': '选项组$i',
            'type': 'dropdown',
            'options': [
              {'value': 'a', 'label': '选项A$i'},
              {'value': 'b', 'label': '选项B$i'},
            ],
          },
      ];
      await tester.runAsync(
        () => fixture.install('beta', ['latest'], replace: true),
      );
      await open(tester);
      await submit(tester, 'comic');
      final calls = fixture.searchCalls.length;
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('beta'));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -1500),
      );
      await tester.pumpAndSettle();
      expect(find.text('选项组11').hitTestable(), findsOneWidget);
      expect(find.text('过滤').hitTestable(), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).subtitle,
        isNull,
      );
      expect(
        tester.getRect(find.byType(SwitchListTile)).top,
        greaterThan(tester.getRect(find.byType(SingleChildScrollView)).bottom),
      );
      expect(find.text('确认').hitTestable(), findsOneWidget);
      await tester.runAsync(() => fixture.sources.setEnabled('beta', false));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '确认'))
            .onPressed,
        isNull,
      );
      expect(fixture.searchCalls.length, calls);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'Home opens search; results paginate, edit, switch sources and open details',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await open(tester);
      expect(find.text('暂无搜索记录'), findsNothing);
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
      expect(find.byType(DropdownButton<String>), findsNothing);
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('beta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认'));
      await settle(tester);
      expect(find.text('beta unsubmitted first 0'), findsOneWidget);
      expect(fixture.searchCalls.last.args['query'], 'unsubmitted');
      await tester.tap(find.text('beta unsubmitted first 0'));
      await settle(tester);
      expect(find.byType(ComicDetailPage), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('beta unsubmitted first 0'), findsOneWidget);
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
      expect(find.text('暂无搜索记录'), findsNothing);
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
        ['alpha', 'beta'],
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

  searchTest(
    'Search settings reorder sources without searching or changing source manager order',
    (tester) async {
      await open(tester);
      await submit(tester, 'comic');
      final calls = fixture.searchCalls.length;
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      expect(find.text('搜索设置'), findsNothing);
      expect(
        find.ancestor(of: find.byTooltip('搜索设置'), matching: find.byType(Row)),
        findsWidgets,
      );
      expect(
        tester.getCenter(find.text('搜索选项')).dy,
        tester.getCenter(find.byTooltip('搜索设置')).dy,
      );
      await tester.tap(find.byTooltip('搜索设置'));
      await tester.pumpAndSettle();
      expect(find.byType(ReorderableListView), findsNothing);
      await tester.tap(find.text('漫画源排序'));
      await tester.pumpAndSettle();
      final handle = find.descendant(
        of: find.widgetWithText(ListTile, 'beta'),
        matching: find.byIcon(Icons.drag_handle),
      );
      expect(
        tester.getCenter(handle).dx,
        lessThan(tester.getCenter(find.text('beta')).dx),
      );
      final gesture = await tester.startGesture(tester.getCenter(handle));
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveTo(
        tester.getCenter(find.byIcon(Icons.drag_handle).first),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(catalog.entries.map((entry) => entry.id), ['beta', 'alpha']);
      expect(catalog.selected!.id, 'alpha');
      expect(fixture.sources.installed.map((source) => source.manifest.id), [
        'alpha',
        'beta',
      ]);
      expect(fixture.searchCalls, hasLength(calls));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('过滤规则'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .map((chip) => (chip.label as Text).data),
        ['beta', 'alpha'],
      );
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .map((chip) => (chip.label as Text).data),
        ['beta', 'alpha'],
      );
      expect(tester.takeException(), isNull);
    },
  );

  searchTest(
    'Filter drafts only apply on confirm; closing, barrier and back discard changes',
    (tester) async {
      await tester.runAsync(() async {
        final settings = await SearchSettingsModel.load();
        await settings.add(
          SearchFilterRule(keyword: 'Author', scope: SearchFilterScope.tags),
        );
        settings.dispose();
      });
      await open(tester);
      await submit(tester, 'comic');
      final calls = fixture.searchCalls.length;
      for (final dismiss in ['close', 'barrier', 'back']) {
        await tester.tap(find.byTooltip('搜索选项'));
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
          isTrue,
        );
        await tester.tap(find.byType(SwitchListTile));
        await tester.pumpAndSettle();
        expect(find.text('隐藏了 20 项', skipOffstage: false), findsOneWidget);
        if (dismiss == 'close') {
          await tester.tap(find.byTooltip('关闭'));
        } else if (dismiss == 'barrier') {
          await tester.tapAt(const Offset(4, 4));
        } else {
          await tester.binding.handlePopRoute();
        }
        await tester.pumpAndSettle();
        expect(find.text('隐藏了 20 项'), findsOneWidget);
        expect(fixture.searchCalls, hasLength(calls));
      }
      await toggleFilter(tester);
      expect(find.textContaining('隐藏了'), findsNothing);
      expect(find.text('alpha comic first 0'), findsOneWidget);
      expect(fixture.searchCalls, hasLength(calls));
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(find.textContaining('隐藏了', skipOffstage: false), findsNothing);
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(find.text('隐藏了 20 项'), findsOneWidget);
      expect(fixture.searchCalls, hasLength(calls));
    },
  );

  searchTest(
    'Global filters include authors, preserve paging and bypass only for this page',
    (tester) async {
      await tester.runAsync(() async {
        final settings = await SearchSettingsModel.load();
        await settings.add(
          SearchFilterRule(keyword: 'Author', scope: SearchFilterScope.tags),
        );
        settings.dispose();
      });
      await open(tester);
      await submit(tester, 'comic');
      expect(find.text('隐藏了 20 项'), findsOneWidget);
      expect(tester.widget<ComicList>(find.byType(ComicList)).entries, isEmpty);
      expect(find.text('暂无搜索结果'), findsNothing);
      expect(fixture.searchCalls, hasLength(1));
      await tester.tap(find.text('下一页'));
      await settle(tester);
      expect(find.text('第2/2页'), findsOneWidget);
      expect(fixture.searchCalls, hasLength(2));
      expect(find.byType(Switch), findsNothing);
      await toggleFilter(tester);
      expect(find.textContaining('隐藏了'), findsNothing);
      expect(find.text('alpha comic second 0'), findsOneWidget);
      expect(fixture.searchCalls, hasLength(2));
      await submit(tester, 'new');
      expect(find.text('alpha new first 0'), findsOneWidget);
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await tester.tap(find.byTooltip('搜索设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('过滤规则'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('删除规则'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(SearchResultsPage)),
      );
      final settings = container.read(searchSettingsModelProvider).value!;
      settings.add(
        SearchFilterRule(keyword: 'new', scope: SearchFilterScope.title),
      );
      await tester.pumpAndSettle();
      final calls = fixture.searchCalls.length;
      await toggleFilter(tester);
      expect(find.text('隐藏了 20 项'), findsOneWidget);
      expect(fixture.searchCalls, hasLength(calls));
      settings.update(0, SearchFilterRule(keyword: 'nonexistent'));
      await tester.pumpAndSettle();
      expect(find.text('alpha new first 0'), findsOneWidget);
      expect(find.textContaining('隐藏了'), findsNothing);
      settings.update(
        0,
        SearchFilterRule(keyword: 'Author', scope: SearchFilterScope.tags),
      );
      await tester.pumpAndSettle();
      await toggleFilter(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await submit(tester, 'comic');
      expect(find.text('隐藏了 20 项'), findsOneWidget);
      await tester.tap(find.byTooltip('搜索选项'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue,
      );
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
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
