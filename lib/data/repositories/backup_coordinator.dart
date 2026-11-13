import 'dart:typed_data';

import 'package:oho/data/repositories/backup_repository.dart';

class BackupRestoreResult {
  const BackupRestoreResult({this.settingsRefreshError});

  final Object? settingsRefreshError;
}

/// Orders storage replacement and live-state refresh without owning resources.
class BackupCoordinator {
  BackupCoordinator(
    this._repository, {
    required this._waitForPendingSaves,
    required this._restoreSourceDisplays,
    required this._reloadSettings,
    required this._invalidateLazySettings,
  });

  final BackupRepository _repository;
  final Future<void> Function() _waitForPendingSaves;
  final Future<void> Function() _restoreSourceDisplays;
  final Future<void> Function() _reloadSettings;
  final void Function() _invalidateLazySettings;

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
  }) async {
    await _waitForPendingSaves();
    return _repository.export(kind, comicKeys: comicKeys, listIds: listIds);
  }

  Future<BackupRestoreResult> restore(
    BackupInspection backup, {
    required bool replace,
  }) async {
    await _waitForPendingSaves();
    await _repository.restore(backup, replace: replace);
    await _restoreSourceDisplays();
    if (!replace || backup.kind != BackupKind.app) {
      return const BackupRestoreResult();
    }
    try {
      await _reloadSettings();
      return const BackupRestoreResult();
    } catch (error) {
      return BackupRestoreResult(settingsRefreshError: error);
    } finally {
      _invalidateLazySettings();
    }
  }
}
