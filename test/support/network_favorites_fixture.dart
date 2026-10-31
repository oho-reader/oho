import 'dart:math';

import 'package:oho/models/sources/api.dart';

const networkFavoriteScript = '''
/* @oho-source
{"id":"network.fake","name":"Network fake","version":"1","apiVersion":1}
*/
''';

/// In-memory website behind the SourceRuntime seam, never a JavaScript engine.
class NetworkFavoritesFixture {
  bool failFolders = false;
  String? failAddFolder;
  bool failSecondPage = false;
  bool duplicatePage = false;
  bool allowOrdering = false;
  final calls = <({String method, Map<String, Object?> args})>[];
  final folders = <Map<String, Object?>>[
    {
      'id': 'remote',
      'name': 'Remote folder',
      'capabilities': ['rename', 'delete', 'add', 'remove'],
    },
    {'id': 'readonly', 'name': 'Read only', 'capabilities': <String>[]},
  ];
  final comics = <String, List<Map<String, Object?>>>{
    'remote': [
      for (var i = 1; i <= 3; i++)
        {
          'id': '$i',
          'title': 'Remote $i',
          'addedAt': '2026-10-30T00:00:00Z',
          'tags': [
            {'kind': 'genre', 'name': 'Tag $i'},
          ],
        },
    ],
    'readonly': [],
  };
  Future<SourceRuntime> start(String script, SourceHostCall host) async =>
      _Runtime(this);
}

class _Runtime implements SourceRuntime {
  _Runtime(this.fixture);
  final NetworkFavoritesFixture fixture;
  @override
  Map<String, Object?> get description => {
    'methods': [
      'getComic',
      'getChapters',
      'getChapter',
      'resolveImage',
      'getFavoriteFolders',
      'getFavoriteComics',
      'createFavoriteFolder',
      'renameFavoriteFolder',
      'deleteFavoriteFolder',
      'addFavorite',
      'removeFavorite',
      if (fixture.allowOrdering) ...[
        'reorderFavoriteFolders',
        'reorderFavoriteComics',
      ],
    ],
    'favorites': {'create': true, 'reorderFolders': fixture.allowOrdering},
    'settings': <Object?>[],
    'explore': <Object?>[],
  };
  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async {
    fixture.calls.add((method: method, args: {...args}));
    switch (method) {
      case 'getFavoriteFolders':
        if (fixture.failFolders) {
          throw const SourceException('requestFailed', 'Folders failed');
        }
        return [
          for (final folder in fixture.folders)
            {
              ...folder,
              'count': fixture.comics[folder['id']]!.length,
              if (fixture.allowOrdering)
                'capabilities': [...folder['capabilities'] as List, 'reorder'],
            },
        ];
      case 'getFavoriteComics':
        final page = args['page'] as int;
        if (fixture.failSecondPage && page == 2) {
          throw const SourceException('requestFailed', 'Page two failed');
        }
        final all = fixture.comics[args['folderId']]!;
        final start = fixture.duplicatePage ? 0 : (page - 1) * 2;
        return {
          'items': all.skip(start).take(2).toList(),
          'totalPages': max(1, (all.length / 2).ceil()),
        };
      case 'getComic':
        return fixture.comics.values
            .expand((v) => v)
            .firstWhere((c) => c['id'] == args['comicId']);
      case 'createFavoriteFolder':
        final id = 'new-${fixture.folders.length}';
        fixture.folders.add({
          'id': id,
          'name': args['name'],
          'capabilities': ['rename', 'delete', 'add', 'remove'],
        });
        fixture.comics[id] = [];
        return {'id': id};
      case 'renameFavoriteFolder':
        fixture.folders.firstWhere((f) => f['id'] == args['folderId'])['name'] =
            args['name'];
        return null;
      case 'deleteFavoriteFolder':
        fixture.folders.removeWhere((f) => f['id'] == args['folderId']);
        fixture.comics.remove(args['folderId']);
        return null;
      case 'addFavorite':
        if (fixture.failAddFolder == args['folderId']) {
          throw const SourceException('requestFailed', 'Add failed');
        }
        final list = fixture.comics[args['folderId']]!;
        for (final id in args['comicIds'] as List) {
          if (!list.any((c) => c['id'] == id)) {
            list.add({'id': id, 'title': 'Remote $id'});
          }
        }
        return null;
      case 'removeFavorite':
        fixture.comics[args['folderId']]!.removeWhere(
          (c) => (args['comicIds'] as List).contains(c['id']),
        );
        return null;
      case 'reorderFavoriteFolders':
        final ids = args['folderIds'] as List;
        fixture.folders.sort(
          (a, b) => ids.indexOf(a['id']).compareTo(ids.indexOf(b['id'])),
        );
        return null;
      case 'reorderFavoriteComics':
        final ids = args['comicIds'] as List;
        fixture.comics[args['folderId']]!.sort(
          (a, b) => ids.indexOf(a['id']).compareTo(ids.indexOf(b['id'])),
        );
        return null;
      default:
        throw SourceException('unsupported', method);
    }
  }

  @override
  Future<void> close() async {}
}
