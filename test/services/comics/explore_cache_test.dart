import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/explore/explore.dart';
import 'package:oho/services/search/search.dart';
import 'package:oho/ui/explore/explore_controller.dart';
import 'package:oho/ui/shared/comic_cover.dart';

import '../../support/ui_source.dart';

class _VisibleCovers extends ComicsService {
  _VisibleCovers({super.cache});
  final visits = <String>[];

  @override
  void touchThumbnail(ComicSummary summary) => visits.add(summary.id);

  @override
  Future<Uint8List?> thumbnail(ComicSummary summary) async => null;
}

void main() {
  testWidgets(
    'Only visible covers on the active route refresh access, including route reentry',
    (tester) async {
      final cache = ComicCache();
      cache.syncSources({'source': 'v1'});
      final content = _VisibleCovers(cache: cache);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: ListView(
              controller: scroll,
              children: [
                ComicThumbnail(
                  content: content,
                  summary: const ComicSummary(
                    sourceId: 'source',
                    id: 'a',
                    title: 'a',
                  ),
                ),
                const SizedBox(height: 1200),
                ComicThumbnail(
                  content: content,
                  summary: const ComicSummary(
                    sourceId: 'source',
                    id: 'b',
                    title: 'b',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(content.visits, ['a']);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(content.visits, ['a', 'b']);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('covered')),
        ),
      );
      await tester.pumpAndSettle();
      expect(content.visits, ['a', 'b']);
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(content.visits, ['a', 'b', 'b']);
      cache.syncSources({'source': 'v2'});
      await tester.pumpAndSettle();
      expect(content.visits, ['a', 'b', 'b', 'b']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(cache.close);
    },
  );

  test('Repeated search queries the source but shares the same cover with library and detail', () async {
    final h = await UiSourceHarness.create();
    addTearDown(h.close);
    final cache = ComicCache();
    addTearDown(cache.close);
    var searches = 0;
    h.runtime.handlers['search'] = (_) => {
      'items': [
        {
          'id': 'shared',
          'title': 'result ${++searches}',
          'coverUrl': 'https://covers/shared',
        },
      ],
      'totalPages': 1,
    };
    final search = SearchService(
      h.sources,
      await SearchCatalogModel.load(h.sources.model, h.preferences),
      cache: cache,
    );
    addTearDown(search.dispose);
    final entry = search.entries.single;
    final first = (await search.getPage(entry.id, 'same', 1)).items.single;
    var transfers = 0;
    await cache.cover(first, entry.revision, () async {
      transfers++;
      return Uint8List.fromList([1]);
    });
    final second = (await search.getPage(entry.id, 'same', 1)).items.single;
    expect(searches, 2);
    expect(second.title, 'result 2');
    expect(await search.readCover(second), [1]);
    final library = ComicsService(sources: h.sources, cache: cache);
    final detail = ComicsService(sources: h.sources, cache: cache);
    expect(await library.thumbnail(first), [1]);
    expect(await detail.thumbnail(second), [1]);
    expect(transfers, 1);
    expect(h.runtime.calls.where((call) => call.$1 == 'resolveImage'), isEmpty);
  });

  test(
    'Absent optional covers never fetch details to fill a list snapshot',
    () async {
      final h = await UiSourceHarness.create();
      addTearDown(h.close);
      final cache = ComicCache();
      addTearDown(cache.close);
      final summary = ComicSummary(
        sourceId: 'example.demo',
        id: 'missing',
        title: 'missing',
      );
      final first = ComicsService(sources: h.sources, cache: cache);
      final second = ComicsService(sources: h.sources, cache: cache);
      expect(await first.thumbnail(summary), isNull);
      expect(await second.thumbnail(summary), isNull);
      expect(h.runtime.calls.where((call) => call.$1 == 'getComic'), isEmpty);
    },
  );

  test('Explore retains independent full session snapshots but queries again after restart', () async {
    final h = await UiSourceHarness.create();
    addTearDown(h.close);
    final directory = Directory('${h.directory.path}/comic-cache');
    var now = DateTime(2026);
    final first = ComicCache(directory: directory, now: () => now);
    await first.initialize();
    final model = await ExploreCatalogModel.load(
      h.sources.model,
      h.preferences,
    );
    final service = ExploreService(h.sources, model, cache: first);
    final entry = service.entries.single;
    await service.getHome(entry);
    final groups = await service.getFilters(entry);
    await service.getPage(entry, 1, filterGroups: groups);
    await service.getPage(entry, 2, filterGroups: groups);
    final calls = h.runtime.calls.length;
    expect(service.homeStale(entry), isFalse);
    expect(service.cachedHome(entry)!.first.comics.single.title, '漫画推荐');
    expect((await service.getPage(entry, 1)).items.single.title, '漫画列表1');
    expect((await service.getPage(entry, 2)).items.single.title, '漫画列表2');
    expect(h.runtime.calls.length, calls);
    first.rememberDetails(entry.sourceId, {'id': '推荐', 'title': 'new title'});
    expect(service.cachedHome(entry)!.first.comics.single.title, '漫画推荐');
    now = now.add(const Duration(minutes: 16));
    expect(service.homeStale(entry), isTrue);
    expect(service.pageStale(entry), isTrue);
    expect(service.cachedHome(entry), isNotEmpty);
    service.dispose();
    await first.close();

    final restored = ComicCache(directory: directory, now: () => now);
    await restored.initialize();
    addTearDown(restored.close);
    final next = ExploreService(
      h.sources,
      await ExploreCatalogModel.load(h.sources.model, h.preferences),
      cache: restored,
    );
    addTearDown(next.dispose);
    expect(next.homeStale(entry), isTrue);
    expect(next.cachedHome(entry), isNull);
    expect(restored.details(ComicIdentity(entry.sourceId, '推荐')), isNull);
    expect((await next.getPage(entry, 1)).items.single.title, '漫画列表1');
    expect(h.runtime.calls.length, greaterThan(calls));
  });

  test('Expired pagination renders old data during refresh and on failure; success invalidates old pages', () async {
    final h = await UiSourceHarness.create(home: false);
    addTearDown(h.close);
    var now = DateTime(2026);
    final cache = ComicCache(now: () => now);
    addTearDown(cache.close);
    final service = ExploreService(
      h.sources,
      await ExploreCatalogModel.load(h.sources.model, h.preferences),
      cache: cache,
    );
    addTearDown(service.dispose);
    final entry = service.entries.single;
    final groups = await service.getFilters(entry);
    final filters = service.model.filtersFor(entry, groups: groups);
    await service.getPage(entry, 1, filters: filters, filterGroups: groups);
    await service.getPage(entry, 2, filters: filters, filterGroups: groups);
    now = now.add(const Duration(minutes: 16));
    final pending = Completer<Object?>();
    h.runtime.handlers['getList'] = (_) => pending.future;
    final container = ProviderContainer(
      overrides: [exploreCatalogProvider.overrideWith((ref) async => service)],
    );
    addTearDown(container.dispose);
    await container.read(exploreCatalogProvider.future);
    container.read(exploreControllerProvider);
    Future<void> until(bool Function() condition) async {
      for (var i = 0; i < 100 && !condition(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      expect(condition(), isTrue);
    }

    await until(() {
      final selected = container.read(exploreControllerProvider).selected;
      return selected?.current != null && selected!.loading;
    });
    expect(
      container
          .read(exploreControllerProvider)
          .selected!
          .current!
          .items
          .single
          .title,
      '漫画列表1',
    );
    pending.completeError(const SourceException('network', 'offline'));
    await until(
      () => container.read(exploreControllerProvider).selected?.error != null,
    );
    expect(
      container
          .read(exploreControllerProvider)
          .selected!
          .current!
          .items
          .single
          .title,
      '漫画列表1',
    );
    h.runtime.handlers['getList'] = (args) => {
      'items': [
        {'id': 'new${args['page']}', 'title': 'new page ${args['page']}'},
      ],
      'totalPages': 3,
    };
    await container.read(exploreControllerProvider.notifier).refresh();
    final fresh = container.read(exploreControllerProvider).selected!;
    expect(fresh.error, isNull);
    expect(fresh.current!.items.single.title, 'new page 1');
    expect(
      (await service.getPage(
        entry,
        2,
        filters: filters,
        filterGroups: groups,
      )).items.single.title,
      'new page 2',
    );
    expect(cache.details(ComicIdentity(entry.sourceId, '列表1')), isNull);
  });
}
