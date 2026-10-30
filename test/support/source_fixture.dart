import 'package:oho/models/sources/api.dart';

/// Only the manifest is consumed by catalog tests; no JavaScript is executed.
const sourceFixture = '''
/* @oho-source
{
  "id": "example.demo",
  "name": "Demo source",
  "version": "0.1.0",
  "apiVersion": 1
}
*/
''';

/// Replaces the engine seam, while keeping the real catalog, host and storage.
class SourceFixture {
  bool failStart = false;
  bool failAction = false;
  Map<String, Object?>? actionValues;

  Future<SourceRuntime> start(String script, SourceHostCall host) async {
    if (failStart) {
      throw const SourceException('loadFailed', 'Fixture runtime rejected');
    }
    return _Runtime(host, this);
  }
}

class _Runtime implements SourceRuntime {
  _Runtime(this._host, this.fixture);
  final SourceHostCall _host;
  final SourceFixture fixture;
  bool _closed = false;

  static const _settings = <Map<String, Object?>>[
    {
      'key': 'cdn',
      'type': 'dropdown',
      'label': 'Image CDN',
      'default': 'https://example.org',
      'options': [
        {'value': 'https://example.org', 'label': 'Default'},
        {'value': 'https://cdn.example.org', 'label': 'Alternative'},
      ],
    },
    {
      'key': 'highQuality',
      'type': 'switch',
      'label': 'High quality',
      'default': true,
    },
    {
      'key': 'token',
      'type': 'textfield',
      'label': 'Access token',
      'secret': true,
    },
    {'key': 'test', 'type': 'button', 'label': 'Test plugin'},
  ];
  static const _comic = {
    'id': 'demo',
    'title': 'Demo comic',
    'tags': [
      {'kind': 'author', 'name': 'Author'},
    ],
  };

  @override
  Map<String, Object?> get description => {
    'methods': [
      'getComic',
      'getChapters',
      'getChapter',
      'resolveImage',
      'search',
      'getList',
      'resolveCover',
      'getSettings',
      'onAction',
      'onSettingChanged',
    ],
    'settings': _settings,
    'explore': [
      {
        'id': 'latest',
        'title': 'Latest',
        'target': {'kind': 'latest'},
      },
    ],
  };

  Future<int> _testCount() async =>
      (await _host('store.get', {'namespace': 'state', 'key': 'testCount'})
          as int?) ??
      0;

  @override
  Future<Object?> invoke(String method, Map<String, Object?> args) async {
    if (_closed) {
      throw const SourceException('runtimeClosed', 'Fixture runtime closed');
    }
    switch (method) {
      case 'getComic':
        return {..._comic, 'description': 'Fixture', 'status': 'ongoing'};
      case 'getChapters':
        return {
          'items': [
            {'id': 'main', 'title': 'Chapter 1', 'order': 1},
          ],
          'nextCursor': null,
        };
      case 'getChapter':
        return {
          'title': 'Chapter 1',
          'pages': [
            {'id': '1', 'path': '/demo/1.jpg'},
            {'id': '2', 'path': '/demo/2.jpg'},
          ],
        };
      case 'resolveImage':
        final cdn = await _host('settings.get', {'key': 'cdn'});
        return {
          'url': '$cdn${(args['page'] as Map)['path']}',
          'headers': {'Referer': 'https://example.org/'},
        };
      case 'search':
        return {
          'items':
              args['page'] == 1 &&
                  (args['query'] as String).toLowerCase().contains('demo')
              ? [_comic]
              : [],
          'totalPages': 1,
        };
      case 'getList':
        return {
          'items': args['page'] == 1 ? [_comic] : [],
          'totalPages': 1,
        };
      case 'resolveCover':
        return {
          'url': args['url'],
          'headers': {'Referer': 'https://example.org/'},
        };
      case 'getSettings':
        return [
          ..._settings,
          {
            'key': 'result',
            'type': 'text',
            'label': 'Test runs',
            'value': '${await _testCount()}',
          },
        ];
      case 'onAction':
        if (args['key'] != 'test') {
          throw const SourceException('unsupported', 'Unknown action');
        }
        fixture.actionValues = {
          for (final key in ['cdn', 'highQuality', 'token'])
            key: await _host('settings.get', {'key': key}),
        };
        if (fixture.failAction) {
          throw const SourceException('requestFailed', 'Connection failed');
        }
        await _host('store.set', {
          'namespace': 'state',
          'key': 'testCount',
          'value': await _testCount() + 1,
        });
        return {'message': 'Plugin is working'};
      case 'onSettingChanged':
        return null;
      default:
        throw SourceException('unsupported', 'Unknown method: $method');
    }
  }

  @override
  Future<void> close() async => _closed = true;
}
