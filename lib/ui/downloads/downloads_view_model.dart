import 'dart:async';

import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/chapter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

final downloadsViewModelProvider = Provider.autoDispose
    .family<DownloadsViewModel?, ComicSummary?>((ref, comic) {
      final repository = ref.watch(downloadRepositoryProvider);
      if (repository == null) return null;
      final model = DownloadsViewModel(repository, comic);
      ref.onDispose(model.dispose);
      return model;
    }, dependencies: [downloadRepositoryProvider]);

class DownloadsViewModel extends ChangeNotifier {
  DownloadsViewModel(this.repository, this.comic) {
    _rebuild();
    repository.queue.addListener(_changed);
  }
  final DownloadRepository repository;
  final ComicSummary? comic;
  late List<DownloadTask> tasks;
  late List<ChapterDownloadInfo> contents;
  late Map<String, List<ChapterDownloadInfo>> groups;
  late List<List<ChapterDownloadInfo>> comicGroups;
  late Map<String, DownloadTask> tasksById;
  List<String>? _pendingOrder;
  bool _disposed = false;
  bool get reordering => _pendingOrder != null;
  String? get error => repository.error;
  bool get networkAllowed => repository.networkAllowed;
  bool get wifiOnly => repository.wifiOnly;
  void _changed() {
    if (_disposed) return;
    _rebuild();
    notifyListeners();
  }

  Future<void> reorder(List<String> ids) async {
    if (reordering) return;
    _pendingOrder = List.of(ids);
    _changed();
    try {
      final scope = comic;
      if (scope == null) {
        await repository.reorderComics(ids);
      } else {
        await repository.reorderChapters(scope.identity, ids);
      }
    } finally {
      _pendingOrder = null;
      _changed();
    }
  }

  void _rebuild() {
    tasks = repository.tasks
        .where(
          (task) =>
              comic == null ||
              task.content.comic.identity.key == comic!.identity.key,
        )
        .toList();
    final pending = _pendingOrder;
    if (comic != null && pending != null) {
      final remaining = {for (final task in tasks) task.id: task};
      tasks = [
        for (final id in pending) ?remaining.remove(id),
        ...remaining.values,
      ];
    }
    contents = tasks.map((task) => task.content).toList();
    groups = <String, List<ChapterDownloadInfo>>{};
    for (final content in contents) {
      groups.putIfAbsent(content.comic.identity.key, () => []).add(content);
    }
    if (comic == null && pending != null) {
      final remaining = Map.of(groups);
      comicGroups = [
        for (final key in pending) ?remaining.remove(key),
        ...remaining.values,
      ];
    } else {
      comicGroups = groups.values.toList();
    }
    tasksById = {for (final task in tasks) task.id: task};
  }

  Future<void> controlAll(bool pause) {
    final scope = comic;
    if (scope != null) {
      return repository.controlComic(scope.identity, pause: pause);
    }
    return pause ? repository.pause() : repository.resume();
  }

  DownloadProgress progress(List<ChapterDownloadInfo> contents) =>
      DownloadProgress(contents.map((content) => tasksById[content.id]!));

  Future<void> controlComic(ComicIdentity identity, bool pause) =>
      repository.controlComic(identity, pause: pause);

  Future<void> cancelComic(ComicIdentity identity) async {
    final ids = repository.tasks
        .where(
          (task) =>
              task.state != DownloadState.completed &&
              task.content.comic.identity.key == identity.key,
        )
        .map((task) => task.id)
        .toList();
    for (final id in ids) {
      await repository.cancel(id);
    }
  }

  Future<void> pause(String id) => repository.pause(id);
  Future<void> resume(String id) => repository.resume(id);
  Future<void> cancel(String id) => repository.cancel(id);
  @override
  void dispose() {
    _disposed = true;
    repository.queue.removeListener(_changed);
    super.dispose();
  }
}

class ChapterDownloadsViewModel extends ChangeNotifier {
  ChapterDownloadsViewModel(
    this.comic,
    this.directory,
    this.downloads, {
    this.cover,
  }) {
    downloads.queue.addListener(_changed);
    unawaited(load());
  }
  static Future<void> enqueueGallery(
    DownloadRepository downloads,
    ComicSummary comic, {
    Uint8List? cover,
  }) => downloads.enqueue(comic, [
    ChapterInfo(id: galleryChapterId, title: comic.title, order: 0),
  ], cover: cover);
  final ComicSummary comic;
  final ChapterDirectory directory;
  final DownloadRepository downloads;
  final Uint8List? cover;
  bool _disposed = false;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  void _change(VoidCallback action) {
    action();
    _changed();
  }

  final selected = <String>{};
  String? selectedGroup;
  bool hasSelectedGroup = false;
  String? get group =>
      hasSelectedGroup ? selectedGroup : directory.groups.keys.firstOrNull;
  List<ChapterInfo> get visible => directory.groupItems(group);
  bool loading = false;
  bool saving = false;
  Object? error;

  bool available(ChapterInfo chapter) =>
      !downloads.contains(comic.identity, chapter.id) &&
      !downloads.pending(comic.identity, chapter.id);

  Iterable<ChapterInfo> get selectedChapters => directory.items.where(
    (chapter) => selected.contains(chapter.id) && available(chapter),
  );

  Future<void> load() async {
    if (loading) return;
    _change(() {
      loading = true;
      error = null;
    });
    try {
      await directory.loadNext();
      if (!_disposed && directory.hasGroups) {
        await directory.loadAll();
      }
    } catch (failure, stack) {
      downloads.log?.failure(
        'download',
        'Load downloadable chapters failed',
        failure,
        stack,
        sourceId: comic.sourceId,
      );
      if (!_disposed) error = failure;
    } finally {
      if (!_disposed) _change(() => loading = false);
    }
  }

  Future<bool> save() async {
    if (saving) return false;
    saving = true;
    _changed();
    try {
      await downloads.enqueue(comic, selectedChapters, cover: cover);
      return true;
    } catch (failure, stack) {
      downloads.log?.failure(
        'download',
        'Queue selected chapters failed',
        failure,
        stack,
        sourceId: comic.sourceId,
      );
      if (!_disposed) {
        error = failure;
        saving = false;
        _changed();
      }
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    downloads.queue.removeListener(_changed);
    super.dispose();
  }
}
