import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/backup.dart';

final backupCoordinatorProvider = Provider<BackupCoordinator>(
  (ref) => BackupCoordinator(ref.watch(backupRepositoryProvider), ref),
  dependencies: [backupRepositoryProvider, sourceCatalogProvider],
);

class BackupRestoreResult {
  const BackupRestoreResult({this.settingsRefreshError});

  final Object? settingsRefreshError;
}

/// Coordinates portable settings without taking ownership of their models.
class BackupCoordinator {
  BackupCoordinator(this._repository, this._ref);

  final BackupRepository _repository;
  final Ref _ref;

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
  }) async {
    await _drainSaves();
    return _repository.export(kind, comicKeys: comicKeys, listIds: listIds);
  }

  Future<BackupRestoreResult> restore(
    BackupInspection backup, {
    required bool replace,
  }) async {
    await _drainSaves();
    await _repository.restore(backup, replace: replace);
    await _ref.read(sourceCatalogProvider)?.registry.restoreDisplays();
    if (!replace || backup.kind != BackupKind.app) {
      return const BackupRestoreResult();
    }
    try {
      await Future.wait([
        _ref.read(themePreferencesProvider).reload(),
        _ref.read(homePreferencesProvider).reload(),
        _ref.read(comicCardPreferencesProvider).reload(),
        _ref.read(readerPreferencesProvider).reload(),
        _ref.read(downloadsProvider)?.reloadPreferences() ??
            Future<void>.value(),
        _ref.read(tagTranslationProvider)?.reloadPreference() ??
            Future<void>.value(),
      ]);
      return const BackupRestoreResult();
    } catch (error) {
      return BackupRestoreResult(settingsRefreshError: error);
    } finally {
      // Replacement models stay lazy. Their providers retain cleanup and
      // late-result protection, including when existing consumers rebuild.
      _ref.invalidate(searchFilterPreferencesProvider);
      _ref.invalidate(commentFilterPreferencesProvider);
      _ref.invalidate(searchCatalogProvider);
      _ref.invalidate(categoryCatalogProvider);
      _ref.invalidate(exploreCatalogProvider);
    }
  }

  Future<void> _drainSaves() async {
    await Future.wait([
      _ref.read(themePreferencesProvider).saved,
      _ref.read(homePreferencesProvider).saved,
      _ref.read(comicCardPreferencesProvider).saved,
      _ref.read(readerPreferencesProvider).saved,
      if (_ref.exists(searchCatalogProvider))
        (await _ref.read(searchCatalogProvider.future))?.saved ??
            Future<void>.value(),
      if (_ref.exists(categoryCatalogProvider))
        (await _ref.read(categoryCatalogProvider.future))?.saved ??
            Future<void>.value(),
      if (_ref.exists(exploreCatalogProvider))
        (await _ref.read(exploreCatalogProvider.future))?.saved ??
            Future<void>.value(),
      if (_ref.exists(searchFilterPreferencesProvider))
        (await _ref.read(searchFilterPreferencesProvider.future)).saved,
      if (_ref.exists(commentFilterPreferencesProvider))
        (await _ref.read(commentFilterPreferencesProvider.future)).saved,
    ]);
  }
}
