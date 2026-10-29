import 'package:flutter_test/flutter_test.dart';
import 'package:oho/services/source/api.dart';

void main() {
  test(
    'Result validation rejects invalid pages, URLs and chapter descriptors',
    () {
      for (final (method, value) in <(String, Object?)>[
        ('getComic', {'id': 'x'}),
        ('getComic', {'id': 'x', 'title': 'Title', 'coverUrl': 'file:///x'}),
        ('getComic', {'id': 'x', 'title': 'Title', 'description': 1}),
        ('search', {'items': [], 'nextCursor': ''}),
        ('search', {'items': [], 'nextCursor': null, 'totalPages': 0}),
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
