import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/categories/categories.dart';
import 'package:oho/services/comics/cache.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/explore/explore.dart';
import 'package:oho/services/search/search.dart';

import '../../support/ui_source.dart';

Map<String, Object?> snapshot(String title, {String? cover}) => {
  'id': 'a',
  'title': title,
  'coverUrl': cover,
  'subtitle': '$title subtitle',
  'footer': '$title footer',
  'tags': [
    {'kind': 'genre', 'name': '$title tag'},
  ],
};

void main() {
  // Exercise real source transport, service merging and list-cache reconstruction.
  // A detail may contain entirely different fields, not just metadata-kind tags.
  test(
    'Details and other lists cannot rewrite home or paginated snapshots',
    () async {
      final h = await UiSourceHarness.create();
      addTearDown(h.close);
      final cache = ComicCache();
      addTearDown(cache.close);
      final explore = ExploreService(
        h.sources,
        await ExploreCatalogModel.load(h.sources.model, h.preferences),
        cache: cache,
      );
      addTearDown(explore.dispose);
      final search = SearchService(
        h.sources,
        await SearchCatalogModel.load(h.sources.model, h.preferences),
        cache: cache,
      );
      addTearDown(search.dispose);
      h.runtime.handlers['getHome'] = (_) => {
        'sections': [
          {
            'id': 'home',
            'title': 'Home',
            'comics': [snapshot('home')],
          },
        ],
      };
      h.runtime.handlers['getList'] = (args) => {
        'items': [snapshot('page ${args['page']}')],
        'totalPages': 2,
      };
      h.runtime.handlers['search'] = (_) => {
        'items': [snapshot('search')],
        'totalPages': 1,
      };
      h.runtime.handlers['getComic'] = (_) => {
        ...snapshot('details'),
        'tags': [
          {'kind': 'author', 'group': '作者', 'name': 'author'},
          {'kind': 'genre', 'group': '汉化组', 'name': 'team'},
          {'kind': 'metadata', 'group': '页数', 'name': '100'},
        ],
        'description': 'detail description',
      };
      final entry = explore.entries.single;
      final home = (await explore.getHome(entry)).single.comics.single;
      final first = (await explore.getPage(entry, 1)).items.single;
      final second = (await explore.getPage(entry, 2)).items.single;
      final content = ComicsService(sources: h.sources, cache: cache);
      final fullDetails = h.runtime.handlers['getComic']!;
      h.runtime.handlers['getComic'] = (_) => {'id': 'a', 'title': 'direct'};
      final direct = await content.detailsByIdentity(home.identity);
      expect(direct.summary.tags, isEmpty);
      expect(direct.summary.subtitle, isNull);
      expect(direct.summary.footer, isNull);
      h.runtime.handlers['getComic'] = fullDetails;
      final details = await content.details(home);
      expect(details.summary.title, 'details');
      expect(details.summary.tags.map((tag) => tag.name), [
        'author',
        'team',
        '100',
      ]);
      await search.getPage(search.entries.single.id, 'query', 1);
      expect(
        explore.cachedHome(entry)!.single.comics.single.toJson(),
        home.toJson(),
      );
      expect(
        (await explore.getPage(entry, 1)).items.single.toJson(),
        first.toJson(),
      );
      expect(
        (await explore.getPage(entry, 2)).items.single.toJson(),
        second.toJson(),
      );
      expect(
        cache.details(home.identity)!.summary.toJson(),
        details.summary.toJson(),
      );
      expect(cache.details(home.identity)!.description, 'detail description');

      // Explicit list refresh is the only way to replace that list's snapshot.
      h.runtime.handlers['getHome'] = (_) => {
        'sections': [
          {
            'id': 'home',
            'title': 'Home',
            'comics': [snapshot('refreshed home')],
          },
        ],
      };
      expect(
        (await explore.getHome(entry)).single.comics.single.title,
        'refreshed home',
      );
      expect(
        (await explore.getPage(entry, 1)).items.single.toJson(),
        first.toJson(),
      );
    },
  );

  test('Retained detail snapshots survive restart', () async {
    final directory = await Directory.systemTemp.createTemp('oho-snapshots-');
    addTearDown(() => directory.delete(recursive: true));
    final list = ComicSummary.fromJson('source', snapshot('list'));
    final detail = ComicSummary.fromJson('source', snapshot('detail'));
    final cache = ComicCache(directory: directory);
    await cache.initialize();
    cache.retain({list.identity.key});
    cache.rememberDetails('source', {
      ...detail.toJson(),
      'description': 'description',
    });
    await cache.close();
    final restored = ComicCache(directory: directory);
    await restored.initialize();
    addTearDown(restored.close);
    expect(restored.details(list.identity)!.summary.toJson(), detail.toJson());
    expect(restored.details(list.identity)!.description, 'description');
  });

  test(
    'Cover consumers use their own URL even after details load another cover',
    () async {
      final h = await UiSourceHarness.create();
      addTearDown(h.close);
      final cache = ComicCache();
      addTearDown(cache.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <String>[];
      server.listen((request) async {
        requests.add(request.uri.path);
        request.response.add([request.uri.path == '/list' ? 1 : 2]);
        await request.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      final list = ComicSummary.fromJson(
        'example.demo',
        snapshot('list', cover: '$base/list'),
      );
      h.runtime.handlers['getComic'] = (_) =>
          snapshot('detail', cover: '$base/detail');
      final content = ComicsService(sources: h.sources, cache: cache);
      final key = content.thumbnailKey(list);
      expect(await content.thumbnail(list), [1]);
      final detail = await content.details(list);
      expect(content.thumbnailKey(list), key);
      expect(content.cachedThumbnail(list), [1]);
      expect(await content.cover(detail.summary), [2]);
      expect(await content.thumbnail(list), [1]);
      final search = SearchService(
        h.sources,
        await SearchCatalogModel.load(h.sources.model, h.preferences),
        cache: cache,
      );
      addTearDown(search.dispose);
      final categories = CategoryService(
        h.sources,
        await CategoryCatalogModel.load(h.sources.model, h.preferences),
        cache: cache,
      );
      addTearDown(categories.dispose);
      expect(await search.readCover(list), [1]);
      expect(
        await categories.readCover(
          CategoryEntry(categories.entries.single, 'Category', const {
            'kind': 'category',
          }),
          list,
        ),
        [1],
      );
      expect(requests, ['/list', '/detail', '/list']);
      final missing = ComicSummary.fromJson(list.sourceId, snapshot('missing'));
      expect(await content.thumbnail(missing), isNull);
      expect(requests, hasLength(3));
      expect(
        h.runtime.calls.where((call) => call.$1 == 'getComic'),
        hasLength(1),
      );
    },
  );
}
