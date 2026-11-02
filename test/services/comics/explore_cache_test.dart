import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/explore/explore.dart';
import 'package:oho/ui/explore/explore_controller.dart';

import '../../support/ui_source.dart';

void main() {
  test('Absent optional covers do not repeatedly resolve details across library services', () async {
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
    expect(
      h.runtime.calls.where((call) => call.$1 == 'getComic'),
      hasLength(1),
    );
  });

  test('Explore persists identity-only home and pages, sharing fresh partial metadata', () async {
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
    expect(next.homeStale(entry), isFalse);
    expect(next.cachedHome(entry)!.first.comics.single.title, '漫画推荐');
    expect((await next.getPage(entry, 1)).items.single.title, '漫画列表1');
    expect((await next.getPage(entry, 2)).items.single.title, '漫画列表2');
    expect(h.runtime.calls.length, calls);
    restored.remember(entry.sourceId, {'id': '推荐', 'title': 'new title'});
    expect(next.cachedHome(entry)!.first.comics.single.title, 'new title');
    now = now.add(const Duration(minutes: 16));
    expect(next.homeStale(entry), isTrue);
    expect(next.pageStale(entry), isTrue);
    expect(next.cachedHome(entry), isNotEmpty);
    expect(h.runtime.calls.length, calls);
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
    expect(cache.summary(ComicIdentity(entry.sourceId, '列表1'))!.title, '漫画列表1');
  });
}
