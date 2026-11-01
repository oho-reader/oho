import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../models/sources/sources.dart';
export '../../models/sources/sources.dart';
import '../../models/sources/api.dart';
import 'host.dart';

export '../../models/sources/api.dart'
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

  /// Fresh per call. The source may cache remotely loaded declarations itself.
  Future<List<SearchFilter>> listFilters(
    Map<String, Object?> target, {
    List<SearchFilter>? fallback,
  }) async {
    final value = supports('getListFilters')
        ? await call('getListFilters', {'target': target})
        : null;
    if (value == null) {
      return fallback ??
          [
            for (final item in description['listFilters'] as List? ?? [])
              SearchFilter(sourceObject(item, 'filter')),
          ];
    }
    return [
      for (final item in value as List)
        SearchFilter(sourceObject(item, 'filter')),
    ];
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _host.cancelInteraction();
    try {
      await _runtime.close();
    } finally {
      await _host.close();
    }
  }
}

/// Installs, persists and owns sources. Browsing/downloading do not own runtimes.
class SourceService implements Listenable {
  SourceService(
    this.model,
    this._directory, {
    required this.runtimeFactory,
    this.interact,
    this.composeImage,
    Future<void> Function(Directory)? removeDirectory,
  }) : _removeDirectory = removeDirectory ?? _deleteDirectory;

  /// Owned by this service; runtime handles are closed before model disposal.
  final SourcesModel model;
  @override
  void addListener(VoidCallback listener) => model.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => model.removeListener(listener);
  void notifyListeners() => model.changed();
  final Directory _directory;
  final Future<void> Function(Directory) _removeDirectory;
  static Future<void> _deleteDirectory(Directory directory) async {
    await directory.delete(recursive: true);
  }

  final SourceRuntimeFactory runtimeFactory;
  final SourceInteraction? interact;
  final SourceHostCall? composeImage;
  Map<String, SourceData> get _records => model.records;
  final _plugins = <String, SourcePlugin>{};
  Future<void> _mutations = Future.value();
  Future<void>? _closing;
  bool _closed = false;
  final _cancelled = Completer<void>();

  Future<void> reorder(List<String> ids) =>
      _serialize(() => model.reorder(ids));

  List<InstalledSource> get installed => model.installed;
  List<SourceExplore> get explore => model.explore;
  List<SearchSource> get searchable => model.searchable;
  List<CategorySource> get categorySources => model.categorySources;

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
    for (final record in await model.list()) {
      model.remember(record);
      if (record.enabled) {
        try {
          await _load(record);
        } catch (error) {
          model.setError(record.id, '$error');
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
      model.setError(id, null);
      notifyListeners();
      return result;
    } catch (error) {
      model.setError(id, '$error');
      notifyListeners();
      rethrow;
    }
  });

  Future<SourcePlugin> _load(SourceData record) async {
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
    final plugin = await _create(manifest, script);
    model.describe(record.id, plugin.description);
    return _plugins[record.id] = plugin;
  }

  Future<SourcePlugin> _create(SourceManifest manifest, String script) async {
    final id = manifest.id;
    final jar = PersistCookieJar(storage: FileStorage(_cookies(id).path));
    Map<String, Object?> defaults = {};
    var ready = false;
    late SourceHost host;
    host = SourceHost(
      cookies: jar,
      interact: interact == null
          ? null
          : (_, args, cancelled) =>
                interact!(id, args, Future.any([cancelled, _cancelled.future])),
      composeImage: composeImage == null
          ? null
          : (method, args) => composeImage!(method, args),
      onLog: (message) => debugPrint('[source:$id] $message'),
      read: (namespace, key) async {
        if (namespace == 'secret') {
          final value = await model.readSecret(id, 'state/$key');
          return value == null ? null : jsonDecode(value);
        }
        if (namespace == 'state') return model.state(id, key);
        final setting = await model.setting(id, key);
        if (setting == null) return defaults[key];
        final value = setting.secret
            ? await model.readSecret(id, 'settings/$key')
            : setting.valueJson;
        return value == null ? defaults[key] : jsonDecode(value);
      },
      write: (namespace, key, value) async {
        if (namespace == 'secret') {
          await model.writeSecret(
            id,
            'state/$key',
            value == null ? null : jsonEncode(value),
          );
        } else {
          await model.saveState(id, key, value);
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
      try {
        await runtime?.close();
      } finally {
        await host.close();
      }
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
    final record = SourceData(
      id: id,
      manifestJson: jsonEncode(candidate.manifest.json),
      scriptName: name,
      enabled: previous?.enabled ?? true,
      sortOrder:
          previous?.sortOrder ??
          (_records.isEmpty
              ? 0
              : _records.values.map((row) => row.sortOrder).reduce(max) + 1),
    );
    try {
      await model.save(record);
    } catch (_) {
      await file.delete();
      rethrow;
    }
    await _plugins.remove(id)?.close();
    model.clearDescription(id);
    model.remember(record);
    model.setError(id, null);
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
        model.setError(id, '$error');
      }
    }
    notifyListeners();
  });

  Future<void> setEnabled(String id, bool enabled) => _serialize(() async {
    final record = _records[id];
    if (record == null) {
      throw const SourceException('notFound', 'Source is not installed');
    }
    await model.setEnabled(id, enabled);
    model.remember(record.copyWith(enabled: enabled));
    await _plugins.remove(id)?.close();
    model.clearDescription(id);
    model.setError(id, null);
    if (enabled) {
      try {
        await _load(_records[id]!);
      } catch (error) {
        model.setError(id, '$error');
      }
    }
    notifyListeners();
  });

  Future<void> remove(String id) => _serialize(() async {
    final record = _records[id];
    if (record == null) return;
    await _plugins.remove(id)?.close();
    model.clearDescription(id);
    // Keep credentials and the registry intact if cookie cleanup fails.
    final cookies = _cookies(id);
    if (await cookies.exists()) await _removeDirectory(cookies);
    await model.removeSecrets(id);
    await model.remove(id);
    model.forget(id);
    model.setError(id, null);
    try {
      await _script(record.scriptName).delete();
    } on FileSystemException {
      /* Startup cleans stale scripts. */
    }
    notifyListeners();
  });

  Future<void> setSetting(String id, String key, Object? value) =>
      applySettings(id, {key: value});

  Future<void> applySettings(String id, Map<String, Object?> values) =>
      _serialize(() async {
        final record = _records[id];
        if (record == null) {
          throw const SourceException('notFound', 'Source is not installed');
        }
        if (!record.enabled) {
          throw const SourceException('disabled', 'Source is disabled');
        }
        final plugin = await _load(record);
        final settings = await plugin.settings();
        if (values.isEmpty) return;
        await model.saveDeclaredSettings(id, values, settings);
        try {
          if (plugin.supports('onSettingChanged')) {
            for (final entry in values.entries) {
              await plugin.call('onSettingChanged', {
                'key': entry.key,
                'value': entry.value,
              });
            }
          }
        } finally {
          // Settings are committed even when a post-save hook fails.
          model.settingsChanged(id);
        }
      });

  /// Actions use the active session; credentials and state persist immediately.
  Future<Object?> runAction(String id, String key) async {
    final plugin = await _serialize(() async {
      final record = _records[id];
      if (record == null || !record.enabled) {
        throw const SourceException('notFound', 'Source is not available');
      }
      final plugin = await _load(record);
      final settings = await plugin.settings();
      if (!settings.any(
        (item) =>
            item['key'] == key &&
            item['type'] == 'button' &&
            item['enabled'] != false,
      )) {
        throw const SourceException('invalidData', 'Action is not available');
      }
      return plugin;
    });
    // Do not hold the mutation queue while waiting for user interaction:
    // disabling/removing the source must be able to cancel the active browser.
    try {
      return await plugin.call('onAction', {'key': key});
    } finally {
      if (!_closed && _records.containsKey(id)) model.settingsChanged(id);
    }
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _closed = true;
    _cancelled.complete();
    try {
      await _mutations;
      await Future.wait(_plugins.values.map((plugin) => plugin.close()));
    } finally {
      _plugins.clear();
      model.dispose();
    }
  }
}
