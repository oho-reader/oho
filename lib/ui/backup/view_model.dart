import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/backup.dart';
import 'package:oho/ui/favorites/providers.dart';

final backupViewModelProvider =
    NotifierProvider.autoDispose<BackupViewModel, String?>(
      BackupViewModel.new,
      dependencies: [backupRepositoryProvider, favoriteViewProvider],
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

  Future<void> _flush() async {
    await Future.wait([
      ref.read(themePreferencesProvider).saved,
      ref.read(homePreferencesProvider).saved,
      ref.read(comicCardPreferencesProvider).saved,
      ref.read(readerPreferencesProvider).saved,
      if (ref.exists(searchCatalogProvider))
        (await ref.read(searchCatalogProvider.future))?.saved ??
            Future<void>.value(),
      if (ref.exists(categoryCatalogProvider))
        (await ref.read(categoryCatalogProvider.future))?.saved ??
            Future<void>.value(),
      if (ref.exists(exploreCatalogProvider))
        (await ref.read(exploreCatalogProvider.future))?.saved ??
            Future<void>.value(),
      if (ref.exists(searchFilterPreferencesProvider))
        (await ref.read(searchFilterPreferencesProvider.future)).saved,
    ]);
  }

  Future<Uint8List> export(
    BackupKind kind, {
    Set<String>? comicKeys,
    Set<int>? listIds,
  }) => _run('正在生成备份…', () async {
    await _flush();
    return ref
        .read(backupRepositoryProvider)
        .export(kind, comicKeys: comicKeys, listIds: listIds);
  });

  Future<BackupInspection> inspect(Stream<List<int>> stream, BackupKind kind) =>
      _run(
        '正在校验备份…',
        () =>
            ref.read(backupRepositoryProvider).inspect(stream, expected: kind),
      );

  Future<String?> restore(BackupInspection backup, {required bool replace}) =>
      _run<String?>('正在恢复…', () async {
        await _flush();
        await ref
            .read(backupRepositoryProvider)
            .restore(backup, replace: replace);
        ref.invalidate(favoriteViewProvider);
        if (replace && backup.kind == BackupKind.app) {
          try {
            await Future.wait([
              ref.read(themePreferencesProvider).reload(),
              ref.read(homePreferencesProvider).reload(),
              ref.read(comicCardPreferencesProvider).reload(),
              ref.read(readerPreferencesProvider).reload(),
              ref.read(downloadsProvider)?.reloadPreferences() ??
                  Future<void>.value(),
              ref.read(tagTranslationProvider)?.reloadPreference() ??
                  Future<void>.value(),
            ]);
          } catch (error) {
            return '数据已恢复，但部分设置刷新失败，请重启应用：$error';
          } finally {
            ref.invalidate(searchFilterPreferencesProvider);
            ref.invalidate(searchCatalogProvider);
            ref.invalidate(categoryCatalogProvider);
            ref.invalidate(exploreCatalogProvider);
          }
        }
        return null;
      });
}
