import 'package:oho/models/sources/api.dart';

/// Only the manifest is consumed; no JavaScript is executed.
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

/// Keeps real catalog/host persistence, replacing only the JS runtime.
class SourceFixture {
  Future<SourceRuntime> start(String script, SourceHostCall host) async =>
      _Runtime(host);
}

class _Runtime implements SourceRuntime {
  _Runtime(this._host);
  final SourceHostCall _host;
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
      'key': 'token',
      'type': 'textfield',
      'label': 'Access token',
      'secret': true,
    },
    {'key': 'test', 'type': 'button', 'label': 'Test plugin'},
  ];

  @override
  Map<String, Object?> get description => {
    // Required content hooks are declared but not exercised by these tests.
    'methods': [
      'getComic',
      'getChapters',
      'getChapter',
      'resolveImage',
      'getSettings',
      'onAction',
      'onSettingChanged',
    ],
    'settings': _settings,
    'explore': <Object?>[],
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
        await _host('store.set', {
          'namespace': 'state',
          'key': 'testCount',
          'value': await _testCount() + 1,
        });
        return null;
      case 'onSettingChanged':
        return null;
      default:
        throw SourceException('unsupported', 'Unknown method: $method');
    }
  }

  @override
  Future<void> close() async => _closed = true;
}
