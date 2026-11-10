import 'package:oho/data/repositories/comics/repository.dart';

import 'dart:async';

import 'package:oho/data/repositories/comics/chapter_directory.dart';
import 'package:oho/domain/chapter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

final downloadsViewModelProvider = Provider.autoDispose
    .family<DownloadsViewModel?, ComicSummary?>((ref, comic) {
      final repository = ref.watch(downloadsProvider);
      if (repository == null) return null;
      final model = DownloadsViewModel(repository, comic);
      ref.onDispose(model.dispose);
      return model;
    }, dependencies: [downloadsProvider]);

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
  late Map<String, DownloadTask> pending;
  String? get error => repository.error;
  bool get networkAllowed => repository.networkAllowed;
  bool get wifiOnly => repository.wifiOnly;
  void _changed() {
    _rebuild();
    notifyListeners();
  }

  void _rebuild() {
    tasks = repository.tasks
        .where(
          (task) =>
              comic == null ||
              task.content.comic.identity.key == comic!.identity.key,
        )
        .toList();
    contents = tasks.map((task) => task.content).toList();
    groups = <String, List<ChapterDownloadInfo>>{};
    for (final content in contents) {
      groups.putIfAbsent(content.comic.identity.key, () => []).add(content);
    }
    comicGroups = groups.values.toList();
    pending = {for (final task in tasks) task.id: task};
  }

  Future<void> controlAll(bool pause) async {
    for (final task in List<DownloadTask>.of(tasks)) {
      if (pause &&
          (task.state == DownloadState.queued ||
              task.state == DownloadState.downloading)) {
        await repository.pause(task.id);
      } else if (!pause &&
          (task.state == DownloadState.paused ||
              task.state == DownloadState.failed)) {
        await repository.resume(task.id);
      }
    }
  }

  DownloadProgress progress(Iterable<ChapterDownloadInfo> contents) =>
      DownloadProgress(contents.map((content) => pending[content.id]!));

  Future<void> controlComic(ComicIdentity identity, bool pause) =>
      repository.controlComic(identity, pause: pause);

  Future<void> reorderComics(int oldIndex, int newIndex) {
    final keys = comicGroups
        .map((group) => group.first.comic.identity.key)
        .toList();
    keys.insert(newIndex, keys.removeAt(oldIndex));
    return repository.reorderComics(keys);
  }

  Future<void> reorderChapters(int oldIndex, int newIndex) {
    final ids = contents.map((content) => content.id).toList();
    ids.insert(newIndex, ids.removeAt(oldIndex));
    return repository.reorderChapters(comic!.identity, ids);
  }

  Future<void> pause(String id) => repository.pause(id);
  Future<void> resume(String id) => repository.resume(id);
  Future<void> cancel(String id) => repository.cancel(id);
  @override
  void dispose() {
    repository.queue.removeListener(_changed);
    super.dispose();
  }
}

class ChapterDownloadsViewModel extends ChangeNotifier {
  ChapterDownloadsViewModel(this.comic, this.directory, this.downloads) {
    downloads.queue.addListener(_changed);
    unawaited(load());
  }
  static Future<void> enqueueGallery(
    DownloadRepository downloads,
    ComicSummary comic,
  ) => downloads.enqueue(comic, [
    ChapterInfo(
      id: ComicRepository.galleryUnitId,
      title: comic.title,
      order: 0,
    ),
  ]);
  final ComicSummary comic;
  final ChapterDirectory directory;
  final DownloadRepository downloads;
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
    } catch (failure) {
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
      await downloads.enqueue(comic, selectedChapters);
      return true;
    } catch (failure) {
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
