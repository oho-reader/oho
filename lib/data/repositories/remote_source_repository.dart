import 'package:flutter/foundation.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/sources/remote_catalog.dart';
import 'package:oho/data/stores/source_repositories_store.dart';
import 'package:oho/domain/remote_source.dart';
import 'package:oho/domain/source.dart';

class RemoteSourceRepository extends ChangeNotifier {
  RemoteSourceRepository(
    this._store,
    this._sources, {
    RemoteSourceCatalogClient? client,
    this.log,
  }) : _client = client ?? RemoteSourceCatalogClient();

  final SourceRepositoriesStore _store;
  final SourceRepository _sources;
  final RemoteSourceCatalogClient _client;
  final AppLog? log;

  final List<SourceRepositoryConfig> _repositories = [];
  final Map<String, RemoteSourceIndex> _indexes = {};
  final Map<String, String> _errors = {};
  bool _checking = false;
  bool _closed = false;

  List<SourceRepositoryConfig> get repositories =>
      List.unmodifiable(_repositories);
  Map<String, RemoteSourceIndex> get indexes => Map.unmodifiable(_indexes);
  Map<String, String> get errors => Map.unmodifiable(_errors);
  bool get checking => _checking;

  Future<void> initialize() async {
    final saved = await _store.list();
    _repositories
      ..clear()
      ..addAll(saved);
    notifyListeners();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _client.close();
  }

  Future<RemoteSourceIndex> previewRepository(String rawUrl) =>
      _client.fetchIndex(rawUrl);

  Future<void> addRepository(RemoteSourceIndex index) async {
    final existingIndex = _repositories.indexWhere((r) => r.url == index.url);
    final config = SourceRepositoryConfig(
      url: index.url,
      name: index.name,
      description: index.description,
      homepage: index.homepage,
      addedAt: existingIndex >= 0
          ? _repositories[existingIndex].addedAt
          : DateTime.now().toUtc().millisecondsSinceEpoch,
    );
    await _store.save(config);
    if (existingIndex >= 0) {
      _repositories[existingIndex] = config;
    } else {
      _repositories.add(config);
    }
    _indexes[index.url] = index;
    _errors.remove(index.url);
    notifyListeners();
    log?.info('source', 'Added source repository ${config.name}');
  }

  Future<void> removeRepository(String url) async {
    await _store.remove(url);
    _repositories.removeWhere((r) => r.url == url);
    _indexes.remove(url);
    _errors.remove(url);
    notifyListeners();
    log?.info('source', 'Removed source repository $url');
  }

  Future<void> refresh(String url) async {
    try {
      final index = await _client.fetchIndex(url);
      _indexes[url] = index;
      _errors.remove(url);
      final existingIndex = _repositories.indexWhere((r) => r.url == url);
      if (existingIndex >= 0) {
        final updated = _repositories[existingIndex].copyWith(
          name: index.name,
          description: index.description,
          clearDescription: index.description == null,
          homepage: index.homepage,
          clearHomepage: index.homepage == null,
        );
        _repositories[existingIndex] = updated;
        await _store.save(updated);
      }
    } catch (error, stack) {
      _errors[url] = '$error';
      log?.error(
        'source',
        'Refresh source repository failed',
        error: error,
        stack: stack,
        fields: {'url': url},
      );
    }
    notifyListeners();
  }

  Future<void> refreshAll() async {
    if (_checking || _repositories.isEmpty) return;
    _checking = true;
    notifyListeners();
    try {
      final urls = _repositories.map((r) => r.url).toList();
      await Future.wait(urls.map(refresh));
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  /// Returns updatable entries matched strictly against each installed source's
  /// recorded origin repository URL.
  Map<String, RemoteSourceEntry> availableUpdates() {
    final updates = <String, RemoteSourceEntry>{};
    for (final installed in _sources.installed) {
      final origin = installed.repositoryUrl;
      if (origin == null) continue;
      final index = _indexes[origin];
      if (index == null) continue;
      for (final entry in index.sources) {
        if (entry.id == installed.manifest.id &&
            entry.isCompatible &&
            isNewerVersion(entry.version, installed.manifest.version)) {
          updates[installed.manifest.id] = entry;
          break;
        }
      }
    }
    return updates;
  }

  RemoteSourceStatus statusOf(RemoteSourceEntry entry) {
    if (!entry.isCompatible) return RemoteSourceStatus.incompatible;
    final installed = _installedById(entry.id);
    if (installed == null) return RemoteSourceStatus.notInstalled;
    if (isNewerVersion(entry.version, installed.manifest.version)) {
      return RemoteSourceStatus.updatable;
    }
    return RemoteSourceStatus.installed;
  }

  bool isSameOriginUpdate(RemoteSourceEntry entry) {
    final installed = _installedById(entry.id);
    if (installed == null) return false;
    return installed.repositoryUrl == entry.repositoryUrl &&
        entry.isCompatible &&
        isNewerVersion(entry.version, installed.manifest.version);
  }

  InstalledSource? _installedById(String id) {
    for (final source in _sources.installed) {
      if (source.manifest.id == id) return source;
    }
    return null;
  }

  Future<void> installEntry(
    RemoteSourceEntry entry, {
    required bool replace,
  }) async {
    final downloaded = await _client.downloadSource(entry);
    final candidate = SourceImport.fromValidated(
      downloaded.script,
      downloaded.manifest,
    );
    await _sources.install(
      candidate,
      replace: replace,
      repositoryUrl: entry.repositoryUrl,
    );
    notifyListeners();
  }

  Future<void> updateSource(String sourceId) async {
    final entry = availableUpdates()[sourceId];
    if (entry == null) return;
    await installEntry(entry, replace: true);
  }

  Future<int> updateAll() async {
    final updates = availableUpdates();
    var count = 0;
    for (final entry in updates.values) {
      await installEntry(entry, replace: true);
      count++;
    }
    return count;
  }

  Future<List<SourceRepositoryConfig>> exportBackups() => _store.list();

  Future<void> restoreBackups(
    List<SourceRepositoryConfig> backups, {
    required bool replace,
  }) async {
    final validated = backups
        .map((item) => SourceRepositoryConfig.fromJson(item.toJson()))
        .toList();
    if (validated.length > 200 ||
        validated.map((item) => item.url).toSet().length != validated.length) {
      throw const FormatException('无效的漫画源仓库备份');
    }
    if (replace) {
      await _store.replaceAll(validated);
      _repositories
        ..clear()
        ..addAll(validated);
      _indexes.removeWhere((url, _) => !_repositories.any((r) => r.url == url));
      _errors.removeWhere((url, _) => !_repositories.any((r) => r.url == url));
    } else {
      final existingUrls = _repositories.map((r) => r.url).toSet();
      for (final item in validated) {
        if (existingUrls.add(item.url)) {
          await _store.save(item);
          _repositories.add(item);
        }
      }
    }
    notifyListeners();
  }
}
