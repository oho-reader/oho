import 'dart:typed_data';

import 'package:oho/data/repositories/backup_repository.dart';

class BackupRestoreResult {
  const BackupRestoreResult({this.refreshErrors = const []});

  final List<Object> refreshErrors;
}

/// Coordinates non-preference post-restore actions around [BackupRepository].
/// Preference flushing, replacement, and live reload live in [PreferencesStore].
class BackupCoordinator {
  BackupCoordinator(
    this._repository, {
    this._waitForPendingSaves,
    required this._restoreSourceDisplays,
    this._pruneImageFavorites,
    this._invalidateAfterRestore,
  });

  final BackupRepository _repository;
  final Future<void> Function()? _waitForPendingSaves;
  final Future<void> Function() _restoreSourceDisplays;
  final Future<void> Function()? _pruneImageFavorites;
  final void Function()? _invalidateAfterRestore;

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
    String? password,
  }) async {
    await _waitForPendingSaves?.call();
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
    await _waitForPendingSaves?.call();
    final preferenceErrors = await _repository.restore(
      backup,
      replace: replace,
    );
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
    errors.addAll(preferenceErrors);
    if (replace && backup.kind == BackupKind.app) {
      _invalidateAfterRestore?.call();
    }
    return BackupRestoreResult(refreshErrors: List.unmodifiable(errors));
  }
}
