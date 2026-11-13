import 'dart:async';

import 'package:oho/data/repositories/comic_content.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:oho/data/models/source.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/sources/registry.dart';
import 'package:oho/data/services/sources/contract/manifest.dart';
import 'package:oho/data/services/sources/contract/results.dart';
import 'package:oho/data/services/sources/contract/runtime.dart';
import 'package:oho/data/services/sources/host.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';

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
    return SourceImport._(script, parseSourceManifest(script));
  }
}

/// Installs, persists and owns sources. Browsing/downloading do not own runtimes.
class SourceRepository implements Listenable {
  SourceRepository(
    this.registry,
    this._directory, {
    required this.runtimeFactory,
    this.interact,
    this.composeImage,
    this.log,
    this.comicContent,
    Future<void> Function(Directory)? removeDirectory,
  }) : _removeDirectory = removeDirectory ?? _deleteDirectory {
    if (comicContent != null) registry.attachContent(comicContent!);
  }

  /// Owned by this service; runtime handles are closed before registry disposal.
  final SourceRegistry registry;
  @override
  void addListener(VoidCallback listener) => registry.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      registry.removeListener(listener);
  void notifyListeners() => registry.changed();
  final Directory _directory;
  final Future<void> Function(Directory) _removeDirectory;
  static Future<void> _deleteDirectory(Directory directory) async {
    await directory.delete(recursive: true);
  }

  final AppLog? log;
  final ComicContentRepository? comicContent;
  final _generations = <String, int>{};
  final SourceRuntimeFactory runtimeFactory;
  final SourceInteraction? interact;
  final SourceHostCall? composeImage;
  Map<String, SourceData> get _records => registry.records;
  final _plugins = <String, SourceInstance>{};
  Future<void> _mutations = Future.value();
  Future<void>? _closing;
  bool _closed = false;
  final _cancelled = Completer<void>();

  Future<void> reorder(List<String> ids) =>
      _serialize(() => registry.reorder(ids));

  List<InstalledSource> get installed => registry.installed;
  List<SourceExplore> get explore => registry.explore;
  List<SearchSource> get searchable => registry.searchable;
  List<CategorySource> get categorySources => registry.categorySources;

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
    await registry.restoreDisplays();
    for (final record in await registry.list()) {
      registry.remember(record);
      if (record.enabled) {
        try {
          await _load(record);
        } catch (error) {
          registry.setError(record.id, '$error');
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

  Future<SourceInstance> load(String id) => _serialize(() async {
    final record = _records[id];
    if (record == null) {
      throw const SourceException('notFound', 'Source is not installed');
    }
    if (!record.enabled) {
      throw const SourceException('disabled', 'Source is disabled');
    }
    try {
      final result = await _load(record);
      registry.setError(id, null);
      notifyListeners();
      return result;
    } catch (error) {
      registry.setError(id, '$error');
      notifyListeners();
      rethrow;
    }
  });

  Future<SourceInstance> _load(SourceData record) async {
    final existing = _plugins[record.id];
    if (existing != null && !existing.isClosed) return existing;
    try {
      final script = await _script(record.scriptName).readAsString();
      final manifest = parseSourceManifest(script);
      if (jsonEncode(manifest.json) != record.manifestJson) {
        throw const SourceException(
          'invalidManifest',
          'Installed manifest does not match script',
        );
      }
      final plugin = await _create(manifest, script);
      await registry.retainDisplay(
        record.id,
        Map<String, Object?>.from(plugin.description['display'] as Map),
      );
      registry.describe(record.id, plugin.description);
      return _plugins[record.id] = plugin;
    } catch (error, stack) {
      // One observation point for restore, explicit loading, install and enable.
      log?.record(
        LogLevel.warning,
        'source',
        'load_failed',
        sourceId: record.id,
        reference: log?.reference(record.id),
        error: error,
        stack: stack,
      );
      rethrow;
    }
  }

  Future<SourceInstance> _create(SourceManifest manifest, String script) {
    final generation = _generations.update(
      manifest.id,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    final snapshots = comicContent ?? registry.content;
    return SourceInstance.create(
      manifest,
      script,
      store: registry.store,
      secrets: registry.secrets,
      cookies: PersistCookieJar(
        storage: FileStorage(_cookies(manifest.id).path),
      ),
      runtimeFactory: runtimeFactory,
      interact: interact == null
          ? null
          : (id, args, cancelled) =>
                interact!(id, args, Future.any([cancelled, _cancelled.future])),
      composeImage: composeImage,
      log: log,
      nextRequestSequence: snapshots?.beginRequest,
      onResult: snapshots == null
          ? null
          : (method, result, sequence) async {
              if (_closed || _generations[manifest.id] != generation) return;
              await snapshots.observeResult(
                manifest.id,
                method,
                result,
                sequence,
              );
            },
    );
  }

  Future<List<Map<String, Object?>>> settings(String id) =>
      _serialize(() async {
        final record = _records[id];
        if (record == null || !record.enabled) {
          throw const SourceException('notFound', 'Source is not available');
        }
        return _settings(await _load(record));
      });

  Future<List<Map<String, Object?>>> _settings(SourceInstance instance) async {
    final settings = await instance.settings();
    instance.configureSettings(settings);
    return settings;
  }

  static const galleryUnitId = '__gallery__';

  Future<Uint8List?> cover(ComicSummary summary) async {
    if (summary.coverUrl == null || summary.coverUrl!.isEmpty) return null;
    return (await load(summary.sourceId)).readCover(summary.coverUrl!);
  }

  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    final gallery = chapterId == galleryUnitId;
    final data = await (await load(comic.source)).call(
      gallery ? 'getGallery' : 'getChapter',
      {'comicId': comic.id, if (!gallery) 'chapterId': chapterId},
    ) as Map;
    return _SourceChapter(this, comic, chapterId, data);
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
    late final Map<String, Object?> displayDeclaration;
    try {
      validateSourceDescription(probe.description);
      displayDeclaration = Map<String, Object?>.from(
        probe.description['display'] as Map,
      );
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
      await registry.save(record);
    } catch (_) {
      await file.delete();
      rethrow;
    }
    _generations.update(id, (value) => value + 1, ifAbsent: () => 1);
    await _plugins.remove(id)?.close();
    registry.clearDescription(id);
    registry.remember(record);
    await registry.retainDisplay(id, displayDeclaration);
    registry.setError(id, null);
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
        registry.setError(id, '$error');
      }
    }
    notifyListeners();
  });

  Future<void> setEnabled(String id, bool enabled) => _serialize(() async {
    final record = _records[id];
    if (record == null) {
      throw const SourceException('notFound', 'Source is not installed');
    }
    await registry.setEnabled(id, enabled);
    registry.remember(record.copyWith(enabled: enabled));
    _generations.update(id, (value) => value + 1, ifAbsent: () => 1);
    await _plugins.remove(id)?.close();
    registry.clearDescription(id);
    registry.setError(id, null);
    if (enabled) {
      try {
        await _load(_records[id]!);
      } catch (error) {
        registry.setError(id, '$error');
      }
    }
    notifyListeners();
  });

  Future<void> remove(String id) => _serialize(() async {
    final record = _records[id];
    if (record == null) return;
    _generations.update(id, (value) => value + 1, ifAbsent: () => 1);
    await _plugins.remove(id)?.close();
    registry.clearDescription(id);
    // Keep credentials and the registry intact if cookie cleanup fails.
    final cookies = _cookies(id);
    if (await cookies.exists()) await _removeDirectory(cookies);
    await registry.removeSecrets(id);
    await registry.remove(id);
    registry.forget(id);
    registry.setError(id, null);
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
        final settings = await _settings(plugin);
        if (values.isEmpty) return;
        final savedValues = await registry.saveDeclaredSettings(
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
          registry.settingsChanged(id);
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
      final settings = await _settings(plugin);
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
    await registration.plugin.openWebView({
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
      final settings = await _settings(plugin);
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
      if (!_closed && _records.containsKey(id)) registry.settingsChanged(id);
    }
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    _closed = true;
    _cancelled.complete();
    try {
      await _mutations;
      await registry.filtersSaved.catchError((Object _) {});
      await Future.wait(_plugins.values.map((plugin) => plugin.close()));
    } finally {
      _plugins.clear();
      registry.dispose();
    }
  }
}

class _SourceChapter implements ChapterContent {
  _SourceChapter(this._catalog, this._comic, this._chapterId, Map data)
    : title = data['title'] as String,
      _pages = [
        for (final page in data['pages'] as List)
          Map<String, Object?>.from(page as Map),
      ];
  final SourceRepository _catalog;
  final ComicIdentity _comic;
  final String _chapterId;
  final List<Map<String, Object?>> _pages;
  @override
  final String title;
  @override
  int get pageCount => _pages.length;
  @override
  Future<Uint8List> readPage(int index) async {
    RangeError.checkValidIndex(index, _pages, 'index');
    return (await _catalog.load(_comic.source)).readImage({
      'comicId': _comic.id,
      if (_chapterId != SourceRepository.galleryUnitId) 'chapterId': _chapterId,
      'pageIndex': index,
      'page': _pages[index],
    });
  }
}
