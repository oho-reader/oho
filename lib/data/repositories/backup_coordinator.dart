import 'dart:typed_data';

import 'package:oho/data/repositories/backup_repository.dart';

class BackupRestoreResult {
  const BackupRestoreResult({this.refreshErrors = const []});

  final List<Object> refreshErrors;
}

/// Orders storage replacement and live-state refresh without owning resources.
class BackupCoordinator {
  BackupCoordinator(
    this._repository, {
    required this._waitForPendingSaves,
    required this._restoreSourceDisplays,
    required this._reloadSettings,
    required this._invalidateLazySettings,
    this._pruneImageFavorites,
  });

  final Future<void> Function()? _pruneImageFavorites;
  final BackupRepository _repository;
  final Future<void> Function() _waitForPendingSaves;
  final Future<void> Function() _restoreSourceDisplays;
  final Future<void> Function() _reloadSettings;
  final void Function() _invalidateLazySettings;

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
    String? password,
  }) async {
    await _waitForPendingSaves();
    return _repository.export(
      kind,
      comicKeys: comicKeys,
      listIds: listIds,
      password: password,
    );
  }

  Future<BackupRestoreResult> restore(
    BackupInspection backup, {
    required bool replace,
  }) async {
    await _waitForPendingSaves();
    await _repository.restore(backup, replace: replace);
    final errors = <Object>[];
    try {
      await _pruneImageFavorites?.call();
    } catch (error) {
      errors.add(error);
    }
    try {
      await _restoreSourceDisplays();
    } catch (error) {
      errors.add(error);
    }
    if (replace && backup.kind == BackupKind.app) {
      try {
        await _reloadSettings();
      } catch (error) {
        errors.add(error);
      } finally {
        _invalidateLazySettings();
      }
    }
    return BackupRestoreResult(refreshErrors: List.unmodifiable(errors));
  }
}
