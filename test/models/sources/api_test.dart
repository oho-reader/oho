import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/sources/api.dart';

void main() {
  test('Network favorites require explicit read and mutation capabilities', () {
    const required = ['getComic', 'getChapters', 'getChapter', 'resolveImage'];
    final valid = <String, Object?>{
      'methods': [...required, 'getFavoriteFolders', 'getFavoriteComics'],
      'settings': [],
      'explore': [],
      'favorites': {'folders': true},
    };
    expect(() => validateSourceDescription(valid), returnsNormally);
    expect(
      () => validateSourceDescription({
        ...valid,
        'favorites': {'folders': false},
      }),
      returnsNormally,
    );
    for (final invalid in [
      {...valid, 'methods': required},
      {...valid, 'favorites': {}},
      {
        ...valid,
        'favorites': {'folders': 'yes'},
      },
      {
        ...valid,
        'favorites': {'folders': false, 'create': true},
      },
      {
        ...valid,
        'favorites': {'folders': true, 'create': true},
      },
      {
        ...valid,
        'favorites': {'folders': true, 'create': 'yes'},
      },
    ]) {
      expect(
        () => validateSourceDescription(invalid),
        throwsA(isA<SourceException>()),
      );
    }
    for (final (method, result) in <(String, Object?)>[
      (
        'getFavoriteFolders',
        [
          {'id': 'x', 'name': 'Folder'},
          {'id': 'x', 'name': 'Duplicate'},
        ],
      ),
      (
        'getFavoriteFolders',
        [
          {'id': 'x', 'name': 'Folder', 'count': -1},
        ],
      ),
      (
        'getFavoriteFolders',
        [
          {
            'id': 'x',
            'name': 'Folder',
            'capabilities': ['invalid'],
          },
        ],
      ),
      ('getFavoriteComics', {'items': []}),
      ('getFavoriteComics', {'items': [], 'totalPages': 0}),
      (
        'getFavoriteComics',
        {
          'items': [
            {'id': 'c', 'title': 'Comic', 'addedAt': 'invalid'},
          ],
          'totalPages': 1,
        },
      ),
      ('createFavoriteFolder', {'id': ''}),
      ('deleteFavoriteFolder', {'success': false}),
    ]) {
      expect(
        () => validateSourceResult(method, result),
        throwsA(isA<SourceException>()),
        reason: '$method $result',
      );
    }
    expect(
      () => validateSourceResult('getFavoriteComics', {
        'items': [],
        'totalPages': 1,
      }),
      returnsNormally,
    );
    expect(
      () => validateSourceResult('deleteFavoriteFolder', null),
      returnsNormally,
    );
  });
  test('List filters require getList and valid dropdown declarations', () {
    const required = ['getComic', 'getChapters', 'getChapter', 'resolveImage'];
    final filter = {
      'key': 'sort',
      'type': 'dropdown',
      'label': '排序',
      'default': 'new',
      'options': [
        {'value': 'new', 'label': '最新'},
      ],
    };
    final valid = <String, Object?>{
      'methods': [...required, 'getList'],
      'settings': [],
      'explore': [],
      'listFilters': [filter],
    };
    expect(() => validateSourceDescription(valid), returnsNormally);
    for (final invalid in [
      {...valid, 'methods': required},
      {
        ...valid,
        'listFilters': [
          {...filter, 'type': 'switch', 'default': true},
        ],
      },
      {
        ...valid,
        'listFilters': [
          {...filter, 'default': 'missing'},
        ],
      },
      {
        ...valid,
        'listFilters': [filter, filter],
      },
    ]) {
      expect(
        () => validateSourceDescription(invalid),
        throwsA(isA<SourceException>()),
      );
    }
  });

  test(
    'Result validation rejects invalid pages, URLs and chapter descriptors',
    () {
      for (final (method, value) in <(String, Object?)>[
        ('getComic', {'id': 'x'}),
        ('getComic', {'id': 'x', 'title': 'Title', 'coverUrl': 'file:///x'}),
        ('getComic', {'id': 'x', 'title': 'Title', 'description': 1}),
        ('getChapters', {'items': [], 'nextCursor': ''}),
        ('getChapters', {'items': []}),
        ('search', {'items': [], 'totalPages': 0}),
        ('getList', {'items': [], 'totalPages': 1.5}),
        ('getChapter', {'title': 'Chapter', 'pages': []}),
        (
          'getChapter',
          {
            'title': 'Chapter',
            'pages': [
              {'id': '1'},
              {'id': '1'},
            ],
          },
        ),
        (
          'getChapters',
          {
            'items': [
              {'id': 'c', 'title': 'Chapter'},
            ],
            'nextCursor': null,
          },
        ),
        (
          'resolveImage',
          {
            'url': 'https://example.org',
            'headers': {'Referer': 1},
          },
        ),
      ]) {
        expect(
          () => validateSourceResult(method, value),
          throwsA(isA<SourceException>()),
          reason: '$method: $value',
        );
      }
    },
  );

  test('Comic pages need no cursor and may omit their total', () {
    for (final method in ['search', 'getList']) {
      expect(
        () => validateSourceResult(method, {'items': []}),
        returnsNormally,
      );
      expect(
        () => validateSourceResult(method, {'items': [], 'totalPages': 10}),
        returnsNormally,
      );
    }
  });

  test('Tag groups are optional source-defined non-empty strings', () {
    for (final method in ['getComic', 'search', 'getList']) {
      Object result(Object? tags) {
        final comic = {'id': 'comic', 'title': 'Title', 'tags': tags};
        return method == 'getComic'
            ? comic
            : {
                'items': [comic],
              };
      }

      expect(
        () => validateSourceResult(
          method,
          result([
            {'kind': 'custom', 'name': 'One', 'group': '任意分类'},
            {'kind': 'author', 'name': 'Two'},
          ]),
        ),
        returnsNormally,
      );
      for (final group in <Object?>['', ' ', 1, {}, null]) {
        expect(
          () => validateSourceResult(
            method,
            result([
              {'kind': 'custom', 'name': 'One', 'group': group},
            ]),
          ),
          throwsA(isA<SourceException>()),
        );
      }
    }
  });

  test('Category groups validate titles, items and object targets', () {
    expect(
      () => validateSourceResult('getCategories', [
        {
          'title': '主题',
          'items': [
            {
              'title': '冒险',
              'target': {
                'kind': 'tag',
                'nested': [1, true],
              },
            },
          ],
        },
      ]),
      returnsNormally,
    );
    expect(() => validateSourceResult('getCategories', []), returnsNormally);
    for (final invalid in <Object?>[
      null,
      {},
      [
        {'title': '主题'},
      ],
      [
        {'title': '', 'items': []},
      ],
      [
        {
          'title': '主题',
          'items': [
            {'title': '冒险', 'target': 'tag'},
          ],
        },
      ],
      [
        {
          'title': '主题',
          'items': [
            {'title': ' ', 'target': {}},
          ],
        },
      ],
    ]) {
      expect(
        () => validateSourceResult('getCategories', invalid),
        throwsA(isA<SourceException>()),
      );
    }
    expect(
      () => validateSourceDescription({
        'methods': [
          'getComic',
          'getChapters',
          'getChapter',
          'resolveImage',
          'getCategories',
        ],
        'settings': [],
        'explore': [],
      }),
      throwsA(isA<SourceException>()),
    );
  });

  test(
    'Settings require unique keys, valid defaults and supported components',
    () {
      for (final value in [
        [
          {'key': 'x', 'label': 'X', 'type': 'custom'},
        ],
        [
          {'key': 'x', 'label': 'X', 'type': 'switch', 'default': 'yes'},
        ],
        [
          {'key': 'x', 'label': 'X', 'type': 'switch', 'secret': true},
        ],
        [
          {'key': 'x', 'label': 'X', 'type': 'dropdown', 'options': []},
        ],
        [
          {'key': 'x', 'label': 'X', 'type': 'text'},
          {'key': 'x', 'label': 'Y', 'type': 'text'},
        ],
      ]) {
        expect(
          () => validateSourceSettings(value),
          throwsA(isA<SourceException>()),
        );
      }
    },
  );

  test(
    'Search groups require search, unique keys, choices and valid defaults',
    () {
      final core = ['getComic', 'getChapters', 'getChapter', 'resolveImage'];
      final group = {
        'key': 'field',
        'label': '搜索选项',
        'type': 'dropdown',
        'default': 'all',
        'options': [
          {'value': 'all', 'label': '全部'},
        ],
      };
      Map<String, Object?> description(Object? filters, {bool search = true}) =>
          {
            'methods': [...core, if (search) 'search'],
            'settings': [],
            'explore': [],
            'searchFilters': filters,
          };
      expect(
        () => validateSourceDescription(description([group])),
        returnsNormally,
      );
      expect(() => validateSourceDescription(description([])), returnsNormally);
      for (final filters in [
        'invalid',
        [group, group],
        [
          {...group, 'default': 'missing'},
        ],
        [
          {...group, 'options': []},
        ],
        [
          {...group, 'type': 'switch'},
        ],
        [
          {...group, 'enabled': 'yes'},
        ],
      ]) {
        expect(
          () => validateSourceDescription(description(filters)),
          throwsA(isA<SourceException>()),
        );
      }
      expect(
        () => validateSourceDescription(description([group], search: false)),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test('Declared capabilities require matching handlers', () {
    final core = ['getComic', 'getChapters', 'getChapter', 'resolveImage'];
    expect(
      () => validateSourceDescription({
        'methods': core,
        'settings': [],
        'explore': [],
      }),
      returnsNormally,
    );
    expect(
      () => validateSourceDescription({
        'methods': core,
        'settings': [
          {'key': 'action', 'label': 'Action', 'type': 'button'},
        ],
        'explore': [],
      }),
      throwsA(isA<SourceException>()),
    );
    expect(
      () => validateSourceDescription({
        'methods': core,
        'settings': [],
        'explore': [
          {'id': 'latest', 'title': 'Latest', 'target': {}},
        ],
      }),
      throwsA(isA<SourceException>()),
    );
  });
}
