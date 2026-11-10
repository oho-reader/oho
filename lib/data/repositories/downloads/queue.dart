import 'package:flutter/foundation.dart';
import 'package:oho/data/services/database/database.dart' as db;
import 'package:oho/data/services/database/downloads.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

// Body image URLs are not persisted: sources resolve them again on resume.
/// Single owner of the queue, offline metadata and observable download state.
class DownloadQueue extends ChangeNotifier {
  DownloadQueue(this._repository, {PreferencesStore? preferences})
    : _preferences = preferences ?? PreferencesStore();
  static const wifiKey = 'downloads.wifiOnly';
  static const concurrencyKey = 'downloads.concurrency';
  static const defaultConcurrency = 4;
  static const maxConcurrency = 6;
  final DownloadsStore _repository;
  final PreferencesStore _preferences;
  final List<DownloadTask> _queue = [];
  final List<ChapterDownloadInfo> _published = [];
  bool wifiOnly = true;
  int _concurrency = defaultConcurrency;
  int get concurrency => _concurrency;
  bool connected = false;
  bool wifi = false;
  String? error;
  List<DownloadTask> get tasks => List.unmodifiable(_queue);
  List<ChapterDownloadInfo> get chapters => List.unmodifiable(_published);
  void addTask(DownloadTask task) {
    if (_queue.any(
      (item) => item.content.key == task.content.key || item.id == task.id,
    )) {
      throw ArgumentError('重复的下载任务');
    }
    final last = _queue.lastIndexWhere(
      (item) =>
          item.content.comic.identity.key == task.content.comic.identity.key,
    );
    _queue.insert(last < 0 ? _queue.length : last + 1, task);
  }

  void discardChapters(Set<String> ids) =>
      _published.removeWhere((c) => ids.contains(c.id));
  void updateTask(
    DownloadTask task, {
    ChapterDownloadInfo? content,
    DownloadState? state,
    int? completed,
    String? error,
    bool clearError = false,
  }) {
    if (!_queue.contains(task)) throw StateError('下载任务不在队列中');
    final count = content?.pageCount ?? task.content.pageCount;
    if (completed != null && (completed < 0 || completed > count)) {
      throw ArgumentError('无效的下载进度');
    }
    if (content != null && content.id != task.id) {
      throw ArgumentError('下载标识不可更改');
    }
    task.update(
      content: content,
      state: state,
      completed: completed,
      error: error,
      clearError: clearError,
    );
  }

  bool get networkAllowed => connected && (!wifiOnly || wifi);
  List<ChapterDownloadInfo> forComic(ComicIdentity comic) =>
      _published.where((c) => c.comic.identity.key == comic.key).toList()
        ..sort((a, b) => a.chapter.order.compareTo(b.chapter.order));
  bool contains(ComicIdentity comic, String chapterId) => _published.any(
    (c) => c.comic.identity.key == comic.key && c.chapter.id == chapterId,
  );
  bool pending(ComicIdentity comic, String chapterId) => _queue.any(
    (t) =>
        t.content.comic.identity.key == comic.key &&
        t.content.chapter.id == chapterId,
  );
  void changed() => notifyListeners();

  Future<void> reloadPreferences() async {
    wifiOnly = await _preferences.getBool(wifiKey) ?? true;
    final savedConcurrency = int.tryParse(
      await _preferences.getString(concurrencyKey) ?? '',
    );
    _concurrency =
        savedConcurrency != null &&
            savedConcurrency >= 1 &&
            savedConcurrency <= maxConcurrency
        ? savedConcurrency
        : defaultConcurrency;
  }

  Future<void> restore() async {
    await reloadPreferences();
    _published.clear();
    _queue.clear();
    for (final row in await _repository.chapters()) {
      _published.add(
        ChapterDownloadInfo.decode(row.id, row.metadata, row.pageCount),
      );
    }
    for (final row in await _repository.tasks()) {
      addTask(
        DownloadTask(
          ChapterDownloadInfo.decode(row.id, row.metadata, row.pageCount),
          DownloadState.paused,
          row.error,
        ),
      );
    }
  }

  Future<void> setWifiOnly(bool value) async {
    await _preferences.setBool(wifiKey, value);
    wifiOnly = value;
  }

  Future<void> setConcurrency(int value) async {
    RangeError.checkValueInInterval(value, 1, maxConcurrency);
    await _preferences.setString(concurrencyKey, '$value');
    _concurrency = value;
  }

  db.DownloadTaskRecord _record(DownloadTask task) => db.DownloadTaskRecord(
    id: task.id,
    metadata: task.content.metadata,
    state: task.state.name,
    pageCount: task.content.pageCount,
    error: task.error,
  );

  Future<void> reorder(List<DownloadTask> tasks) async {
    if (tasks.length != _queue.length ||
        tasks.toSet().length != tasks.length ||
        !tasks.every(_queue.contains)) {
      throw ArgumentError('Invalid download queue order');
    }
    await _repository.reorderTasks(tasks.map(_record).toList());
    _queue
      ..clear()
      ..addAll(tasks);
  }

  Future<void> saveTask(DownloadTask task) async {
    await _repository.saveTask(_record(task));
    if (!_queue.contains(task)) addTask(task);
  }

  Future<void> removeTask(String id) async {
    await _repository.removeTask(id);
    _queue.removeWhere((task) => task.id == id);
  }

  Future<void> removeChapters(Set<String> ids) async {
    await _repository.removeChapters(ids);
    discardChapters(ids);
  }

  Future<void> publish(ChapterDownloadInfo content) async {
    if (content.pageCount <= 0) throw ArgumentError('章节没有图片');
    await _repository.publish(
      db.DownloadedChapterRecord(
        id: content.id,
        metadata: content.metadata,
        pageCount: content.pageCount,
      ),
    );
    _published.add(content);
    _queue.removeWhere((task) => task.id == content.id);
  }
}
