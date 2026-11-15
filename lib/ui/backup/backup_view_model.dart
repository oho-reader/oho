import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/ui/backup/backup_providers.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/backup_repository.dart';
import 'package:oho/ui/favorites/favorite_providers.dart';

final backupViewModelProvider =
    NotifierProvider.autoDispose<BackupViewModel, String?>(
      BackupViewModel.new,
      dependencies: [
        backupCoordinatorProvider,
        backupRepositoryProvider,
        favoriteViewProvider,
      ],
    );

class BackupViewModel extends Notifier<String?> {
  @override
  String? build() => null;

  Future<T> _run<T>(String message, Future<T> Function() action) async {
    if (state != null) throw StateError('已有备份操作正在进行');
    final keep = ref.keepAlive();
    state = message;
    try {
      return await action();
    } finally {
      if (ref.mounted) state = null;
      keep.close();
    }
  }

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
    String? password,
  }) => _run(
    '正在生成备份…',
    () => ref
        .read(backupCoordinatorProvider)
        .export(
          kind,
          comicKeys: comicKeys,
          listIds: listIds,
          password: password,
        ),
  );

  Future<BackupInspection> inspect(
    Stream<List<int>> stream,
    BackupKind kind, {
    Future<String?> Function()? requestPassword,
  }) => _run(
    '正在校验备份…',
    () => ref
        .read(backupRepositoryProvider)
        .inspect(stream, expected: kind, requestPassword: requestPassword),
  );

  Future<String?> restore(BackupInspection backup, {required bool replace}) =>
      _run<String?>('正在恢复…', () async {
        final result = await ref
            .read(backupCoordinatorProvider)
            .restore(backup, replace: replace);
        ref.invalidate(favoriteViewProvider);
        final errors = result.refreshErrors;
        return errors.isEmpty
            ? null
            : '数据已恢复，但部分状态刷新失败，请重启应用：${errors.join('; ')}';
      });
}
