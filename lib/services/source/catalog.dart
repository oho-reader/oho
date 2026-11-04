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
  String pagination(String method) => sourcePagination(description, method);
  String get readingMode => description['readingMode'] as String? ?? 'chapters';
  Map<String, Object?> pageArguments(
    String method,
    int page, {
    String? cursor,
    Map<String, Object?>? seek,
  }) {
    final mode = pagination(method);
    if (seek != null) {
      final args = <String, Object?>{'seek': seek};
      if (cursor != null) args['cursor'] = cursor;
      validateSourceListRequest(method, args, pagination: mode);
      return args;
    }
    if (page < 1 ||
        (mode == 'cursor' && page > 1 && cursor == null) ||
        (mode == 'page' && cursor != null) ||
        (cursor != null && cursor.isEmpty)) {
      throw const SourceException('invalidData', 'Invalid page/cursor request');
    }
    return mode == 'cursor' ? {'cursor': cursor} : {'page': page};
  }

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
      validateSourceListRequest(method, args, pagination: pagination(method));
      final value = await _runtime.invoke(method, args);
      validateSourceResult(method, value, pagination: pagination(method));
      if ({
            'search',
            'getList',
            'getFavoriteComics',
            'getChapters',
            'getThumbnails',
          }.contains(method) &&
          value is Map &&
          value['nextCursor'] != null &&
          value['nextCursor'] == args['cursor']) {
        throw const SourceException('invalidData', 'Repeated cursor');
      }
      if (method == 'transformImage' && value is! Uint8List) {
        throw const SourceException(
          'invalidData',
          'transformImage must return Uint8Array',
        );
      }
      // Apply the source default only to new summaries. Detail omission must
      // preserve the list's per-comic override during ComicDetails.merge.
      Map<String, Object?> summary(Object? raw) {
        final data = sourceObject(raw, 'comic');
        _checkReadingMode(data['readingMode'] as String? ?? readingMode);
        return {
          'readingMode': readingMode,
          ...data,
          if (data['readingMode'] == null) 'readingMode': readingMode,
        };
      }

      if ({'search', 'getList', 'getFavoriteComics'}.contains(method)) {
        final data = sourceObject(value, 'comic page');
        return {
          ...data,
          'items': [for (final item in data['items'] as List) summary(item)],
        };
      }
      if (method == 'getHome') {
        final data = sourceObject(value, 'home');
        return {
          ...data,
          'sections': [
            for (final raw in data['sections'] as List)
              {
                ...sourceObject(raw, 'section'),
                'comics': [
                  for (final item in (raw as Map)['comics'] as List)
                    summary(item),
                ],
              },
          ],
        };
      }
      if (method == 'getComic') {
        final data = sourceObject(value, 'comic');
        if (data.containsKey('readingMode')) {
          _checkReadingMode(data['readingMode'] as String? ?? readingMode);
        }
        return {
          ...data,
          if (data.containsKey('readingMode') && data['readingMode'] == null)
            'readingMode': readingMode,
          if (data['related'] != null)
            'related': [
              for (final item in data['related'] as List) summary(item),
            ],
        };
      }
      return value;
    } on SourceException catch (error) {
      if ({'runtimeClosed', 'timeout'}.contains(error.code)) await close();
      rethrow;
    }
  }

  void _checkReadingMode(String mode) {
    if (mode == 'gallery'
        ? !supports('getGallery')
        : !(supports('getChapters') && supports('getChapter'))) {
      throw const SourceException(
        'invalidData',
        'Comic readingMode needs matching hooks',
      );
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

  /// Thumbnail requests use source cookies/headers but never body recovery hooks.
  Future<Uint8List> readThumbnail(Map<String, Object?> request) {
    validateImageRequest(request);
    if (request['transform'] != null) {
      throw const SourceException('invalidData', '缩略图只允许声明图像和裁切');
    }
    return _transportImage(request);
  }

  /// Resolve once; only recoverable transport failures reach onImageError.
  Future<Uint8List> readImage(Map<String, Object?> args) async {
    var request = Map<String, Object?>.from(
      await call('resolveImage', args) as Map,
    );
    Uint8List bytes;
    Object? original;
    for (var attempt = 0; ; attempt++) {
      try {
        bytes = await _transportImage(request);
        break;
      } on SourceException catch (error) {
        original ??= error;
        if (attempt >= 3 ||
            !supports('onImageError') ||
            !{
              'networkError',
              'timeout',
              'imageServerError',
            }.contains(error.code)) {
          rethrow;
        }
        final replacement = await call('onImageError', {
          ...args,
          'request': request,
          'error': {
            ...error.toJson(),
            if (error is _ImageHttpException) 'status': error.status,
          },
          'attempt': attempt + 1,
        });
        if (replacement == null) throw original;
        final next = Map<String, Object?>.from(replacement as Map);
        if (!next.containsKey('retryContext') &&
            request.containsKey('retryContext')) {
          next['retryContext'] = request['retryContext'];
        }
        request = next;
      }
    }
    return _transformImage(bytes, request);
  }

  Future<Uint8List> _transportImage(Map<String, Object?> request) async {
    final response = await _host.call('http.request', {
      'url': request['url'],
      'headers': request['headers'],
      'responseType': 'bytes',
    }) as Map;
    final status = response['status'] as int;
    if (status < 200 || status >= 300) {
      throw _ImageHttpException(status);
    }
    return response['body'] as Uint8List;
  }

  Future<Uint8List> _transformImage(
    Uint8List bytes,
    Map<String, Object?> request,
  ) async {
    if (request['transform'] != null) {
      return await call('transformImage', {
        'bytes': bytes,
        'context': request['transform'],
      }) as Uint8List;
    }
    return bytes;
  }

  Future<Uint8List> _readImageRequest(Map<String, Object?> request) async =>
      _transformImage(await _transportImage(request), request);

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

class _ImageHttpException extends SourceException {
  _ImageHttpException(this.status)
    : super(
        status >= 500 && status <= 599 ? 'imageServerError' : 'requestFailed',
        'Image HTTP $status',
      );
  final int status;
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
    Map<String, Map<String, Object?>> declarations = {};
    Object? settingValue(String key, Object? value) {
      final declaration = declarations[key];
      // Empty defaults represent an address that has not been configured yet.
      if (declaration == null || value == '') return value;
      return normalizeSourceSetting(declaration, value);
    }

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
        if (setting == null) {
          return settingValue(key, declarations[key]?['default']);
        }
        final value = setting.secret
            ? await model.readSecret(id, 'settings/$key')
            : setting.valueJson;
        return settingValue(
          key,
          value == null ? (declarations[key]?['default']) : jsonDecode(value),
        );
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
      declarations = {
        for (final value in description['settings'] as List)
          (value as Map)['key'] as String: Map<String, Object?>.from(value),
      };
      ready = true;
      return SourcePlugin._(manifest, runtime, host, (settings) {
        declarations = {
          for (final setting in settings) setting['key'] as String: setting,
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
        final savedValues = await model.saveDeclaredSettings(
          id,
          values,
          settings,
        );
        try {
          if (plugin.supports('onSettingChanged')) {
            for (final entry in savedValues.entries) {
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

  /// Reuses the source's temporary WebView, discarding returned auth data.
  Future<void> openRegistration(String id) async {
    final registration = await _serialize(() async {
      final record = _records[id];
      if (record == null || !record.enabled) {
        throw const SourceException('notFound', 'Source is not available');
      }
      final plugin = await _load(record);
      final settings = await plugin.settings();
      final login = settings
          .where(
            (item) =>
                item['role'] == 'login' &&
                item['enabled'] != false &&
                item['registerUrl'] != null,
          )
          .firstOrNull;
      if (login == null) {
        throw const SourceException(
          'unsupported',
          'Source has no registration page',
        );
      }
      return (plugin: plugin, url: login['registerUrl']! as String);
    });
    // Release the mutation queue so disabling/removing the source can close it.
    await registration.plugin._host.call('webview.open', {
      'url': registration.url,
      'title': '创建账号',
    });
  }

  /// Actions use the active session; credentials and state persist immediately.
  Future<Object?> runAction(
    String id,
    String key, {
    Map<String, String> values = const {},
  }) async {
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
      final formKeys = <Object?>{
        for (final item in settings)
          if (item['role'] == 'login' &&
              (item['key'] == key ||
                  (item['form'] as List? ?? const []).contains(key)))
            ...item['form'] as List? ?? const [],
      };
      for (final entry in values.entries) {
        if (!settings.any(
          (item) =>
              item['key'] == entry.key &&
              item['type'] == 'textfield' &&
              item['enabled'] != false &&
              formKeys.contains(entry.key),
        )) {
          throw const SourceException('invalidData', 'Invalid login field');
        }
      }
      return plugin;
    });
    // Do not hold the mutation queue while waiting for user interaction:
    // disabling/removing the source must be able to cancel the active browser.
    try {
      return await plugin.call('onAction', {'key': key, 'values': values});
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
      await model.filtersSaved.catchError((Object _) {});
      await Future.wait(_plugins.values.map((plugin) => plugin.close()));
    } finally {
      _plugins.clear();
      model.dispose();
    }
  }
}
