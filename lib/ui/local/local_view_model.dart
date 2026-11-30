import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_export_coordinator.dart';
import 'package:oho/data/services/export_files.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';

final importConflictsProvider = Provider.autoDispose
    .family<Set<PlannedComic>, List<PlannedComic>>((ref, plans) {
      final ids =
          ref
              .watch(localComicsProvider)
              .asData
              ?.value
              .map((comic) => comic.id)
              .toSet() ??
          <String>{};
      return {
        for (final comic in plans)
          if (comic.error == null &&
              comic.metadata.stableId != null &&
              ids.contains(comic.metadata.stableId))
            comic,
      };
    });

final localViewModelProvider =
    NotifierProvider.autoDispose<LocalViewModel, String?>(
      LocalViewModel.new,
      dependencies: [comicExportProvider, appLogProvider],
    );

class LocalImportResult {
  const LocalImportResult(this.title, this.message);
  final String title;
  final String message;
}

class LocalViewModel extends Notifier<String?> {
  PreparedComicImport? _session;
  ImportCancellation? _cancellation;
  @override
  String? build() {
    ref.onDispose(() {
      _cancellation?.cancelled = true;
      final session = _session;
      if (session != null) unawaited(session.close());
    });
    return null;
  }

  void retry() => ref.invalidate(localComicsProvider);
  void cancel() {
    _cancellation?.cancelled = true;
    if (state != null) state = '正在取消，等待当前操作结束…';
  }

  Future<T> _run<T>(String label, Future<T> Function() action) async {
    final keep = ref.keepAlive();
    state = label;
    try {
      return await action();
    } finally {
      if (ref.mounted) state = null;
      keep.close();
    }
  }

  Future<List<PlannedComic>> prepare({
    ImportEntry? directory,
    String? name,
    Stream<List<int>>? contents,
    required bool multiple,
  }) => _run('正在扫描漫画结构…', () async {
    if (_session != null) throw StateError('已有导入正在进行');
    _cancellation = ImportCancellation();
    final catalog = ref.read(importedComicsRepositoryProvider);
    if (catalog == null) throw StateError('本地漫画尚未初始化');
    final session = await catalog.prepareImport(
      directory: directory,
      name: name,
      contents: contents,
      multiple: multiple,
      cancellation: _cancellation!,
    );
    _session = session;
    return session.comics;
  });

  Future<void> finishImport() async {
    final session = _session;
    _session = null;
    if (session != null) await session.close();
  }

  Future<List<LocalImportResult>> importSelected(
    List<PlannedComic> comics, {
    required bool replace,
  }) => _run('正在导入…', () async {
    final catalog = ref.read(importedComicsRepositoryProvider);
    if (catalog == null) throw StateError('本地漫画尚未初始化');
    final cancellation = _cancellation!;
    final results = <LocalImportResult>[];
    for (var i = 0; i < comics.length; i++) {
      if (cancellation.cancelled) break;
      final comic = comics[i];
      state = '正在导入 ${i + 1} / ${comics.length}：${comic.title}';
      try {
        final result = await catalog.importPlan(
          comic,
          cancellation: cancellation,
          replace: replace,
        );
        results.add(
          LocalImportResult(comic.title, result == null ? '已存在，跳过' : '导入成功'),
        );
      } catch (error) {
        results.add(LocalImportResult(comic.title, '失败：$error'));
        if (error is ImportCancelled) break;
      }
    }
    if (cancellation.cancelled) {
      results.add(const LocalImportResult('已取消', '未处理的漫画没有导入'));
    }
    return results;
  });

  Future<List<ComicExportItem>> exportSelection(Set<String> ids) =>
      ref.read(comicExportProvider).selected(ids);

  Future<({int saved, List<String> failed})> export(
    List<ComicExportItem> items,
    ExportFiles destination,
  ) => _run('正在导出…', () async {
    _cancellation = ImportCancellation();
    return ref
        .read(comicExportProvider)
        .exportTo(
          items,
          destination,
          _cancellation!,
          onProgress: (done, total) {
            if (ref.mounted) state = '正在导出 $done / $total';
          },
          onSaving: (title) {
            if (ref.mounted) state = '正在保存 $title…';
          },
        );
  });

  Future<bool> deleteChapters(
    ComicIdentity comic,
    Set<String> chapterIds,
  ) async {
    if (comic.source == 'local') {
      final catalog = ref.read(importedComicsRepositoryProvider);
      if (catalog == null) throw StateError('本地漫画尚未初始化');
      await catalog.deleteChapters(comic.id, chapterIds);
      return !(await catalog.list()).any((item) => item.id == comic.id);
    }
    final downloads = ref.read(downloadRepositoryProvider);
    if (downloads == null) throw StateError('下载尚未初始化');
    await downloads.deleteChapters({
      for (final content in downloads.forComic(comic))
        if (chapterIds.contains(content.chapter.id)) content.id,
    });
    return downloads.forComic(comic).isEmpty;
  }

  Future<void> delete(Set<String> ids) async {
    try {
      final downloads = ref.read(downloadRepositoryProvider);
      final chapterIds = <String>{
        for (final content in downloads?.chapters ?? [])
          if (ids.contains(content.id) ||
              ids.contains(content.comic.identity.key))
            content.id,
      };
      await downloads?.deleteChapters(chapterIds);
      await ref.read(importedComicsRepositoryProvider)?.delete(ids);
    } catch (error, stack) {
      ref
          .read(appLogProvider)
          .error(
            'local',
            'Delete local comics failed',
            error: error,
            stack: stack,
          );
      rethrow;
    }
  }
}
