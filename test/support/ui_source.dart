import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:oho/database/database.dart';
import 'package:oho/database/repositories/preferences.dart';
import 'package:oho/database/repositories/sources.dart';
import 'package:oho/models/sources/api.dart';
import 'package:oho/services/source/catalog.dart';

import 'source_secrets.dart';

class UiSourceRuntime implements SourceRuntime {
  UiSourceRuntime({this.home = true});
  final bool home;
  final declaration = <String, Object?>{};
  bool single = true;
  final handlers = <String, FutureOr<Object?> Function(Map<String, Object?>)>{};
  final calls = <(String, Map<String, Object?>)>[];
  String period = '1';
  static Map<String, Object?> comic(String id) => {'id': id, 'title': '漫画$id'};
  @override
  Map<String, Object?> get description => {
    'methods': [
      'getComic',
      'getChapters',
      'getChapter',
      'resolveImage',
      'search',
      'getList',
      'getListFilters',
      if (home) 'getHome',
      'resolveInput',
      'getComments',
      'getFavoriteFolders',
      'getFavoriteComics',
      'getFavoriteStates',
      'setFavorite',
      'addFavorite',
      'removeFavorite',
    ],
    'settings': [],
    'explore': [
      {
        'id': 'main',
        'title': '推荐',
        'target': {'kind': 'main'},
      },
    ],
    'favorites': {
      'folders': true,
      'membership': single ? 'single' : 'multiple',
    },
    ...declaration,
  };
  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async {
    calls.add((method, Map.of(args)));
    final handler = handlers[method];
    if (handler != null) return handler(args);
    switch (method) {
      case 'getHome':
        return {
          'sections': [
            {
              'id': 'a',
              'title': '动态推荐',
              'comics': [comic('推荐')],
              'more': {'kind': 'weekly'},
            },
            {
              'id': 'b',
              'title': '最近更新',
              'comics': [comic('更新')],
            },
          ],
        };
      case 'getListFilters':
        return [
          {
            'key': 'period',
            'type': 'dropdown',
            'label': '期数',
            'default': period,
            'options': [
              {'value': period, 'label': '第$period期'},
              {'value': 'next', 'label': '下一期'},
            ],
          },
          {
            'key': 'type',
            'type': 'dropdown',
            'label': '类型',
            'default': 'all',
            'options': [
              {'value': 'all', 'label': '全部类型'},
              {'value': 'korea', 'label': '韩漫'},
            ],
          },
        ];
      case 'getList':
        return {
          'items': [comic('列表${args['page']}')],
          'totalPages': 3,
        };
      case 'getComic':
        return {
          ...comic(args['comicId'] as String),
          'tags': [
            {'kind': 'info', 'group': '更新', 'name': '2026-10-31'},
            {'kind': 'info', 'group': '浏览', 'name': '20'},
            {'kind': 'info', 'group': '点赞', 'name': '3'},
          ],
          'related': [comic('推荐详情')],
        };
      case 'getChapters':
        return {'items': [], 'nextCursor': null};
      case 'getComments':
        return {
          'items': [
            {
              'id': 'c${args['page']}',
              'author': '读者',
              'content': '<b>评论${args['page']}</b>',
              'timeText': '昨天 12:30',
            },
          ],
          'totalPages': 3,
        };
      case 'resolveInput':
        return null;
      case 'search':
        return {
          'items': [comic('搜索${args['query']}')],
          'totalPages': 2,
        };
      case 'getFavoriteFolders':
        return [
          {
            'id': '0',
            'name': '全部收藏',
            'capabilities': ['remove'],
          },
          {
            'id': 'a',
            'name': '目标文件夹',
            'capabilities': ['add', 'remove'],
          },
        ];
      case 'getFavoriteStates':
        return [
          for (final id in args['comicIds'] as List)
            {'comicId': id, 'isFavorited': true, 'folderIds': null},
        ];
      case 'getFavoriteComics':
        return {
          'items': [comic('1')],
          'totalPages': 1,
        };
      case 'setFavorite' || 'addFavorite' || 'removeFavorite':
        return null;
      default:
        throw SourceException('unsupported', method);
    }
  }

  @override
  Future<void> close() async {}
}

class UiSourceHarness {
  UiSourceHarness._(this.database, this.directory, this.sources, this.runtime);
  final AppDatabase database;
  final Directory directory;
  final SourceService sources;
  final UiSourceRuntime runtime;
  final preferences = PreferencesRepository();
  static Future<UiSourceHarness> create({
    bool home = true,
    UiSourceRuntime? runtime,
  }) async {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    final directory = await Directory.systemTemp.createTemp('oho_ui_');
    final database = AppDatabase.withExecutor(NativeDatabase.memory());
    runtime ??= UiSourceRuntime(home: home);
    final service = SourceService(
      SourcesModel(SourcesRepository(database), secrets: MemorySourceSecrets()),
      directory,
      runtimeFactory: (_, _) async => runtime!,
    );
    await service.initialize();
    await install(service, 'example.demo');
    return UiSourceHarness._(database, directory, service, runtime);
  }

  static Future<void> install(SourceService sources, String id) async {
    final script =
        '/* @oho-source\n${jsonEncode({'id': id, 'name': id, 'version': '1', 'apiVersion': 1})}\n*/';
    await sources.install(
      await SourceImport.read('test.js', Stream.value(utf8.encode(script))),
    );
  }

  Future<void> close() async {
    await sources.close();
    await database.close();
    await directory.delete(recursive: true);
  }
}
