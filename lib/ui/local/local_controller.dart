import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/comics/comics.dart';
import '../../services/comics/local.dart';
import '../../services/import/directory.dart';

final localComicsProvider = StreamProvider.autoDispose<List<LocalComic>>((ref) {
  final catalog = ref.watch(localCatalogProvider);
  return catalog?.model.watch() ?? Stream.value(const []);
});

final localControllerProvider =
    NotifierProvider.autoDispose<LocalController, String?>(LocalController.new);

class LocalController extends Notifier<String?> {
  @override
  String? build() => null;

  void retry() => ref.invalidate(localComicsProvider);

  Future<void> importArchive(String name, Stream<List<int>> contents) async {
    if (state != null) return;
    final catalog = ref.read(localCatalogProvider);
    if (catalog == null) return;
    state = '正在导入…';
    try {
      await catalog.importArchive(name, contents);
    } finally {
      if (ref.mounted) state = null;
    }
  }

  Future<void> importDirectory(
    ImportEntry entry,
    LocalDirectoryImport type,
  ) async {
    if (state != null) return;
    final catalog = ref.read(localCatalogProvider);
    if (catalog == null) return;
    state = '正在导入…';
    try {
      await catalog.importDirectoryEntry(entry, type);
    } finally {
      if (ref.mounted) state = null;
    }
  }

  Future<void> delete(Set<String> ids) async {
    try {
      await ref.read(localCatalogProvider)?.delete(ids);
    } catch (error) {
      throw StateError('删除或文件清理失败，残留文件将在下次启动时重试清理：$error');
    }
  }
}
