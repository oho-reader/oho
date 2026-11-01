import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/ui/search/search_controller.dart';
import 'package:oho/ui/search/search_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';

import '../../support/ui_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'A delayed search cannot publish after the selected source changes',
    () async {
      final h = await UiSourceHarness.create();
      addTearDown(h.close);
      await UiSourceHarness.install(h.sources, 'example.other');
      final pending = Completer<Object?>();
      var searches = 0;
      h.runtime.handlers['search'] = (_) => ++searches == 1
          ? pending.future
          : {
              'items': [UiSourceRuntime.comic('new-source')],
              'totalPages': 1,
            };
      final container = ProviderContainer(
        overrides: [
          sourceCatalogProvider.overrideWithValue(h.sources),
          preferencesRepositoryProvider.overrideWithValue(h.preferences),
        ],
      );
      addTearDown(container.dispose);
      final catalog = (await container.read(searchCatalogProvider.future))!;
      catalog.select('example.demo');
      final provider = searchControllerProvider('123');
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      await container.pump();
      await Future<void>.delayed(Duration.zero);
      expect(searches, 1);
      catalog.select('example.other');
      await Future<void>.delayed(Duration.zero);
      pending.complete({
        'items': [UiSourceRuntime.comic('old-source')],
        'totalPages': 1,
      });
      await Future<void>.delayed(Duration.zero);
      final state = container.read(provider);
      expect(state.sourceId, 'example.other');
      expect(state.pagination.current!.items.single.title, '漫画new-source');
      expect(h.runtime.calls.where((c) => c.$1 == 'resolveInput'), isEmpty);
      expect(h.runtime.calls.where((c) => c.$1 == 'getComic'), isEmpty);
    },
  );

  testWidgets(
    'Source-matched shortcuts persist during edits, open without history, and never intercept search',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create();
        addTearDown(h.close);
        await UiSourceHarness.install(h.sources, 'example.other');
        final pendingInputs = <String, Completer<Object?>>{};
        h.runtime.handlers['resolveInput'] = (args) {
          final input = args['input'] as String;
          final pending = pendingInputs[input];
          if (pending != null) return pending.future;
          final match = RegExp(
            r'^(?:jm)?([0-9]+)$',
            caseSensitive: false,
          ).firstMatch(input);
          return match == null ? null : {'comicId': match[1]};
        };
        Future<void> settle() async {
          await tester.pumpAndSettle();
          await Future<void>.delayed(Duration.zero);
          await tester.pumpAndSettle();
        }

        Future<void> type(String input) async {
          await tester.enterText(find.byType(TextField), input);
          await settle();
        }

        final demoShortcut = find.text('打开漫画：example.demo');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceCatalogProvider.overrideWithValue(h.sources),
              preferencesRepositoryProvider.overrideWithValue(h.preferences),
            ],
            child: const MaterialApp(home: SearchPage()),
          ),
        );
        await settle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(SearchPage)),
        );
        final catalog = (await container.read(searchCatalogProvider.future))!;
        catalog.select('example.other');
        await settle();
        for (final input in ['123', 'jm123', 'JM123', 'jM123', ' 123 ']) {
          await type(input);
          expect(demoShortcut, findsOneWidget);
          expect(find.text('打开漫画：example.other'), findsOneWidget);
          expect(find.widgetWithText(ListTile, '123'), findsNWidgets(2));
          expect(find.text('建议'), findsOneWidget);
          expect(find.text('搜索历史'), findsNothing);
        }
        final overlay = tester.element(find.text('建议'));
        pendingInputs['1234'] = Completer<Object?>();
        await type('1234');
        expect(identical(tester.element(find.text('建议')), overlay), isTrue);
        expect(find.text('搜索历史'), findsNothing);
        final staleTile = tester.widget<ListTile>(
          find.ancestor(of: demoShortcut, matching: find.byType(ListTile)),
        );
        expect(staleTile.onTap, isNull);
        pendingInputs['1234']!.complete({'comicId': '1234'});
        await settle();
        expect(identical(tester.element(find.text('建议')), overlay), isTrue);
        expect(find.widgetWithText(ListTile, '1234'), findsNWidgets(2));
        await type('12345');
        expect(identical(tester.element(find.text('建议')), overlay), isTrue);
        expect(find.widgetWithText(ListTile, '12345'), findsNWidgets(2));
        await type('12345x');
        expect(demoShortcut, findsNothing);
        expect(find.text('搜索历史'), findsOneWidget);
        await type('12345');
        expect(demoShortcut, findsOneWidget);
        await type('jm');
        expect(demoShortcut, findsNothing);
        await type('JM123');
        expect(demoShortcut, findsOneWidget);
        await tester.tap(find.byTooltip('关闭建议'));
        await settle();
        expect(find.text('搜索历史'), findsOneWidget);
        expect(demoShortcut, findsNothing);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'JM123',
        );
        await tester.tap(find.byType(TextField));
        await settle();
        expect(find.byTooltip('关闭建议'), findsNothing);
        await type('JM1234');
        expect(demoShortcut, findsOneWidget);
        await type('123');
        expect(h.runtime.calls.where((c) => c.$1 == 'getComic'), isEmpty);
        await tester.tap(demoShortcut);
        await settle();
        expect(find.byType(ComicDetailPage), findsOneWidget);
        expect(
          tester
              .widget<ComicDetailPage>(find.byType(ComicDetailPage))
              .summary
              .sourceId,
          'example.demo',
        );
        expect(find.text('漫画123'), findsOneWidget);
        expect(catalog.history, isEmpty);
        expect(catalog.selected!.id, 'example.other');
        expect(h.runtime.calls.where((c) => c.$1 == 'search'), isEmpty);
        await tester.pageBack();
        await settle();
        await tester.enterText(find.byType(TextField), '123');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await settle();
        expect(find.byType(ComicDetailPage), findsNothing);
        expect(find.text('漫画搜索123'), findsOneWidget);
        expect(catalog.history, ['123']);
        await type('JM456');
        expect(demoShortcut, findsOneWidget);
        expect(find.widgetWithText(ListTile, '456'), findsNWidgets(2));
        expect(find.text('漫画搜索123'), findsNothing);
        expect(find.text('下一页'), findsNothing);
        await tester.tap(find.byTooltip('关闭建议'));
        await settle();
        expect(find.text('漫画搜索123'), findsOneWidget);
        expect(find.text('下一页'), findsOneWidget);
        await type('JM456x');
        expect(demoShortcut, findsNothing);
        await type('JM456');
        expect(demoShortcut, findsOneWidget);
        h.runtime.handlers['getComic'] = (_) =>
            throw const SourceException('notFound', '作品不存在');
        await tester.tap(demoShortcut, kind: PointerDeviceKind.mouse);
        await settle();
        expect(find.byType(ComicDetailPage), findsOneWidget);
        expect(find.textContaining('作品不存在'), findsWidgets);
        expect(catalog.history, ['123']);
        expect(h.runtime.calls.where((c) => c.$1 == 'search').length, 1);
        await tester.pumpWidget(const SizedBox());
      });
    },
  );
}
