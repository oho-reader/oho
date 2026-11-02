import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:oho/services/source/image.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/services/favorites/network_favorites.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/models/sources/api.dart';

import '../../support/source_fixture.dart';
import '../../support/source_secrets.dart';

class FakeRuntime implements SourceRuntime {
  String membership = 'single';
  late SourceHostCall host;
  final handlers = <String, FutureOr<Object?> Function(Map<String, Object?>)>{};
  final methods = <String>{
    'getComic',
    'getChapters',
    'getChapter',
    'resolveImage',
    'getHome',
    'getListFilters',
    'getList',
    'getComments',
    'resolveInput',
    'getFavoriteFolders',
    'getFavoriteComics',
    'getFavoriteStates',
    'setFavorite',
  };
  @override
  Map<String, Object?> get description => {
    'methods': methods.toList(),
    'settings': [],
    'explore': [],
    'favorites': {'folders': true, 'membership': membership},
    'listFilters': [filter('static')],
  };
  static Map<String, Object?> filter(String key) => {
    'key': key,
    'type': 'dropdown',
    'label': key,
    'default': 'a',
    'options': [
      {'value': 'a', 'label': 'A'},
    ],
  };
  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async =>
      handlers[method]!(args);
  @override
  Future<void> close() async {}
}

void main() {
  late Directory directory;
  late AppDatabase db;
  late SourceService sources;
  late FakeRuntime runtime;
  late SourcePlugin plugin;
  FakeRuntime? otherRuntime;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oho_contract_');
    db = AppDatabase.withExecutor(NativeDatabase.memory());
    runtime = FakeRuntime();
    sources = SourceService(
      SourcesModel(SourcesRepository(db), secrets: MemorySourceSecrets()),
      directory,
      runtimeFactory: (script, host) async {
        final value = script.contains('example.other')
            ? otherRuntime!
            : runtime;
        value.host = host;
        return value;
      },
      composeImage: SourceImageHost().call,
    );
    await sources.initialize();
    await sources.install(
      await SourceImport.read(
        'demo.js',
        Stream.value(utf8.encode(sourceFixture)),
      ),
    );
    plugin = await sources.load('example.demo');
  });
  tearDown(() async {
    await sources.close();
    await db.close();
    await directory.delete(recursive: true);
  });

  test(
    'State lookup splits 200 IDs into bounded hook waves and stops on failure',
    () async {
      final batches = <List<String>>[];
      runtime.handlers['getFavoriteStates'] = (args) {
        final ids = List<String>.from(args['comicIds'] as List);
        batches.add(ids);
        return [
          for (final id in ids)
            {'comicId': id, 'isFavorited': true, 'folderIds': null},
        ];
      };
      final ids = List.generate(200, (i) => '$i');
      final favorites = NetworkFavorites(plugin);
      expect((await favorites.states(ids)).map((s) => s.comicId), ids);
      expect(batches, hasLength(50));
      expect(batches.every((b) => b.length == 4), isTrue);
      batches.clear();
      runtime.handlers['getFavoriteStates'] = (args) {
        batches.add(List<String>.from(args['comicIds'] as List));
        throw const SourceException('networkError', 'failed');
      };
      await expectLater(favorites.states(ids), throwsA(isA<SourceException>()));
      expect(batches, hasLength(1));
    },
  );

  test(
    'Display-only metadata tags survive validation and detail merging',
    () async {
      final comics = ComicsService(sources: sources);
      runtime.handlers['getComic'] = (_) => {
        'id': '1',
        'title': 'One',
        'tags': [
          {'kind': 'info', 'group': '浏览', 'name': '1.2万'},
          {'kind': 'info', 'group': '点赞', 'name': '1,234'},
        ],
      };
      final details = await comics.details(
        const ComicSummary(sourceId: 'example.demo', id: '1', title: 'One'),
      );
      expect(details.summary.tags.map((tag) => tag.name), ['1.2万', '1,234']);
      expect(
        details.summary.tags.every((tag) => tag.searchQuery == null),
        isTrue,
      );
      for (final invalid in [-1, 1.5, true, '', '  ']) {
        expect(
          () => validateSourceResult('getComic', {
            'id': '1',
            'title': 'One',
            'tags': [
              {'kind': 'info', 'group': '浏览', 'name': invalid},
            ],
          }),
          throwsA(isA<SourceException>()),
        );
      }
    },
  );

  test('Target-dependent filters, home sections and validation', () async {
    runtime.handlers['getListFilters'] = (args) => [
      FakeRuntime.filter((args['target'] as Map)['id'] as String),
    ];
    expect((await plugin.listFilters({'id': 'week'})).single.key, 'week');
    expect((await plugin.listFilters({'id': 'month'})).single.key, 'month');
    final groups = await plugin.listFilters({'id': 'week'});
    expect(sourceFilterValues(groups, {'week': 'removed', 'month': 'a'}), {
      'week': 'a',
    });
    runtime.handlers['getListFilters'] = (_) => [
      {
        'key': 'week',
        'type': 'dropdown',
        'label': 'Updated period',
        'default': 'b',
        'options': [
          {'value': 'b', 'label': 'New period'},
        ],
      },
    ];
    final updated = await plugin.listFilters({'id': 'week'});
    expect(sourceFilterValues(updated, {'week': 'a'}), {'week': 'b'});
    runtime.methods.remove('getListFilters');
    expect((await plugin.listFilters({})).single.key, 'static');
    runtime.handlers['getHome'] = (_) => {
      'sections': [
        {
          'id': 'hot',
          'title': 'Hot',
          'comics': [
            {'id': '1', 'title': 'One'},
          ],
          'more': {'category': 'hot'},
        },
        {'id': 'new', 'title': 'New', 'comics': []},
      ],
    };
    expect(
      (await plugin.call('getHome', {'target': {}}) as Map)['sections'],
      hasLength(2),
    );
    runtime.handlers['getHome'] = (_) => {
      'sections': [
        {'id': 'hot', 'title': 'Hot', 'comics': [], 'more': 'bad'},
      ],
    };
    await expectLater(plugin.call('getHome'), throwsA(isA<SourceException>()));
    runtime.methods.add('getListFilters');
    runtime.handlers['getListFilters'] = (_) => [
      {'key': 'x', 'label': 'X', 'type': 'switch'},
    ];
    await expectLater(plugin.listFilters({}), throwsA(isA<SourceException>()));
  });

  test(
    'Details merge metadata, read-only comments and selected-source input',
    () async {
      final comics = ComicsService(sources: sources);
      const summary = ComicSummary(
        sourceId: 'example.demo',
        id: '1',
        title: 'One',
      );
      runtime.handlers['getComic'] = (_) => {
        'id': '1',
        'title': 'One',
        'tags': [
          {'kind': 'info', 'group': '更新', 'name': '2026-01-01'},
          {'kind': 'info', 'group': '浏览', 'name': '0'},
          {'kind': 'info', 'group': '点赞', 'name': '12'},
        ],
        'related': [
          {'id': '2', 'title': 'Two'},
        ],
      };
      final details = await comics.details(summary);
      expect(details.summary.tagGroups['点赞']!.single.name, '12');
      expect(details.related.single.id, '2');
      runtime.handlers['getComic'] = (_) => {
        'id': '1',
        'title': 'One',
        'related': null,
      };
      final next = await comics.details(summary, previousDetails: details);
      expect(next.summary.tags.map((tag) => tag.name), [
        '2026-01-01',
        '0',
        '12',
      ]);
      expect(next.related, isEmpty);
      runtime.handlers['getComments'] = (args) => {
        'items': [
          {
            'id': '${args['page']}',
            'author': 'Reader',
            'content': '<b>plain text</b>',
            'createdAt': '2026-01-01T01:00:00+01:00',
          },
        ],
        'totalPages': 3,
      };
      expect((await comics.comments(summary.identity, 2)).items.single.id, '2');
      await expectLater(
        comics.comments(summary.identity, 0),
        throwsA(isA<SourceException>()),
      );
      runtime.handlers['resolveInput'] = (args) =>
          args['input'] == 'jm123' ? {'comicId': '123'} : null;
      expect((await comics.resolveInput('example.demo', 'jm123'))!.id, '123');
      expect(await comics.resolveInput('example.demo', '123'), isNull);
      final selectedInputs = <String>[];
      runtime.handlers['resolveInput'] = (args) {
        selectedInputs.add(args['input'] as String);
        return {'comicId': 'selected-source-id'};
      };
      expect(
        (await comics.resolveInput('example.demo', '123'))!.source,
        'example.demo',
      );
      expect(selectedInputs, ['123']);
      runtime.handlers['getComments'] = (_) => {
        'items': [
          {'id': '1', 'author': 'A', 'content': 'B', 'createdAt': 'yesterday'},
        ],
        'totalPages': 1,
      };
      await expectLater(
        comics.comments(summary.identity, 1),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test('Input parsing consults only the current selected source, not another numeric source', () async {
    runtime.handlers['resolveInput'] = (args) => {
      'comicId': 'selected-${args['input']}',
    };
    final second = otherRuntime = FakeRuntime();
    var otherCalls = 0;
    second.handlers['resolveInput'] = (_) {
      otherCalls++;
      return {'comicId': 'other'};
    };
    await sources.install(
      await SourceImport.read(
        'second.js',
        Stream.value(
          utf8.encode(
            sourceFixture.replaceAll('example.demo', 'example.other'),
          ),
        ),
      ),
    );
    final comics = ComicsService(sources: sources);
    final identity = await comics.resolveInput('example.demo', '123');
    expect(identity!.source, 'example.demo');
    expect(identity.id, 'selected-123');
    runtime.handlers['getComic'] = (args) => {
      'id': args['comicId'],
      'title': 'Direct detail',
    };
    expect(
      (await comics.detailsByIdentity(identity)).summary.title,
      'Direct detail',
    );
    expect(otherCalls, 0);
  });

  test(
    'Favorite states preserve independent unknowns without folder traversal',
    () async {
      final favorites = NetworkFavorites(plugin);
      runtime.handlers['getFavoriteStates'] = (args) => [
        {'comicId': '1', 'isFavorited': true, 'folderIds': null},
        {'comicId': '2', 'isFavorited': false, 'folderIds': []},
        {'comicId': '3', 'isFavorited': null, 'folderIds': null},
      ];
      final states = await favorites.states(['1', '2', '3', '4']);
      expect(states.map((s) => s.isFavorited), [true, false, null, null]);
      expect(states.first.folderIds, isNull);
      expect(states[1].folderIds, isEmpty);
      expect(states[2].isFavorited, isNull);
      expect(states[2].folderIds, isNull);
      expect(states[3].isFavorited, isNull);
      expect(states[3].folderIds, isNull);
      runtime.handlers['getFavoriteStates'] = (_) => [
        {
          'comicId': '1',
          'isFavorited': false,
          'folderIds': ['0'],
        },
      ];
      await expectLater(
        favorites.states(['1']),
        throwsA(isA<SourceException>()),
      );
      runtime.handlers['getFavoriteStates'] = (_) => [
        {'comicId': 'unrequested', 'isFavorited': true},
      ];
      await expectLater(
        favorites.states(['1']),
        throwsA(isA<SourceException>()),
      );
      runtime.handlers['getFavoriteStates'] = (_) => [
        {
          'comicId': '1',
          'isFavorited': true,
          'folderIds': ['a', 'b'],
        },
      ];
      await expectLater(
        favorites.states(['1']),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test(
    'Multiple-folder hooks remain unchanged and missing states stay unknown',
    () async {
      runtime.membership = 'multiple';
      runtime.methods
        ..remove('getFavoriteStates')
        ..remove('setFavorite')
        ..addAll(['addFavorite', 'removeFavorite']);
      final mutations = <Map<String, Object?>>[];
      runtime.handlers['getFavoriteFolders'] = (_) => [
        {
          'id': 'a',
          'name': 'A',
          'capabilities': ['add', 'remove'],
        },
        {
          'id': 'b',
          'name': 'B',
          'capabilities': ['add', 'remove'],
        },
      ];
      runtime.handlers['addFavorite'] = (args) {
        mutations.add(args);
        return null;
      };
      runtime.handlers['removeFavorite'] = (args) {
        mutations.add(args);
        return null;
      };
      final favorites = NetworkFavorites(plugin);
      expect(favorites.singleMembership, isFalse);
      final folders = await favorites.folders();
      await favorites.add(folders[0], ['1']);
      await favorites.add(folders[1], ['1']);
      await favorites.remove(folders[0], ['1']);
      expect(mutations.map((args) => args['folderId']), ['a', 'b', 'a']);
      final state = (await favorites.states(['1'])).single;
      expect(state.isFavorited, isNull);
      expect(state.folderIds, isNull);
    },
  );

  test(
    'Catalog connects image host methods through a fake transform hook',
    () async {
      runtime.methods.add('transformImage');
      runtime.handlers['transformImage'] = (args) async {
        final info =
            await runtime.host('image.info', {'bytes': args['bytes']}) as Map;
        return runtime.host('image.compose', {
          'bytes': args['bytes'],
          ...info,
          'format': 'png',
          'pieces': [
            {'sx': 0, 'sy': 0, ...info, 'dx': 0, 'dy': 0},
          ],
        });
      };
      final result = await plugin.call('transformImage', {
        'bytes': img.encodePng(img.Image(width: 2, height: 3)),
        'context': {},
      });
      expect(img.decodePng(result as Uint8List)!.height, 3);
    },
  );

  test('Single-membership writes serialize across wrappers and never retry uncertain results', () async {
    final first = NetworkFavorites(plugin);
    final second = NetworkFavorites(plugin);
    final gate = Completer<void>();
    final calls = <Map<String, Object?>>[];
    runtime.handlers['setFavorite'] = (args) async {
      calls.add(args);
      if (calls.length == 1) {
        await gate.future;
        throw const SourceException('outcomeUnknown', 'Move result unknown');
      }
      return null;
    };
    final folder = NetworkFavoriteFolder({
      'id': '0',
      'name': 'Real writable folder',
      'capabilities': ['add'],
    });
    final a = first.set('1', folder: folder);
    final caught = expectLater(a, throwsA(isA<SourceException>()));
    final b = second.set('1');
    await Future<void>.delayed(Duration.zero);
    expect(calls, hasLength(1));
    gate.complete();
    await caught;
    await b;
    expect(calls, [
      {'comicId': '1', 'folderId': '0'},
      {'comicId': '1', 'folderId': null},
    ]);
    final readOnly = NetworkFavoriteFolder({
      'id': '0',
      'name': 'All',
      'capabilities': [],
    });
    await expectLater(
      first.set('1', folder: readOnly),
      throwsA(isA<SourceException>()),
    );
    expect(calls, hasLength(2));
  });
}
