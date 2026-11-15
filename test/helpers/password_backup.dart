import 'dart:typed_data';

import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/data/services/backup_encryption.dart';
import 'package:oho/ui/backup/backup_view_model.dart';

/// Existing settings tests inspect and mutate the inner archive. Exercise the
/// password export first, then unwrap it for those legacy-format assertions.
class PasswordBackup {
  PasswordBackup(this.model);
  final BackupViewModel model;
  static const password = 'test-backup-password';

  Future<Uint8List> export(BackupKind kind) async {
    final bytes = await model.export(kind, password: password);
    return kind == BackupKind.app
        ? BackupEncryption.decrypt(bytes, password)
        : bytes;
  }

  Future<BackupInspection> inspect(Stream<List<int>> stream, BackupKind kind) =>
      model.inspect(stream, kind, requestPassword: () async => password);

  Future<String?> restore(BackupInspection backup, {required bool replace}) =>
      model.restore(backup, replace: replace);
}
