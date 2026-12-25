import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/remote_source_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/remote_source.dart';

final sourcesViewModelProvider = Provider.autoDispose<SourcesViewModel>(
  (ref) => SourcesViewModel(
    ref.watch(sourceRepositoryProvider),
    ref.watch(downloadRepositoryProvider),
    ref.watch(remoteSourceRepositoryProvider),
  ),
  dependencies: [
    sourceRepositoryProvider,
    downloadRepositoryProvider,
    remoteSourceRepositoryProvider,
  ],
);

class SourcesViewModel {
  SourcesViewModel(this.catalog, this.downloads, [this.remoteCatalog]);
  final SourceRepository? catalog;
  final DownloadRepository? downloads;
  final RemoteSourceRepository? remoteCatalog;
  Future<SourceImport> prepareImport(String name, Stream<List<int>> bytes) =>
      SourceImport.read(name, bytes);
  Future<void> install(SourceImport candidate, {required bool replace}) async =>
      catalog?.install(candidate, replace: replace);
  Future<void> remove(String id) async {
    await downloads?.cancelSource(id);
    await catalog?.remove(id);
  }

  Future<void> setEnabled(String id, bool enabled) async =>
      catalog?.setEnabled(id, enabled);
  Future<void> reorder(List<String> ids) async => catalog?.reorder(ids);

  Map<String, RemoteSourceEntry> availableUpdates() =>
      remoteCatalog?.availableUpdates() ?? const {};
  Future<void> checkForUpdates() async => remoteCatalog?.refreshAll();
  Future<void> updateSource(String id) async => remoteCatalog?.updateSource(id);
  Future<int> updateAll() async => await remoteCatalog?.updateAll() ?? 0;
}

class SourceSettingsSnapshot {
  const SourceSettingsSnapshot(this.settings, this.values);
  final List<Map<String, Object?>> settings;
  final Map<String, Object?> values;
  List<Map<String, Object?>> get visible {
    final logins = settings.where((item) => item['role'] == 'login').toList();
    final formKeys = {
      for (final login in logins) ...login['form'] as List? ?? const [],
    };
    return [
      for (final item in settings)
        if (item['role'] == null && !formKeys.contains(item['key'])) item,
      ...logins.where((login) => login['loggedIn'] != true),
      if (logins.any((login) => login['loggedIn'] == true))
        ...settings.where((item) => item['role'] == 'logout'),
    ];
  }
}

/// Credentials are method-local and never retained in presentation state.
class SourceSettingsViewModel {
  SourceSettingsViewModel(this.catalog, this.sourceId);
  final SourceRepository catalog;
  final String sourceId;
  Future<SourceSettingsSnapshot> load() async {
    final plugin = await catalog.load(sourceId);
    final settings = await catalog.settings(sourceId);
    final values = <String, Object?>{};
    final formKeys = {
      for (final item in settings)
        if (item['role'] == 'login') ...item['form'] as List? ?? const [],
    };
    for (final item in settings) {
      final key = item['key']! as String;
      if (item['type'] == 'button' ||
          item['type'] == 'text' ||
          formKeys.contains(key)) {
        continue;
      }
      values[key] = await plugin.settingValue(key);
    }
    return SourceSettingsSnapshot(settings, values);
  }

  Future<void> save(String key, Object? value) =>
      catalog.setSetting(sourceId, key, value);
  Future<Object?> action(String key) => catalog.runAction(sourceId, key);
  Future<void> openRegistration() => catalog.openRegistration(sourceId);
  Future<({bool loggedIn, String? message})> login(
    String action,
    Map<String, String> values,
  ) async {
    final result = await catalog.runAction(sourceId, action, values: values);
    final settings = await catalog.settings(sourceId);
    return (
      loggedIn: settings.any(
        (item) => item['role'] == 'login' && item['loggedIn'] == true,
      ),
      message: result is Map ? result['message'] as String? : null,
    );
  }
}
