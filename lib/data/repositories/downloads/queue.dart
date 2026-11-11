import 'package:flutter/foundation.dart';
import 'package:oho/data/services/database/database.dart' as db;
import 'package:oho/data/services/database/downloads.dart';
import 'package:oho/data/services/preferences.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

/// A durable queue write failed; background work must stop, not retry it.
class DownloadPersistenceException implements Exception {
  const DownloadPersistenceException(this.cause);
  final Object cause;
  @override
  String toString() => 'Unable to persist download queue: $cause';
}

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
  void _validateNewTask(DownloadTask task) {
    if (_queue.any(
      (item) => item.content.key == task.content.key || item.id == task.id,
    )) {
      throw ArgumentError('重复的下载任务');
    }
  }

  void _insertTask(DownloadTask task) {
    _validateNewTask(task);
    final last = _queue.lastIndexWhere(
      (item) =>
          item.content.comic.identity.key == task.content.comic.identity.key,
    );
    _queue.insert(last < 0 ? _queue.length : last + 1, task);
  }

  void _discardChapters(Set<String> ids) =>
      _published.removeWhere((c) => ids.contains(c.id));
  Future<void> _persist(Future<void> Function() write) async {
    try {
      await write();
    } catch (error, stack) {
      Error.throwWithStackTrace(DownloadPersistenceException(error), stack);
    }
  }

  Future<void> updateTask(
    DownloadTask task, {
    ChapterDownloadInfo? content,
    DownloadState? state,
    int? completed,
    String? error,
    bool clearError = false,
  }) async {
    if (!_queue.contains(task)) throw StateError('下载任务不在队列中');
    RangeError.checkValueInInterval(
      completed ?? task.completed,
      0,
      content?.pageCount ?? task.content.pageCount,
    );
    if (content != null && content.id != task.id) {
      throw ArgumentError('下载标识不可更改');
    }
    await _persist(
      () => _repository.saveTask(
        _record(
          task,
          content: content,
          state: state,
          error: error,
          clearError: clearError,
        ),
      ),
    );
    task.update(
      content: content,
      state: state,
      completed: completed,
      error: error,
      clearError: clearError,
    );
    changed();
  }

  /// The checkpoint files, not the task row, make page progress durable.
  void updateProgress(DownloadTask task, int completed) {
    if (!_queue.contains(task)) throw StateError('下载任务不在队列中');
    RangeError.checkValueInInterval(completed, 0, task.content.pageCount);
    task.update(completed: completed);
    changed();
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
        t.state != DownloadState.completed &&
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
    final chapters = [
      for (final row in await _repository.chapters())
        ChapterDownloadInfo.decode(row.id, row.metadata, row.pageCount),
    ];
    final tasks = [
      for (final row in await _repository.tasks())
        DownloadTask(
          ChapterDownloadInfo.decode(row.id, row.metadata, row.pageCount),
          row.state == DownloadState.completed.name
              ? DownloadState.completed
              : DownloadState.paused,
          row.error,
        )..update(
          completed: row.state == DownloadState.completed.name
              ? row.pageCount
              : 0,
        ),
    ];
    await _persist(() => _repository.saveTasks(tasks.map(_record).toList()));
    _published
      ..clear()
      ..addAll(chapters);
    _queue.clear();
    for (final task in tasks) {
      _insertTask(task);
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

  db.DownloadTaskRecord _record(
    DownloadTask task, {
    ChapterDownloadInfo? content,
    DownloadState? state,
    String? error,
    bool clearError = false,
  }) => db.DownloadTaskRecord(
    id: task.id,
    metadata: (content ?? task.content).metadata,
    state: (state ?? task.state).name,
    pageCount: (content ?? task.content).pageCount,
    error: error ?? (clearError ? null : task.error),
  );

  /// Keep live task identities stable, but expose changes only after commit.
  Future<List<DownloadTask>> control(
    bool pause,
    bool Function(DownloadTask) matches,
  ) async {
    final tasks = _queue.where((task) {
      final running =
          task.state == DownloadState.downloading ||
          task.state == DownloadState.queued;
      return task.state != DownloadState.completed &&
          matches(task) &&
          (pause == running || (!pause && error != null));
    }).toList();
    if (tasks.isEmpty) return tasks;
    final state = pause ? DownloadState.paused : DownloadState.queued;
    await _persist(
      () => _repository.saveTasks([
        for (final task in tasks)
          _record(task, state: state, clearError: !pause),
      ]),
    );
    for (final task in tasks) {
      task.update(state: state, clearError: !pause);
    }
    if (!pause) error = null;
    changed();
    return tasks;
  }

  Future<void> reorder(List<DownloadTask> tasks) async {
    if (tasks.length != _queue.length ||
        tasks.toSet().length != tasks.length ||
        !tasks.every(_queue.contains)) {
      throw ArgumentError('Invalid download queue order');
    }
    await _persist(() => _repository.reorderTasks(tasks.map(_record).toList()));
    _queue
      ..clear()
      ..addAll(tasks);
  }

  Future<void> addTask(DownloadTask task) async {
    _validateNewTask(task);
    await _persist(() => _repository.saveTask(_record(task)));
    _insertTask(task);
  }

  Future<void> removeTask(String id) async {
    final task = _queue.where((task) => task.id == id).firstOrNull;
    if (task == null || task.state == DownloadState.completed) return;
    final group = _queue.where(
      (item) =>
          item.content.comic.identity.key == task.content.comic.identity.key,
    );
    final lastPending = !group.any(
      (item) => item.id != id && item.state != DownloadState.completed,
    );
    final ids = {id, if (lastPending) ...group.map((item) => item.id)};
    await _persist(() => _repository.removeTasks(ids));
    _queue.removeWhere((task) => ids.contains(task.id));
  }

  Future<void> removeChapters(Set<String> ids) async {
    await _repository.removeChapters(ids);
    _discardChapters(ids);
    _queue.removeWhere((task) => ids.contains(task.id));
  }

  Future<void> publish(ChapterDownloadInfo content) async {
    if (content.pageCount <= 0) throw ArgumentError('章节没有图片');
    final task = _queue.singleWhere((task) => task.id == content.id);
    final group = _queue
        .where(
          (item) =>
              item.content.comic.identity.key == content.comic.identity.key,
        )
        .toList();
    final finished = !group.any(
      (item) => item != task && item.state != DownloadState.completed,
    );
    final removeIds = finished
        ? group.map((item) => item.id).toSet()
        : <String>{};
    await _persist(
      () => _repository.publish(
        db.DownloadedChapterRecord(
          id: content.id,
          metadata: content.metadata,
          pageCount: content.pageCount,
        ),
        completedTask: _record(
          task,
          state: DownloadState.completed,
          clearError: true,
        ),
        removeTaskIds: removeIds,
      ),
    );
    _published.add(content);
    task.update(
      state: DownloadState.completed,
      completed: content.pageCount,
      clearError: true,
    );
    _queue.removeWhere((task) => removeIds.contains(task.id));
  }
}
