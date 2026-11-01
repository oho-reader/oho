import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/search/search_controller.dart';
import 'package:oho/ui/search/search_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';

import '../../support/ui_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('A delayed direct input result cannot navigate after the selected source changes', () async {
    final h = await UiSourceHarness.create();
    addTearDown(h.close);
    await UiSourceHarness.install(h.sources, 'example.other');
    final pending = Completer<Object?>();
    var parses = 0;
    h.runtime.handlers['resolveInput'] = (_) =>
        ++parses == 1 ? pending.future : null;
    final container = ProviderContainer(
      overrides: [
        sourceCatalogProvider.overrideWithValue(h.sources),
        preferencesRepositoryProvider.overrideWithValue(h.preferences),
      ],
    );
    addTearDown(container.dispose);
    final catalog = (await container.read(searchCatalogProvider.future))!;
    catalog.select('example.demo');
    final provider = searchControllerProvider((
      query: '123',
      resolveInput: true,
    ));
    final subscription = container.listen(provider, (_, _) {});
    addTearDown(subscription.close);
    await container.pump();
    await Future<void>.delayed(Duration.zero);
    expect(
      parses,
      1,
      reason:
          '${container.read(provider).sourceId} ${catalog.selected?.id} ${h.runtime.calls} error=${container.read(provider).pagination.error} loading=${container.read(provider).pagination.loading}',
    );
    catalog.select('example.other');
    await Future<void>.delayed(Duration.zero);
    pending.complete({'comicId': 'old-source-id'});
    await Future<void>.delayed(Duration.zero);
    final state = container.read(provider);
    expect(state.sourceId, 'example.other');
    expect(state.directResult, isNull);
    expect(state.pagination.current!.items.single.title, '漫画搜索123');
    expect(h.runtime.calls.where((c) => c.$1 == 'getComic'), isEmpty);
  });

  testWidgets(
    'Selected-source direct input opens detail; normal and tag queries retain search',
    (tester) async {
      await tester.runAsync(() async {
        final h = await UiSourceHarness.create();
        addTearDown(h.close);
        h.runtime.handlers['resolveInput'] = (args) =>
            args['input'] == 'jm123' || args['input'] == '123'
            ? {'comicId': '123'}
            : null;
        Widget app(Widget home) => ProviderScope(
          overrides: [
            sourceCatalogProvider.overrideWithValue(h.sources),
            preferencesRepositoryProvider.overrideWithValue(h.preferences),
          ],
          child: MaterialApp(home: home),
        );
        await tester.pumpWidget(app(const SearchPage()));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'jm123');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(
          find.byType(ComicDetailPage),
          findsOneWidget,
          reason: tester
              .widgetList<Text>(find.byType(Text))
              .map((t) => t.data)
              .toString(),
        );
        expect(find.text('漫画123'), findsOneWidget);
        expect(h.runtime.calls.where((c) => c.$1 == 'search'), isEmpty);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '普通关键词');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        expect(find.text('漫画搜索普通关键词'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        final parses = h.runtime.calls
            .where((c) => c.$1 == 'resolveInput')
            .length;
        await tester.pumpWidget(
          app(
            const SearchResultsPage(initialQuery: '123', resolveInput: false),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ComicDetailPage), findsNothing);
        expect(find.text('漫画搜索123'), findsOneWidget);
        expect(
          h.runtime.calls.where((c) => c.$1 == 'resolveInput').length,
          parses,
        );
        await tester.pumpWidget(const SizedBox());
      });
    },
  );
}
