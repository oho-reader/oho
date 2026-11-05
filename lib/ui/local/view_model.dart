import 'package:oho/ui/core/comics/state.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/files.dart';

final localViewModelProvider =
    NotifierProvider.autoDispose<LocalViewModel, String?>(LocalViewModel.new);

class LocalViewModel extends Notifier<String?> {
  @override
  String? build() => null;

  void retry() => ref.invalidate(localComicsProvider);

  Future<void> importArchive(String name, Stream<List<int>> contents) async {
    if (state != null) return;
    final catalog = ref.read(localCatalogProvider);
    if (catalog == null) return;
    final keepAlive = ref.keepAlive();
    state = '正在导入…';
    try {
      await catalog.importArchive(name, contents);
    } finally {
      if (ref.mounted) state = null;
      keepAlive.close();
    }
  }

  Future<void> importDirectory(
    ImportEntry entry,
    LocalDirectoryImport type,
  ) async {
    if (state != null) return;
    final catalog = ref.read(localCatalogProvider);
    if (catalog == null) return;
    final keepAlive = ref.keepAlive();
    state = '正在导入…';
    try {
      await catalog.importDirectoryEntry(entry, type);
    } finally {
      if (ref.mounted) state = null;
      keepAlive.close();
    }
  }

  Future<void> delete(Set<String> ids) async {
    try {
      await ref.read(downloadsProvider)?.deleteChapters(ids);
      await ref.read(localCatalogProvider)?.delete(ids);
    } catch (error) {
      throw StateError('删除或文件清理失败，残留文件将在下次启动时重试清理：$error');
    }
  }
}
