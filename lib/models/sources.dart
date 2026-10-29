import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../database/database.dart' show SourceRecord;
import '../database/repositories/sources.dart';
import '../services/source/api.dart';
import '../services/source/host.dart';
import '../services/source/jsf_runtime.dart';
import '../services/source/secrets.dart';

export '../services/source/api.dart'
    show SourceException, SourceManifest, SourceHostCall;

class SourceImport {
  SourceImport._(this.script, this.manifest);
  final String script;
  final SourceManifest manifest;

  static Future<SourceImport> read(
    String name,
    Stream<List<int>> stream,
  ) async {
    if (p.extension(name).toLowerCase() != '.js') {
      throw const SourceException('invalidManifest', '请选择 .js 文件');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      if (bytes.length + chunk.length > SourceManifest.maxScriptBytes) {
        throw const SourceException('invalidManifest', '插件超过 2 MiB');
      }
      bytes.add(chunk);
    }
    final script = utf8.decode(bytes.takeBytes());
    return SourceImport._(script, SourceManifest.parse(script));
  }
}

class InstalledSource {
  const InstalledSource(this.manifest, {required this.enabled, this.error});
  final SourceManifest manifest;
  final bool enabled;
  final String? error;
}

/// A loaded source; all consumers call through this interface, never the engine.
class SourcePlugin {
  SourcePlugin._(
    this.manifest,
    this._runtime,
    this._host,
    this._settingsChanged,
  );
  final SourceManifest manifest;
  final SourceRuntime _runtime;
  final SourceHost _host;
  final void Function(List<Map<String, Object?>>) _settingsChanged;

  Future<Object?> settingValue(String key) =>
      _host.call('settings.get', {'key': key});
  bool _closed = false;
  bool get isClosed => _closed;
  Map<String, Object?> get description =>
      Map.unmodifiable(_runtime.description);
  bool supports(String method) =>
      (_runtime.description['methods'] as List).contains(method);

  Future<Object?> call(
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    if (_closed) {
      throw const SourceException('runtimeClosed', 'Source is closed');
    }
    if (!sourceMethods.contains(method) || !supports(method)) {
      throw SourceException('unsupported', 'Source does not implement $method');
    }
    try {
      final value = await _runtime.invoke(method, args);
      validateSourceResult(method, value);
      if (method == 'transformImage' && value is! Uint8List) {
        throw const SourceException(
          'invalidData',
          'transformImage must return Uint8Array',
        );
      }
      return value;
    } on SourceException catch (error) {
      if ({'runtimeClosed', 'timeout'}.contains(error.code)) await close();
      rethrow;
    }
  }

  // Bound thumbnail downloads so a long list cannot exhaust the host's slots.
  final _coverSlots = List.generate(4, (_) => Future<void>.value());
  int _nextCoverSlot = 0;

  Future<Uint8List> readCover(String url) {
    final slot = _nextCoverSlot++ % _coverSlots.length;
    final result = _coverSlots[slot].then((_) async {
      if (_closed) {
        throw const SourceException('runtimeClosed', 'Source is closed');
      }
      final request = supports('resolveCover')
          ? Map<String, Object?>.from(
              await call('resolveCover', {'url': url}) as Map,
            )
          : <String, Object?>{'url': url};
      return _readImageRequest(request);
    });
    _coverSlots[slot] = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  /// Resolve afresh on every retry; transport, cookies and transforms stay here.
  Future<Uint8List> readImage(Map<String, Object?> args) async {
    final request = Map<String, Object?>.from(
      await call('resolveImage', args) as Map,
    );
    return _readImageRequest(request);
  }

  Future<Uint8List> _readImageRequest(Map<String, Object?> request) async {
    final response = await _host.call('http.request', {
      'url': request['url'],
      'headers': request['headers'],
      'responseType': 'bytes',
    }) as Map;
    final status = response['status'] as int;
    if (status < 200 || status >= 300) {
      throw SourceException('requestFailed', 'Image HTTP $status');
    }
    var bytes = response['body'] as Uint8List;
    if (request['transform'] != null) {
      bytes = await call('transformImage', {
        'bytes': bytes,
        'context': request['transform'],
      }) as Uint8List;
    }
    return bytes;
  }

  Future<List<Map<String, Object?>>> settings() async {
    final value = supports('getSettings')
        ? await call('getSettings')
        : description['settings'];
    validateSourceSettings(value);
    final settings = (value as List)
        .map((item) => sourceObject(item, 'setting'))
        .toList();
    _settingsChanged(settings);
    return settings;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _runtime.close();
    await _host.close();
  }
}

/// A searchable source and its installation identity.
class SearchSource {
  const SearchSource(this.id, this.name, this.revision);
  final String id;
  final String name;
  final String revision;
}

/// An enabled source shown in Category, including sources without categories.
class CategorySource {
  const CategorySource(this.id, this.name, this.revision);
  final String id;
  final String name;
  final String revision;
}

/// One independently sortable Explore column, identified within its source.
class SourceExplore {
  SourceExplore._(this._plugin, this._declaration, this.revision);

  final SourcePlugin _plugin;
  final Map<String, Object?> _declaration;
  // Installation identity, unchanged when a timed-out runtime is recreated.
  final String revision;
  String get sourceId => _plugin.manifest.id;
  String get id => _declaration['id'] as String;
  String get key => jsonEncode([sourceId, id]);
  String get title => _declaration['title'] as String;
  String get label => '${_plugin.manifest.name} · $title';
  Map<String, Object?> get target =>
      Map<String, Object?>.from(_declaration['target'] as Map);
  Map<String, Object?> get filters => {
    for (final filter in (_declaration['filters'] as List? ?? const []))
      if ((filter as Map)['default'] != null)
        filter['key'] as String: filter['default'],
  };
}

/// Installs, persists and owns sources. Browsing/downloading do not own runtimes.
class SourceCatalog extends ChangeNotifier {
  SourceCatalog(
    this._repository,
    this._directory, {
    SourceSecrets? secrets,
    this.runtimeFactory = JsfSourceRuntime.start,
    this.interact,
    this.composeImage,
  }) : _secrets = secrets ?? SecureSourceSecrets();

  final SourcesRepository _repository;
  final Directory _directory;
  final SourceSecrets _secrets;
  final SourceRuntimeFactory runtimeFactory;
  final SourceHostCall? interact;
  final SourceHostCall? composeImage;
  final _records = <String, SourceRecord>{};
  final _plugins = <String, SourcePlugin>{};
  final _errors = <String, String>{};
  Future<void> _mutations = Future.value();
  Future<void>? _closing;
  bool _closed = false;

  List<InstalledSource> get installed => [
    for (final record in _records.values)
      InstalledSource(
        _manifest(record),
        enabled: record.enabled,
        error: _errors[record.id],
      ),
  ];

  /// Declarations remain available after a timeout; load() rebuilds the runtime.
  List<SourceExplore> get explore => [
    for (final plugin in _plugins.values)
      if (_records[plugin.manifest.id]?.enabled == true)
        for (final item in plugin.description['explore'] as List)
          SourceExplore._(
            plugin,
            Map<String, Object?>.from(item as Map),
            _records[plugin.manifest.id]!.scriptName,
          ),
  ];

  List<SearchSource> get searchable => [
    for (final plugin in _plugins.values)
      if (_records[plugin.manifest.id]?.enabled == true &&
          plugin.supports('search'))
        SearchSource(
          plugin.manifest.id,
          plugin.manifest.name,
          _records[plugin.manifest.id]!.scriptName,
        ),
  ];

  List<CategorySource> get categorySources => [
    for (final record in _records.values)
      if (record.enabled)
        CategorySource(record.id, _manifest(record).name, record.scriptName),
  ];

  SourceManifest _manifest(SourceRecord record) =>
      SourceManifest.parse('/* @oho-source\n${record.manifestJson}\n*/');
  File _script(String name) {
    if (!RegExp(r'^[a-f0-9]{32}\.js$').hasMatch(name)) {
      throw const SourceException(
        'invalidManifest',
        'Invalid installed script path',
      );
    }
    return File(p.join(_directory.path, 'scripts', name));
  }

  Directory _cookies(String id) =>
      Directory(p.join(_directory.path, 'cookies', id));

  Future<T> _serialize<T>(Future<T> Function() operation) {
    if (_closed) {
      return Future.error(
        const SourceException('runtimeClosed', 'Source catalog closed'),
      );
    }
    final result = _mutations.then((_) => operation());
    _mutations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<void> initialize() => _serialize(() async {
    await Directory(p.join(_directory.path, 'scripts')).create(recursive: true);
    for (final record in await _repository.list()) {
      _records[record.id] = record;
      if (record.enabled) {
        try {
          await _load(record);
        } catch (error) {
          _errors[record.id] = '$error';
        }
      }
    }
    final active = _records.values.map((row) => row.scriptName).toSet();
    await for (final file in Directory(
      p.join(_directory.path, 'scripts'),
    ).list()) {
      if (file is File && !active.contains(p.basename(file.path))) {
        await file.delete();
      }
    }
    notifyListeners();
  });

  Future<SourcePlugin> load(String id) => _serialize(() async {
    final record = _records[id];
    if (record == null) {
      throw const SourceException('notFound', 'Source is not installed');
    }
    if (!record.enabled) {
      throw const SourceException('disabled', 'Source is disabled');
    }
    try {
      final result = await _load(record);
      _errors.remove(id);
      notifyListeners();
      return result;
    } catch (error) {
      _errors[id] = '$error';
      notifyListeners();
      rethrow;
    }
  });

  Future<SourcePlugin> _load(SourceRecord record) async {
    final existing = _plugins[record.id];
    if (existing != null && !existing.isClosed) return existing;
    final script = await _script(record.scriptName).readAsString();
    final manifest = SourceManifest.parse(script);
    if (jsonEncode(manifest.json) != record.manifestJson) {
      throw const SourceException(
        'invalidManifest',
        'Installed manifest does not match script',
      );
    }
    return _plugins[record.id] = await _create(manifest, script);
  }

  Future<SourcePlugin> _create(SourceManifest manifest, String script) async {
    final id = manifest.id;
    final jar = PersistCookieJar(storage: FileStorage(_cookies(id).path));
    Map<String, Object?> defaults = {};
    var ready = false;
    late SourceHost host;
    host = SourceHost(
      cookies: jar,
      interact: interact == null ? null : (_, args) => interact!(id, args),
      composeImage: composeImage == null
          ? null
          : (_, args) => composeImage!(id, args),
      onLog: (message) => debugPrint('[source:$id] $message'),
      read: (namespace, key) async {
        if (namespace == 'secret') {
          final value = await _secrets.read(id, 'state/$key');
          return value == null ? null : jsonDecode(value);
        }
        if (namespace == 'state') return _repository.state(id, key);
        final setting = await _repository.setting(id, key);
        if (setting == null) return defaults[key];
        final value = setting.secret
            ? await _secrets.read(id, 'settings/$key')
            : setting.valueJson;
        return value == null ? defaults[key] : jsonDecode(value);
      },
      write: (namespace, key, value) async {
        if (namespace == 'secret') {
          await _secrets.write(
            id,
            'state/$key',
            value == null ? null : jsonEncode(value),
          );
        } else {
          await _repository.saveState(id, key, value);
        }
      },
    );
    SourceRuntime? runtime;
    try {
      runtime = await runtimeFactory(script, (method, args) {
        if (!ready) {
          throw const SourceException('notReady', 'Source is not active');
        }
        return host.call(method, args);
      });
      final description = runtime.description;
      validateSourceDescription(description);
      defaults = {
        for (final value in description['settings'] as List)
          (value as Map)['key'] as String: value['default'],
      };
      ready = true;
      return SourcePlugin._(manifest, runtime, host, (settings) {
        defaults = {
          for (final setting in settings)
            setting['key'] as String: setting['default'],
        };
      });
    } catch (_) {
      await runtime?.close();
      await host.close();
      rethrow;
    }
  }

  Future<void> install(
    SourceImport candidate, {
    bool replace = false,
  }) => _serialize(() async {
    final id = candidate.manifest.id;
    final previous = _records[id];
    if (previous != null && !replace) {
      throw const SourceException(
        'alreadyInstalled',
        'Confirm replacement first',
      );
    }
    // Validate in a disposable runtime with no working host or persistent side effects.
    final probe = await runtimeFactory(candidate.script, (_, _) async {
      throw const SourceException(
        'notReady',
        'Host calls are unavailable during validation',
      );
    });
    try {
      validateSourceDescription(probe.description);
    } finally {
      await probe.close();
    }
    final random = Random.secure();
    final name =
        '${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}.js';
    final file = _script(name);
    await file.parent.create(recursive: true);
    await file.writeAsString(candidate.script, flush: true);
    final record = SourceRecord(
      id: id,
      manifestJson: jsonEncode(candidate.manifest.json),
      scriptName: name,
      enabled: previous?.enabled ?? true,
    );
    try {
      await _repository.save(record);
    } catch (_) {
      await file.delete();
      rethrow;
    }
    await _plugins.remove(id)?.close();
    _records[id] = record;
    _errors.remove(id);
    if (previous != null) {
      try {
        await _script(previous.scriptName).delete();
      } on FileSystemException {
        /* Startup cleans stale scripts. */
      }
    }
    if (record.enabled) {
      try {
        await _load(record);
      } catch (error) {
        _errors[id] = '$error';
      }
    }
    notifyListeners();
  });

  Future<void> setEnabled(String id, bool enabled) => _serialize(() async {
    final record = _records[id];
    if (record == null) {
      throw const SourceException('notFound', 'Source is not installed');
    }
    await _repository.setEnabled(id, enabled);
    _records[id] = record.copyWith(enabled: enabled);
    await _plugins.remove(id)?.close();
    _errors.remove(id);
    if (enabled) {
      try {
        await _load(_records[id]!);
      } catch (error) {
        _errors[id] = '$error';
      }
    }
    notifyListeners();
  });

  Future<void> remove(String id) => _serialize(() async {
    final record = _records[id];
    if (record == null) return;
    await _plugins.remove(id)?.close();
    // Keep the registry row on cleanup failure so removal can be retried.
    await _secrets.removeSource(id);
    final cookies = _cookies(id);
    if (await cookies.exists()) await cookies.delete(recursive: true);
    await _repository.remove(id);
    _records.remove(id);
    _errors.remove(id);
    try {
      await _script(record.scriptName).delete();
    } on FileSystemException {
      /* Startup cleans stale scripts. */
    }
    notifyListeners();
  });

  Future<void> setSetting(
    String id,
    String key,
    Object? value,
  ) => _serialize(() async {
    final record = _records[id];
    if (record == null) {
      throw const SourceException('notFound', 'Source is not installed');
    }
    if (!record.enabled) {
      throw const SourceException('disabled', 'Source is disabled');
    }
    final plugin = await _load(record);
    final settings = await plugin.settings();
    final matches = settings.where((setting) => setting['key'] == key);
    if (matches.isEmpty) {
      throw const SourceException('notFound', 'Unknown setting');
    }
    final setting = matches.single;
    switch (setting['type']) {
      case 'textfield':
        if (value is! String) {
          throw const SourceException('invalidData', 'Expected text');
        }
      case 'switch':
        if (value is! bool) {
          throw const SourceException('invalidData', 'Expected boolean');
        }
      case 'dropdown':
        if (!(setting['options'] as List).any(
          (option) => (option as Map)['value'] == value,
        )) {
          throw const SourceException('invalidData', 'Unknown dropdown option');
        }
      default:
        throw const SourceException(
          'invalidData',
          'This setting is not editable',
        );
    }
    if (utf8.encode(jsonEncode(value)).length > 256 * 1024) {
      throw const SourceException('limitExceeded', 'Setting value too large');
    }
    final secret = setting['secret'] == true;
    if (secret) await _secrets.write(id, 'settings/$key', jsonEncode(value));
    await _repository.saveSetting(id, key, value, secret: secret);
    if (!secret) await _secrets.write(id, 'settings/$key', null);
    if (plugin.supports('onSettingChanged')) {
      await plugin.call('onSettingChanged', {'key': key, 'value': value});
    }
    notifyListeners();
  });

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _closed = true;
    await _mutations;
    await Future.wait(_plugins.values.map((plugin) => plugin.close()));
    _plugins.clear();
    super.dispose();
  }
}
