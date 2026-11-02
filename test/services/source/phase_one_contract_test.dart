import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/database/repositories/favorites.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/models/sources/filter_selection.dart';
import 'package:oho/models/sources/sources.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/favorites/network_favorites.dart';

import '../../support/ui_source.dart';

Map<String, Object?> multi({Object? defaults = const ['a']}) => {
  'key': 'category',
  'label': '类别',
  'type': 'multiselect',
  'default': defaults,
  'options': [
    {'value': 'a', 'label': 'A'},
    {'value': 'b', 'label': 'B'},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final invalid = throwsA(isA<SourceException>());

  test(
    'Pagination declarations are per hook, explicit and default to page',
    () {
      final runtime = UiSourceRuntime();
      final description = runtime.description;
      validateSourceDescription(description);
      expect(sourcePagination(description, 'search'), 'page');
      validateSourceDescription({
        ...description,
        'pagination': {'search': 'cursor', 'getList': 'page'},
      });
      for (final modes in [
        null,
        {'search': 'offset'},
        {'getComic': 'cursor'},
        {'missing': 'page'},
        {'search': null},
      ]) {
        if (modes == null) continue;
        expect(
          () =>
              validateSourceDescription({...description, 'pagination': modes}),
          invalid,
        );
      }
      for (final method in ['search', 'getList', 'getFavoriteComics']) {
        validateSourceResult(method, {
          'items': [],
          'nextCursor': null,
        }, pagination: 'cursor');
        for (final result in [
          {'items': []},
          {'items': [], 'nextCursor': ''},
          {'items': [], 'nextCursor': 2},
        ]) {
          expect(
            () => validateSourceResult(method, result, pagination: 'cursor'),
            invalid,
          );
        }
      }
      expect(
        () => validateSourceResult('getFavoriteComics', {'items': []}),
        invalid,
      );
      validateSourceResult('search', {'items': []});
    },
  );

  test('Multiselect defaults and choices validate strictly; empty choice persists and targets isolate', () {
    final filter = SearchFilter(multi());
    validateSourceFilters([multi()]);
    for (final defaults in [
      null,
      'a',
      ['missing'],
      ['a', 'a'],
      [2],
    ]) {
      expect(() => validateSourceFilters([multi(defaults: defaults)]), invalid);
      expect(() => SearchFilter(multi(defaults: defaults)), invalid);
    }
    final selections = SourceFilterSelections(null);
    selections.apply('source/target1', [filter], {'category': <String>[]});
    selections.apply(
      'source/target2',
      [filter],
      {
        'category': ['b'],
      },
    );
    final restored = SourceFilterSelections(selections.json);
    expect(restored.forKey('source/target1', [filter]), {'category': []});
    expect(restored.forKey('source/target2', [filter]), {
      'category': ['b'],
    });
    expect(restored.forKey('other/target1', [filter]), {
      'category': ['a'],
    });
    for (final bad in [
      'a',
      ['a', 'missing'],
      ['b', 'b'],
      [3],
    ]) {
      expect(sourceFilterValues([filter], {'category': bad}), {
        'category': ['a'],
      });
    }
    final noDefault = multi()..remove('default');
    expect(sourceFilterValues([SearchFilter(noDefault)], {}), {'category': []});
    final disabled = SearchFilter({...multi(), 'enabled': false});
    selections.apply('source/target2', [disabled], {'category': []});
    expect(selections.forKey('source/target2', [disabled]), {
      'category': ['b'],
    });
  });

  test('Metadata validates finite rating ranges and summary snapshots merge omission versus null', () {
    final data = {
      'id': '1',
      'title': 'One',
      'subtitle': 'Alternate',
      'footer': '174 likes',
      'badge': {'text': 'English', 'tagGroup': 'language'},
      'rating': {'value': 4.5, 'max': 5, 'count': 0},
      'readingMode': 'gallery',
      'tags': [
        {
          'kind': 'genre',
          'name': '原文',
          'group': '组',
          'searchQuery': 'x:y',
          'translation': {'namespace': 'female', 'name': 'original'},
        },
      ],
    };
    validateSourceResult('getComic', data);
    final summary = ComicSummary.fromJson('example.demo', data);
    final restored = ComicSummary.fromJson(
      'example.demo',
      jsonDecode(jsonEncode(summary.toJson())) as Map,
    );
    expect(restored.toJson(), summary.toJson());
    final retained = ComicDetails.merge(summary, {'id': '1', 'title': 'New'});
    expect(retained.subtitle, 'Alternate');
    expect(restored.footer, '174 likes');
    expect(retained.summary.footer, '174 likes');
    expect(restored.badge!.text, 'English');
    expect(retained.summary.badge!.tagGroup, 'language');
    expect(retained.rating!.value, 4.5);
    expect(retained.readingMode, 'gallery');
    final cleared = ComicDetails.merge(retained.summary, {
      'id': '1',
      'title': 'New',
      'subtitle': null,
      'footer': null,
      'badge': null,
      'rating': null,
      'readingMode': null,
    });
    expect(cleared.subtitle, isNull);
    expect(cleared.summary.footer, isNull);
    expect(cleared.summary.badge, isNull);
    expect(cleared.rating, isNull);
    expect(cleared.readingMode, 'chapters');
    for (final badge in [
      'English',
      <String, Object?>{},
      {'text': ''},
      {'text': 4},
      {'text': 'English', 'tagGroup': ''},
      {'text': 'English', 'tagGroup': 4},
    ]) {
      expect(
        () => validateSourceResult('getComic', {...data, 'badge': badge}),
        invalid,
      );
      expect(
        () => ComicSummary.fromJson('x', {...data, 'badge': badge}),
        invalid,
      );
    }
    for (final rating in [
      {'value': double.nan, 'max': 5},
      {'value': 1, 'max': double.infinity},
      {'value': -1, 'max': 5},
      {'value': 6, 'max': 5},
      {'value': 0, 'max': 0},
      {'value': 1, 'max': 5, 'count': -1},
      {'value': 1, 'max': 5, 'count': 1.2},
      {'value': 1, 'max': 5, 'count': null},
    ]) {
      expect(
        () => validateSourceResult('search', {
          'items': [
            {...data, 'rating': rating},
          ],
        }),
        invalid,
      );
      expect(
        () => ComicSummary.fromJson('x', {...data, 'rating': rating}),
        invalid,
      );
    }
    for (final field in ['subtitle', 'footer']) {
      expect(
        () => validateSourceResult('getComic', {...data, field: 4}),
        invalid,
      );
      expect(() => ComicSummary.fromJson('x', {...data, field: 4}), invalid);
    }
    expect(
      () =>
          validateSourceResult('getComic', {...data, 'readingMode': 'webtoon'}),
      invalid,
    );
    expect(
      () => validateSourceResult('getComic', {
        ...data,
        'tags': [
          {
            'kind': 'tag',
            'name': 'n',
            'translation': {'namespace': '', 'name': 'n'},
          },
        ],
      }),
      invalid,
    );
  });

  test('Gallery-only source requires no fabricated chapters; default and per-comic modes survive calls', () async {
    final runtime = UiSourceRuntime();
    final methods = List<String>.from(runtime.description['methods'] as List)
      ..remove('getChapters')
      ..remove('getChapter')
      ..add('getGallery');
    runtime.declaration.addAll({
      'methods': methods,
      'readingMode': 'gallery',
      'tagSystem': 'ehtag',
    });
    validateSourceDescription(runtime.description);
    expect(
      () => validateSourceDescription({
        ...runtime.description,
        'readingMode': 'chapters',
      }),
      invalid,
    );
    expect(
      () => validateSourceDescription({
        ...runtime.description,
        'tagSystem': 'other',
      }),
      invalid,
    );
    runtime.handlers['getGallery'] = (_) => {
      'title': 'Gallery',
      'pages': [
        {'id': 'p1'},
      ],
    };
    final h = await UiSourceHarness.create(runtime: runtime);
    addTearDown(h.close);
    final plugin = await h.sources.load('example.demo');
    final page = await plugin.call('search', {'query': 'x', 'page': 1}) as Map;
    expect((page['items'] as List).single['readingMode'], 'gallery');
    final comics = ComicsService(sources: h.sources);
    expect(
      (await comics.detailsByIdentity(const ComicIdentity('example.demo', '1')))
          .readingMode,
      'gallery',
    );
    await plugin.call('getGallery', {'comicId': '1'});
    runtime.handlers['getGallery'] = (_) => {
      'title': 'Gallery',
      'pages': [
        {'id': 'p1'},
        {'id': 'p1'},
      ],
    };
    await expectLater(plugin.call('getGallery', {'comicId': '1'}), invalid);
    runtime.handlers['getComic'] = (_) => {
      'id': '1',
      'title': 'One',
      'readingMode': 'chapters',
    };
    await expectLater(
      comics.detailsByIdentity(const ComicIdentity('example.demo', '1')),
      invalid,
    );
    methods.addAll(['getChapters', 'getChapter']);
    expect(
      (await comics.detailsByIdentity(const ComicIdentity('example.demo', '1')))
          .readingMode,
      'chapters',
    );
  });

  test('Thumbnails and image failure feedback validate URLs, crops, IDs and JSON retry context', () async {
    final image = {
      'url': 'https://example.org/sprite.jpg',
      'headers': {'Referer': 'https://example.org/'},
      'crop': {'x': 0, 'y': 4, 'width': 20, 'height': 30},
    };
    final item = {
      'id': 'stable-1',
      'pageIndex': 0,
      'chapterId': 'chapter',
      'image': image,
    };
    validateSourceResult('getThumbnails', {
      'items': [item],
      'nextCursor': null,
    });
    for (final bad in [
      {...item, 'pageIndex': -1},
      {...item, 'pageIndex': 1.5},
      {
        ...item,
        'image': {...image, 'url': 'file:///bad'},
      },
      {
        ...item,
        'image': {
          ...image,
          'headers': {'a': 3},
        },
      },
      for (final crop in [
        {'x': -1, 'y': 0, 'width': 1, 'height': 1},
        {'x': 0, 'y': 0, 'width': 0, 'height': 1},
        {'x': 0.5, 'y': 0, 'width': 1, 'height': 1},
      ])
        {
          ...item,
          'image': {...image, 'crop': crop},
        },
    ]) {
      expect(
        () => validateSourceResult('getThumbnails', {
          'items': [bad],
          'nextCursor': null,
        }),
        invalid,
      );
    }
    expect(
      () => validateSourceResult('getThumbnails', {
        'items': [item, item],
        'nextCursor': null,
      }),
      invalid,
    );
    expect(
      () => validateSourceResult('getThumbnails', {
        'items': [item],
      }),
      invalid,
    );
    validateSourceResult('onImageError', null);
    final request = {
      'url': 'https://example.org/new.jpg',
      'retryContext': {
        'nl': 'opaque',
        'values': [true, null, 1],
      },
    };
    validateSourceResult('onImageError', request);
    validateSourceResult('resolveImage', request);
    for (final context in [
      double.infinity,
      Object(),
      {1: 'value'},
    ]) {
      expect(
        () => validateSourceResult('onImageError', {
          ...request,
          'retryContext': context,
        }),
        invalid,
      );
    }
    final runtime = UiSourceRuntime();
    runtime.declaration['methods'] = [
      ...runtime.description['methods'] as List,
      'getThumbnails',
      'onImageError',
    ];
    final h = await UiSourceHarness.create(runtime: runtime);
    addTearDown(h.close);
    final plugin = await h.sources.load('example.demo');
    expect(plugin.supports('getThumbnails'), isTrue);
    runtime.handlers['onImageError'] = (args) {
      expect(args['attempt'], 1);
      return request;
    };
    expect(
      await plugin.call('onImageError', {
        'comicId': '1',
        'pageIndex': 0,
        'page': {'id': 'p'},
        'request': request,
        'error': {'code': 'requestFailed', 'message': 'HTTP 500'},
        'attempt': 1,
      }),
      request,
    );
  });

  test('Network cursor traversal is explicit, bounded, cancellation safe, and local copy preserves metadata atomically', () async {
    final runtime = UiSourceRuntime();
    runtime.declaration['pagination'] = {'getFavoriteComics': 'cursor'};
    final calls = <Map<String, Object?>>[];
    runtime.handlers['getFavoriteComics'] = (args) {
      calls.add(args);
      return {
        'items': [
          {
            'id': args['cursor'] == null ? '1' : '2',
            'title': 'Comic',
            'subtitle': 'Sub',
            'footer': '174 likes',
            'badge': {'text': 'English', 'tagGroup': 'language'},
            'rating': {'value': 1, 'max': 2},
            'readingMode': 'chapters',
          },
        ],
        'nextCursor': args['cursor'] == null ? 'opaque' : null,
      };
    };
    final h = await UiSourceHarness.create(runtime: runtime);
    addTearDown(h.close);
    final favorites = NetworkFavorites(await h.sources.load('example.demo'));
    await expectLater(favorites.page('a', 10), invalid);
    expect(calls, isEmpty);
    final first = await favorites.page('a', 1);
    expect(first.totalPages, isNull);
    expect(calls, hasLength(1));
    calls.clear();
    final all = await favorites.allComics('a');
    expect(calls.map((a) => a['cursor']), [null, 'opaque']);
    expect(calls.every((a) => !a.containsKey('page')), isTrue);
    final local = Favorites(FavoritesRepository(h.database));
    final folder = await local.copyToLocal(
      all.map((v) => v.item).toList(),
      name: 'Copied',
    );
    final snapshot = await local.load();
    expect(snapshot.inList(folder), hasLength(2));
    final saved = snapshot.summary(snapshot.inList(folder).first);
    expect(saved.subtitle, 'Sub');
    expect(saved.footer, '174 likes');
    expect(saved.badge!.text, 'English');
    expect(saved.badge!.tagGroup, 'language');
    expect(saved.rating!.max, 2);
    final before = snapshot.lists.length;
    var cancelled = false;
    runtime.handlers['getFavoriteComics'] = (_) {
      cancelled = true;
      return {'items': [], 'nextCursor': 'next'};
    };
    await expectLater(
      favorites.allComics('a', cancelled: () => cancelled),
      invalid,
    );
    expect((await local.load()).lists, hasLength(before));
    runtime.handlers['getFavoriteComics'] = (_) => {
      'items': [],
      'nextCursor': 'same',
    };
    await expectLater(favorites.allComics('a'), invalid);
    runtime.handlers['getFavoriteComics'] = (args) => {
      'items': [
        {'id': 'same', 'title': 'Same'},
      ],
      'nextCursor': args['cursor'] == null ? 'new' : null,
    };
    await expectLater(favorites.allComics('a'), invalid);
    runtime.handlers['getFavoriteComics'] = (args) => {
      'items': [],
      'nextCursor': args['cursor'] == null
          ? 'a'
          : args['cursor'] == 'a'
          ? 'b'
          : 'a',
    };
    await expectLater(favorites.allComics('a'), invalid);
  });
}
