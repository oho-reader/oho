import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/services/explore/explore.dart';
import 'package:oho/services/source/catalog.dart';
import 'package:oho/models/sources/api.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'source_secrets.dart';

class ExploreFixture {
  late Directory directory;
  late AppDatabase database;
  late SourceService sources;
  late ExploreService explore;
  final columns = <String, List<String>>{};
  final settings = <Map<String, Object?>>[];
  final listFilters = <Map<String, Object?>>[];
  final searchFilters = <String, List<Map<String, Object?>>>{};
  final categories = <String, List<Map<String, Object?>>>{};
  final categoryCalls = <String>[];
  FutureOr<Object?> Function(String source)? onCategories;
  final calls = <({String source, Map<String, Object?> args})>[];
  FutureOr<Object?> Function(String source, Map<String, Object?> args)? onList;
  final searchCalls = <({String source, Map<String, Object?> args})>[];
  final nonSearchable = <String>{};
  FutureOr<Object?> Function(String source, Map<String, Object?> args)?
  onSearch;
  FutureOr<Object?> Function(String method, Map<String, Object?> args)?
  onContent;
  Map<String, Object?> Function(String url)? resolveCover;
  Object? transformContext;
  SourceHostCall? host;
  int itemCount = 20;

  Future<void> initialize() async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.withData({});
    directory = await Directory.systemTemp.createTemp('oho_explore_');
    database = AppDatabase.withExecutor(NativeDatabase.memory());
    sources = SourceService(
      SourcesModel(SourcesRepository(database), secrets: MemorySourceSecrets()),
      directory,
      runtimeFactory: (script, host) async {
        this.host = host;
        return _Runtime(this, SourceManifest.parse(script).id);
      },
    );
    await sources.initialize();
    await install('alpha', ['latest', 'popular']);
    await install('beta', ['latest']);
    explore = ExploreService(
      sources,
      await ExploreCatalogModel.load(sources.model),
    );
    await explore.saved;
  }

  Future<void> install(
    String id,
    List<String> entries, {
    bool replace = false,
  }) async {
    columns[id] = entries;
    final script =
        '/* @oho-source\n${jsonEncode({'id': id, 'name': id, 'version': '1.0.0', 'apiVersion': 1})}\n*/';
    await sources.install(
      await SourceImport.read('fixture.js', Stream.value(utf8.encode(script))),
      replace: replace,
    );
  }

  Object page(String source, Map<String, Object?> args) => {
    'items': [
      for (var i = 0; i < itemCount; i++)
        {
          'id': '${args['page'] == 1 ? 'first' : 'second'}-$i',
          'title':
              '$source ${(args['target'] as Map)['kind']} ${args['page'] == 1 ? 'first' : 'second'} $i',
          'description': 'Details must stay hidden',
          'tags': [
            {'kind': 'author', 'name': 'Author $i'},
            {'kind': 'genre', 'name': 'Adventure'},
          ],
        },
    ],
    'totalPages': 2,
  };

  Future<void> close() async {
    await explore.saved;
    explore.dispose();
    await sources.close();
    await database.close();
    await directory.delete(recursive: true);
  }
}

class _Runtime implements SourceRuntime {
  _Runtime(this.fixture, this.id) : entries = [...fixture.columns[id]!];
  final ExploreFixture fixture;
  final String id;
  final List<String> entries;

  @override
  Map<String, Object?> get description => {
    'listFilters': fixture.listFilters,
    'methods': [
      'getComic',
      'getChapters',
      'getChapter',
      'resolveImage',
      'getList',
      if (fixture.categories.containsKey(id)) 'getCategories',
      if (!fixture.nonSearchable.contains(id)) 'search',
      'resolveCover',
      'transformImage',
    ],
    'settings': fixture.settings,
    'searchFilters': fixture.searchFilters[id] ?? [],
    'explore': [
      for (final entry in entries)
        {
          'id': entry,
          'title': entry,
          'target': {'kind': entry},
          if (fixture.listFilters.isEmpty)
            'filters': [
              {
                'key': 'sort',
                'label': 'Sort',
                'type': 'dropdown',
                'default': 'new',
                'options': [
                  {'value': 'new', 'label': 'New'},
                ],
              },
            ],
        },
    ],
  };

  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async {
    if (method == 'getCategories') {
      fixture.categoryCalls.add(id);
      return fixture.onCategories == null
          ? fixture.categories[id]!
          : await fixture.onCategories!(id);
    }
    if (method == 'getList') {
      fixture.calls.add((source: id, args: args));
      return fixture.onList == null
          ? fixture.page(id, args)
          : await fixture.onList!(id, args);
    }
    if (method == 'search') {
      fixture.searchCalls.add((source: id, args: args));
      return fixture.onSearch == null
          ? fixture.page(id, {
              ...args,
              'target': {'kind': args['query']},
            })
          : await fixture.onSearch!(id, args);
    }
    if (method == 'resolveCover') {
      final url = args['url'] as String;
      return fixture.resolveCover?.call(url) ?? {'url': url};
    }
    if (method == 'transformImage') {
      fixture.transformContext = args['context'];
      return Uint8List.fromList([9, ...(args['bytes'] as Uint8List)]);
    }
    if (fixture.onContent != null) return fixture.onContent!(method, args);
    if (method == 'getComic') {
      return {
        'id': args['comicId'],
        'title': 'Comic details',
        'description': 'Full description',
      };
    }
    if (method == 'getChapters') {
      return {
        'items': [
          {'id': 'main', 'title': 'Chapter 1', 'order': 1},
        ],
        'nextCursor': null,
      };
    }
    throw UnimplementedError(method);
  }

  @override
  Future<void> close() async {}
}
