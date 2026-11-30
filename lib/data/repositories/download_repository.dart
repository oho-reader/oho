import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/stores/downloads_store.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/data/services/downloads/covers.dart';
import 'package:oho/data/services/downloads/files.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/source.dart';

/// A durable queue write failed; background work must stop, not retry it.
class _DownloadPersistenceException implements Exception {
  const _DownloadPersistenceException(this.cause);
  final Object cause;
  @override
  String toString() => 'Unable to persist download queue: $cause';
}

/// Owns durable queue, private checkpoints and published offline chapters.
/// All mutations (including file commits) are serialized; network work never
/// holds that lock. Revision checks discard late results after pause/cancel.
class DownloadRepository with ChangeNotifier {
  DownloadRepository(
    this._store,
    Directory directory, {
    required this.sources,
    PreferencesStore? preferences,
    this.log,
    Future<void> Function(Uint8List)? validateImage,
    Future<void> Function(Duration)? retryDelay,
  }) : _preferences = preferences ?? PreferencesStore(),
       _files = DownloadFiles(directory),
       _validateImage = validateImage ?? validateDownloadedImage,
       _retryDelay = retryDelay ?? Future<void>.delayed {
    _unsubscribePreferences = _preferences.subscribe(const {
      PrefKeys.downloadsWifiOnly,
      PrefKeys.downloadsConcurrency,
    }, reloadPreferences);
  }

  static const wifiKey = 'downloads.wifiOnly';
  static const concurrencyKey = 'downloads.concurrency';
  static const defaultConcurrency = 4;
  static const maxConcurrency = 6;

  final DownloadsStore _store;
  final PreferencesStore _preferences;
  late final PreferenceUnsubscribe _unsubscribePreferences;
  final List<DownloadTask> _queue = [];
  final List<ChapterDownloadInfo> _published = [];

  final AppLog? log;
  final _loggedStates = Expando<DownloadState>();
  final _taskOperations = Expando<String>();
  String? _operation(DownloadTask task) =>
      _taskOperations[task] ??= log?.newOperation();
  Map<String, Object?> _taskFields(DownloadTask task) => {
    'taskId': task.id,
    'comicId': task.content.comic.id,
    'comicTitle': task.content.comic.title,
    'chapterId': task.content.chapter.id,
    'chapterTitle': task.content.chapter.title,
    'concurrency': concurrency,
    'wifiOnly': wifiOnly,
  };
  final DownloadFiles _files;
  final SourceRepository sources;
  late final _covers = DownloadCovers(
    Directory(p.join(_files.directory.path, 'covers')),
  );
  final Future<void> Function(Uint8List) _validateImage;
  final Future<void> Function(Duration) _retryDelay;
  VoidCallback? _wakePages;
  final _revisions = Expando<int>();
  // Keep resolved page descriptors only for the current task revision.
  // URLs are not persisted and are resolved again after pause or restart.
  final _prepared = Expando<ChapterContent>();
  final _throttledTasks = Expando<bool>();
  int _revision(DownloadTask task) => _revisions[task] ?? 0;
  void _invalidate(DownloadTask task) {
    _revisions[task] = _revision(task) + 1;
    _prepared[task] = null;
    _wakePages?.call();
  }

  Future<void>? _mutations;
  Future<void>? _closing;
  Future<void>? _worker;
  StreamSubscription<List<ConnectivityResult>>? _networkSubscription;
  bool _wifiOnly = true;
  int _concurrency = defaultConcurrency;
  bool _connected = false;
  bool _wifi = false;
  bool _closed = false;
  String? _error;

  List<DownloadTask> get tasks => List.unmodifiable(_queue);
  List<ChapterDownloadInfo> get chapters => List.unmodifiable(_published);
  bool get wifiOnly => _wifiOnly;
  int get concurrency => _concurrency;
  bool get networkAllowed => _connected && (!_wifiOnly || _wifi);
  String? get error => _error;

  List<ChapterDownloadInfo> forComic(ComicIdentity comic) =>
      _published.where((c) => c.comic.identity.key == comic.key).toList()
        ..sort((a, b) => a.chapter.order.compareTo(b.chapter.order));

  ChapterDirectory directory(ComicIdentity comic) => ChapterDirectory(
    (_) async => {
      'items': [
        for (final content in forComic(comic)) content.chapter.toJson(),
      ],
      'nextCursor': null,
    },
  );

  int coverVersion(ComicIdentity comic) => _covers.version(comic);

  bool ownsCover(ComicIdentity comic) =>
      forComic(comic).isNotEmpty ||
      _queue.any((task) => task.content.comic.identity.key == comic.key);

  Future<Uint8List?> coverFor(ComicIdentity comic) => _covers.read(comic);

  Future<Uint8List?> cover(ChapterDownloadInfo content) =>
      _covers.read(content.comic.identity);

  /// Serialize artwork replacement with queue mutations. If committing library
  /// metadata fails, restore the previous offline artwork as well.
  Future<void> replaceCover(
    ComicIdentity comic,
    Uint8List? bytes,
    Future<void> Function() commit,
  ) => _command(() async {
    final owned =
        forComic(comic).isNotEmpty ||
        _queue.any((task) => task.content.comic.identity.key == comic.key);
    final previous = owned ? await _covers.read(comic) : null;
    if (owned) await _covers.save(comic, bytes);
    try {
      await commit();
    } catch (_) {
      if (owned) await _covers.save(comic, previous);
      rethrow;
    }
    if (owned) _changed();
  });

  Future<void> _retainCovers() => _covers.retain({
    for (final task in _queue) task.content.comic.identity.key,
    for (final chapter in _published) chapter.comic.identity.key,
  });

  /// Offline previews validate only the requested local page, not the whole book.
  Future<Uint8List> thumbnail(
    ChapterDownloadInfo content,
    int pageIndex,
  ) async {
    RangeError.checkValueInInterval(pageIndex, 0, content.pageCount - 1);
    final bytes = await _files.read(content.id, pageIndex);
    await _validateImage(bytes);
    return bytes;
  }

  bool contains(ComicIdentity comic, String chapterId) => _published.any(
    (c) => c.comic.identity.key == comic.key && c.chapter.id == chapterId,
  );

  bool pending(ComicIdentity comic, String chapterId) => _queue.any(
    (t) =>
        t.state != DownloadState.completed &&
        t.content.comic.identity.key == comic.key &&
        t.content.chapter.id == chapterId,
  );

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

  Future<void> _persist(Future<void> Function() write) async {
    try {
      await write();
    } catch (error, stack) {
      Error.throwWithStackTrace(_DownloadPersistenceException(error), stack);
    }
  }

  StoredDownloadTask _record(
    DownloadTask task, {
    ChapterDownloadInfo? content,
    DownloadState? state,
    String? error,
    bool clearError = false,
  }) => (
    id: task.id,
    metadata: (content ?? task.content).metadata,
    state: (state ?? task.state).name,
    pageCount: (content ?? task.content).pageCount,
    error: error ?? (clearError ? null : task.error),
  );

  Future<void> _updateTask(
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
      () => _store.saveTask(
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
    _changed();
  }

  /// The checkpoint files, not the task row, make page progress durable.
  void _updateProgress(DownloadTask task, int completed) {
    if (!_queue.contains(task)) throw StateError('下载任务不在队列中');
    RangeError.checkValueInInterval(completed, 0, task.content.pageCount);
    task.update(completed: completed);
    _changed();
  }

  Future<void> _loadPreferences() async {
    _wifiOnly = await _preferences.get(PrefKeys.downloadsWifiOnly) ?? true;
    final savedConcurrency = int.tryParse(
      await _preferences.get(PrefKeys.downloadsConcurrency) ?? '',
    );
    _concurrency =
        savedConcurrency != null &&
            savedConcurrency >= 1 &&
            savedConcurrency <= maxConcurrency
        ? savedConcurrency
        : defaultConcurrency;
  }

  Future<void> _restoreQueue() async {
    await _loadPreferences();
    final chapters = [
      for (final row in await _store.chapters())
        ChapterDownloadInfo.decode(row.id, row.metadata, row.pageCount),
    ];
    final tasks = [
      for (final row in await _store.tasks())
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
    await _persist(() => _store.saveTasks(tasks.map(_record).toList()));
    _published
      ..clear()
      ..addAll(chapters);
    _queue.clear();
    for (final task in tasks) {
      _insertTask(task);
    }
  }

  Future<List<DownloadTask>> _controlTasks(
    bool pause,
    bool Function(DownloadTask) matches,
  ) async {
    final selected = _queue.where((task) {
      final running =
          task.state == DownloadState.downloading ||
          task.state == DownloadState.queued;
      return task.state != DownloadState.completed &&
          matches(task) &&
          (pause == running || (!pause && _error != null));
    }).toList();
    if (selected.isEmpty) return selected;
    final state = pause ? DownloadState.paused : DownloadState.queued;
    await _persist(
      () => _store.saveTasks([
        for (final task in selected)
          _record(task, state: state, clearError: !pause),
      ]),
    );
    for (final task in selected) {
      task.update(state: state, clearError: !pause);
    }
    if (!pause) _error = null;
    _changed();
    return selected;
  }

  Future<void> _reorderTasks(List<DownloadTask> tasks) async {
    if (tasks.length != _queue.length ||
        tasks.toSet().length != tasks.length ||
        !tasks.every(_queue.contains)) {
      throw ArgumentError('Invalid download queue order');
    }
    await _persist(() => _store.reorderTasks(tasks.map(_record).toList()));
    _queue
      ..clear()
      ..addAll(tasks);
  }

  Future<void> _addTask(DownloadTask task) async {
    _validateNewTask(task);
    await _persist(() => _store.saveTask(_record(task)));
    _insertTask(task);
  }

  Future<void> _removeTask(String id) async {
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
    await _persist(() => _store.removeTasks(ids));
    _queue.removeWhere((task) => ids.contains(task.id));
  }

  Future<void> _removeChapters(Set<String> ids) async {
    await _store.removeChapters(ids);
    _published.removeWhere((c) => ids.contains(c.id));
    _queue.removeWhere((task) => ids.contains(task.id));
  }

  Future<void> _publishChapter(ChapterDownloadInfo content) async {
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
      () => _store.publish(
        (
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

  Future<T> _command<T>(Future<T> Function() action) {
    if (_closed) {
      return Future.error(StateError('DownloadRepository is closed'));
    }
    return _serialize(() async {
      if (_closed) throw StateError('DownloadRepository is closed');
      try {
        return await action();
      } catch (error, stack) {
        log?.record(
          LogLevel.error,
          'download',
          'command_failed',
          error: error,
          stack: stack,
        );
        rethrow;
      }
    });
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = (_mutations ?? Future<void>.value()).then((_) => action());
    late final Future<void> tail;
    tail = result
        .then<void>((_) {}, onError: (Object _, StackTrace _) {})
        .whenComplete(() {
          if (identical(_mutations, tail)) _mutations = null;
        });
    _mutations = tail;
    return result;
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }

  Future<void> _removeFiles(String id) => _files.remove(id);
  Future<int> _count(ChapterDownloadInfo content) =>
      _files.count(content.id, content.pageCount);

  void _logState(DownloadTask task) {
    if (_loggedStates[task] != task.state) {
      _loggedStates[task] = task.state;
      log?.record(
        LogLevel.info,
        'download',
        'state_changed',
        policy: LogPolicy.diagnostic,
        sourceId: task.content.comic.sourceId,
        reference: log?.reference(task.id),
        operation: _operation(task),
        fields: {..._taskFields(task), 'state': task.state.name},
      );
    }
  }

  Future<void> initialize({bool monitorNetwork = true}) async {
    if (_closed) throw StateError('DownloadRepository is closed');
    await _files.create();
    await _restoreQueue();
    for (final task in _queue) {
      if (task.state != DownloadState.completed) {
        final completed = await _count(task.content);
        RangeError.checkValueInInterval(completed, 0, task.content.pageCount);
        task.update(completed: completed);
      }
    }
    final ids = {
      'covers',
      ..._queue.map((t) => t.id),
      ..._published.map((c) => c.id),
    };
    await _files.retain(ids);
    await _retainCovers();
    if (monitorNetwork) {
      final connectivity = Connectivity();
      _networkSubscription = connectivity.onConnectivityChanged.listen(
        _networkChanged,
        onError: (Object _) => updateNetwork(connected: false, wifi: false),
      );
      _networkChanged(await connectivity.checkConnectivity());
    }
    _changed();
  }

  void _networkChanged(List<ConnectivityResult> results) => updateNetwork(
    connected: results.any((r) => r != ConnectivityResult.none),
    wifi: results.contains(ConnectivityResult.wifi),
  );

  void updateNetwork({required bool connected, required bool wifi}) {
    if (_closed) return;
    final wasAllowed = networkAllowed;
    _connected = connected;
    _wifi = wifi;
    if (wasAllowed && !networkAllowed) {
      for (final task in _queue) {
        _invalidate(task);
      }
    }
    _changed();
    _pump();
  }

  Future<void> reloadPreferences() => _command(() async {
    await _loadPreferences();
    for (final task in _queue) {
      _invalidate(task);
    }
    _changed();
    _wakePages?.call();
    _pump();
  });

  Future<void> setWifiOnly(bool value) => _command(() async {
    await _preferences.set(PrefKeys.downloadsWifiOnly, value);
    _wifiOnly = value;
    for (final task in _queue) {
      _invalidate(task);
    }
    _changed();
    _pump();
  });

  Future<void> setConcurrency(int value) => _command(() async {
    RangeError.checkValueInInterval(value, 1, maxConcurrency);
    await _preferences.set(PrefKeys.downloadsConcurrency, '$value');
    _concurrency = value;
    _changed();
    _wakePages?.call();
  });

  Future<DownloadEnqueueResult> enqueue(
    ComicSummary comic,
    Iterable<ChapterInfo> chapters, {
    Uint8List? cover,
  }) => _command(() async {
    final ordered = chapters.toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    var added = 0;
    var alreadyQueued = 0;
    var alreadyDownloaded = 0;
    if (ordered.isNotEmpty &&
        cover != null &&
        !await _covers.contains(comic.identity)) {
      await _validateImage(cover);
      await _covers.save(comic.identity, cover);
    }
    for (final chapter in ordered) {
      if (contains(comic.identity, chapter.id)) {
        alreadyDownloaded++;
        continue;
      }
      if (pending(comic.identity, chapter.id)) {
        alreadyQueued++;
        continue;
      }
      final random = Random.secure();
      final id = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final task = DownloadTask(
        ChapterDownloadInfo(id, comic, chapter, 0),
        DownloadState.queued,
      );
      await _addTask(task);
      added++;
      _logState(task);
    }
    log?.record(
      LogLevel.info,
      'download',
      'enqueue_finished',
      sourceId: comic.sourceId,
      reference: log?.reference(comic.identity.key),
      fields: {
        'comicId': comic.id,
        'comicTitle': comic.title,
        'chapters': ordered.map((c) => c.toJson()).toList(),
        'added': added,
        'alreadyQueued': alreadyQueued,
        'alreadyDownloaded': alreadyDownloaded,
      },
    );
    _changed();
    _pump();
    return DownloadEnqueueResult(
      added: added,
      alreadyQueued: alreadyQueued,
      alreadyDownloaded: alreadyDownloaded,
    );
  });

  Future<void> pause([String? id]) =>
      _command(() => _control(true, (task) => id == null || task.id == id));

  Future<void> resume([String? id]) =>
      _command(() => _control(false, (task) => id == null || task.id == id));

  Future<void> controlComic(ComicIdentity comic, {required bool pause}) =>
      _command(
        () => _control(
          pause,
          (task) => task.content.comic.identity.key == comic.key,
        ),
      );

  Future<void> _control(bool pause, bool Function(DownloadTask) matches) async {
    final tasks = await _controlTasks(pause, matches);
    for (final task in tasks) {
      _invalidate(task);
      if (!pause) {
        final previous = _taskOperations[task];
        _taskOperations[task] = log?.newOperation();
        log?.record(
          LogLevel.info,
          'download',
          'resumed',
          operation: _operation(task),
          sourceId: task.content.comic.sourceId,
          fields: {..._taskFields(task), 'retryOf': previous},
        );
      }
      _logState(task);
    }
    if (!pause) _pump();
  }

  /// Completed/cancelled entries may disappear during a drag. Ignore them and
  /// keep newly enqueued entries after the reordered entries in their scope.
  Future<void> reorderComics(List<String> keys) => _command(() async {
    final groups = <String, List<DownloadTask>>{};
    for (final task in _queue) {
      (groups[task.content.comic.identity.key] ??= []).add(task);
    }
    final ordered = <DownloadTask>[];
    for (final key in keys) {
      ordered.addAll(groups.remove(key) ?? const []);
    }
    ordered.addAll(groups.values.expand((group) => group));
    await _reorderTasks(ordered);
    _changed();
  });

  Future<void> reorderChapters(ComicIdentity comic, List<String> ids) =>
      _command(() async {
        final selected = {
          for (final task in _queue)
            if (task.content.comic.identity.key == comic.key) task.id: task,
        };
        final ordered = <DownloadTask>[];
        for (final id in ids) {
          final task = selected.remove(id);
          if (task != null) ordered.add(task);
        }
        ordered.addAll(selected.values);
        final remaining = ordered.iterator;
        await _reorderTasks([
          for (final task in _queue)
            if (task.content.comic.identity.key == comic.key)
              (remaining..moveNext()).current
            else
              task,
        ]);
        _changed();
      });
  Future<void> cancel(String id) => _command(() async {
    final task = _queue.where((t) => t.id == id).firstOrNull;
    if (task == null || task.state == DownloadState.completed) return;
    await _removeTask(id);
    _invalidate(task);
    _changed();
    log?.record(
      LogLevel.info,
      'download',
      'cancelled',
      operation: _operation(task),
      fields: _taskFields(task),
      sourceId: task.content.comic.sourceId,
      reference: log?.reference(task.id),
    );
    await _removeFiles(id);
    await _retainCovers();
  });
  Future<void> cancelSource(String source) async {
    for (final id
        in _queue
            .where((t) => t.content.comic.sourceId == source)
            .map((t) => t.id)
            .toList()) {
      await cancel(id);
    }
  }

  Future<void> deleteChapters(Set<String> ids) => _command(() async {
    final selected = _published.where((c) => ids.contains(c.id)).toList();
    await _removeChapters(selected.map((c) => c.id).toSet());
    _changed();
    for (final content in selected) {
      await _removeFiles(content.id);
    }
    await _retainCovers();
  });

  /// Opening is metadata-only; missing or corrupt pages fail when read/decoded.
  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) async {
    final content = forComic(comic)
        .where((c) => c.chapter.id == chapterId)
        .firstOrNull;
    if (content == null) throw StateError('本地没有完整下载此章节');
    return _files.chapter(content);
  }

  bool _valid(DownloadTask task, int revision) =>
      !_closed &&
      networkAllowed &&
      _error == null &&
      _queue.contains(task) &&
      _revision(task) == revision &&
      task.state == DownloadState.downloading;

  // Descriptor preparation also marks tasks active before page work starts.
  bool _runnable(DownloadTask task) =>
      task.state == DownloadState.queued ||
      task.state == DownloadState.downloading;

  void _pump() {
    if (_closed || !networkAllowed || _error != null || _worker != null) return;
    _worker =
        Future<void>(() async {
              while (!_closed && networkAllowed && _error == null) {
                // Resolve every runnable chapter before starting image work.
                // Recheck after each chapter so newly queued work is prepared too.
                final unprepared = _queue
                    .where((task) => _runnable(task) && _prepared[task] == null)
                    .firstOrNull;
                final task = unprepared ?? _queue.where(_runnable).firstOrNull;
                if (task == null) break;
                await _download(task, prepareOnly: unprepared != null);
              }
            })
            .catchError((Object error, StackTrace stack) {
              log?.record(
                LogLevel.error,
                'download',
                'worker_failed',
                error: error,
                stack: stack,
              );
              _error ??= error is _DownloadPersistenceException
                  ? '下载已停止，存储异常，请手动继续：${error.cause}'
                  : '下载已停止，请手动继续：$error';
              // Persistence is unavailable. Reflect the stopped worker in memory
              // without pretending that this state was committed to storage.
              for (final task in _queue) {
                if (task.state == DownloadState.downloading) {
                  task.update(state: DownloadState.queued, error: _error);
                }
              }
              _changed();
            })
            .whenComplete(() {
              _worker = null;
              if (!_closed &&
                  _queue.any(_runnable) &&
                  networkAllowed &&
                  _error == null) {
                _pump();
              }
            });
  }

  Future<void> _download(DownloadTask task, {required bool prepareOnly}) {
    final logger = log;
    Future<void> run() => _runDownload(task, prepareOnly: prepareOnly);
    return logger == null
        ? run()
        : logger.withContext(
            _taskFields(task),
            () => logger.inOperation(_operation(task)!, run),
          );
  }

  Future<void> _runDownload(
    DownloadTask task, {
    required bool prepareOnly,
  }) async {
    final watch = Stopwatch()..start();
    final revision = _revision(task);
    var persistenceFailed = false;
    try {
      final started = await _serialize(() async {
        if (_closed ||
            !_queue.contains(task) ||
            _revision(task) != revision ||
            !_runnable(task) ||
            (!prepareOnly && _queue.where(_runnable).firstOrNull != task)) {
          return false;
        }
        await _updateTask(task, state: DownloadState.downloading);
        _logState(task);
        return true;
      });
      if (!started || !_valid(task, revision)) return;
      var prepared = _prepared[task];
      if (prepared == null) {
        final resolved = await sources.chapter(
          task.content.comic.identity,
          task.content.chapter.id,
        );
        if (resolved.pageCount <= 0) throw StateError('章节没有图片');
        await _serialize(() async {
          if (!_valid(task, revision)) return;
          if (task.content.pageCount != 0 &&
              task.content.pageCount != resolved.pageCount) {
            await _removeFiles(task.id);
          }
          await _files.createChapter(task.id);
          final content = ChapterDownloadInfo(
            task.id,
            task.content.comic,
            task.content.chapter,
            resolved.pageCount,
          );
          await _updateTask(
            task,
            content: content,
            completed: await _count(content),
          );
          _prepared[task] = resolved;
        });
        prepared = resolved;
      }
      final chapter = prepared;
      if (prepareOnly || !_valid(task, revision)) return;
      if (!await _covers.contains(task.content.comic.identity)) {
        final cover = await sources.cover(task.content.comic);
        if (!_valid(task, revision)) return;
        if (cover != null) await _validateImage(cover);
        var savedCover = false;
        await _serialize(() async {
          if (_valid(task, revision) &&
              !await _covers.contains(task.content.comic.identity)) {
            await _covers.save(task.content.comic.identity, cover);
            savedCover = true;
          }
        });
        if (savedCover) _changed();
      }
      if (!_valid(task, revision)) return;
      final missing = <int>[];
      for (var i = 0; i < chapter.pageCount; i++) {
        if (!_valid(task, revision)) return;
        // Validate checkpoint files too; corrupt files are downloaded again.
        try {
          await _validateImage(await _files.read(task.id, i));
        } catch (_) {
          missing.add(i);
        }
      }
      await _serialize(() async {
        if (!_valid(task, revision)) return;
        _updateProgress(task, chapter.pageCount - missing.length);
      });
      await _downloadPages(task, revision, chapter, missing);
      await _serialize(() async {
        if (!_valid(task, revision)) return;
        if (await _count(task.content) != chapter.pageCount) {
          throw StateError('章节图片不完整');
        }
        await _publishChapter(task.content);
        _prepared[task] = null;
        log?.record(
          LogLevel.info,
          'download',
          'completed',
          sourceId: task.content.comic.sourceId,
          reference: log?.reference(task.id),
          fields: {
            ..._taskFields(task),
            'pages': chapter.pageCount,
            'durationMs': watch.elapsedMilliseconds,
          },
        );
        _changed();
      });
    } catch (error, stack) {
      if (error is _DownloadPersistenceException) {
        persistenceFailed = true;
        rethrow;
      }
      try {
        await _serialize(() async {
          if (!_queue.contains(task) ||
              _revision(task) != revision ||
              _closed) {
            return;
          }
          log?.record(
            LogLevel.error,
            'download',
            'failed',
            sourceId: task.content.comic.sourceId,
            reference: log?.reference(task.id),
            fields: {
              ..._taskFields(task),
              'durationMs': watch.elapsedMilliseconds,
            },
            error: error,
            stack: stack,
          );
          if (error is FileSystemException &&
              {28, 112, 39}.contains(error.osError?.errorCode)) {
            _error = '存储空间不足，请释放空间后手动继续';
            for (final item in _queue) {
              _invalidate(item);
            }
            for (final item in await _controlTasks(true, (_) => true)) {
              _logState(item);
            }
          } else {
            await _updateTask(
              task,
              state: DownloadState.failed,
              error: '$error',
            );
            _logState(task);
          }
        });
      } on _DownloadPersistenceException {
        persistenceFailed = true;
        rethrow;
      }
    } finally {
      await _serialize(() async {
        if (!persistenceFailed &&
            _queue.contains(task) &&
            task.state == DownloadState.downloading) {
          await _updateTask(task, state: DownloadState.queued);
          _logState(task);
        }
      });
    }
  }

  bool _transient(Object error) =>
      error is TimeoutException ||
      error is SocketException ||
      error is SourceException &&
          {'timeout', 'networkError', 'busy'}.contains(error.code);

  /// Refill on every committed page. A 503 cools the whole task and reduces
  /// concurrency to one; other transient backoff does not occupy an active slot.
  /// Drain old work before returning so chapters and revisions cannot overlap.
  Future<void> _downloadPages(
    DownloadTask task,
    int revision,
    ChapterContent chapter,
    List<int> missing,
  ) async {
    final ready = Queue<(int, int)>.from(missing.map((i) => (i, 1)));
    final running = <Future<void>>{};
    final cooling = <Future<void>>{};
    final serverCooling = <Future<void>>{};
    final unavailableRetries = <int, int>{};
    final random = Random();
    final stopped = Completer<void>();
    Object? failure;
    StackTrace? failureStack;
    var retries = 0;
    Completer<void>? changed;
    void wake() {
      final signal = changed;
      if (signal != null && !signal.isCompleted) signal.complete();
    }

    void start(int index, int attempt) {
      late final Future<void> work;
      work =
          (() async {
            try {
              final bytes =
                  await (log?.run(
                        'download',
                        'page_read',
                        () => chapter.readPage(index),
                        policy: LogPolicy.attempt,
                        sourceId: task.content.comic.sourceId,
                        fields: {
                          ..._taskFields(task),
                          'page': index + 1,
                          'attempt': attempt,
                        },
                      ) ??
                      chapter.readPage(index));
              if (!_valid(task, revision)) return;
              await _validateImage(bytes);
              await _serialize(() async {
                if (!_valid(task, revision)) return;
                await _files.checkpoint(task.id, index, bytes);
                _updateProgress(task, task.completed + 1);
              });
            } catch (error, stack) {
              if (!_valid(task, revision) || failure != null) return;
              final unavailable =
                  error is ImageHttpException && error.status == 503;
              if (unavailable) _throttledTasks[task] = true;
              final serverAttempt = unavailableRetries[index] ?? 0;
              if (unavailable
                  ? serverAttempt < 5
                  : attempt < 3 && _transient(error)) {
                if (unavailable) unavailableRetries[index] = serverAttempt + 1;
                retries++;
                late final Future<void> delay;
                delay =
                    Future.any<void>([
                          Future<void>.sync(
                            () => _retryDelay(
                              Duration(
                                milliseconds:
                                    (unavailable
                                        ? const [
                                            2000,
                                            4000,
                                            8000,
                                            16000,
                                            30000,
                                          ][serverAttempt]
                                        : 1000 * (1 << (attempt - 1))) +
                                    random.nextInt(251),
                              ),
                            ),
                          ),
                          stopped.future,
                        ])
                        .then((_) {
                          if (_valid(task, revision) && failure == null) {
                            if (unavailable) {
                              ready.addFirst((index, attempt));
                            } else {
                              ready.add((index, attempt + 1));
                            }
                          }
                        })
                        .catchError((Object error, StackTrace stack) {
                          failure ??= error;
                          failureStack ??= stack;
                        })
                        .whenComplete(() {
                          cooling.remove(delay);
                          serverCooling.remove(delay);
                          wake();
                        });
                cooling.add(delay);
                if (unavailable) serverCooling.add(delay);
              } else {
                failure = error;
                failureStack = stack;
              }
            }
          })().whenComplete(() {
            running.remove(work);
            wake();
          });
      running.add(work);
    }

    _wakePages = wake;
    try {
      while (_valid(task, revision) && failure == null) {
        changed = Completer<void>();
        final limit = _throttledTasks[task] == true ? 1 : concurrency;
        while (ready.isNotEmpty &&
            serverCooling.isEmpty &&
            running.length < limit) {
          final (index, attempt) = ready.removeFirst();
          start(index, attempt);
        }
        if (running.isEmpty && cooling.isEmpty) break;
        await changed.future;
      }
      // Invalidation or a permanent failure abandons backoff immediately, but
      // in-flight reads and commits must settle before the next chapter starts.
      stopped.complete();
      await Future.wait([...running, ...cooling]);
      if (failure != null && _valid(task, revision)) {
        Error.throwWithStackTrace(failure!, failureStack!);
      }
    } finally {
      if (retries > 0) {
        log?.record(
          LogLevel.info,
          'download',
          'retries',
          sourceId: task.content.comic.sourceId,
          reference: log?.reference(task.id),
          fields: {..._taskFields(task), 'count': retries},
        );
      }
      _wakePages = null;
    }
  }

  /// Useful to callers shutting down resources and deterministic tests.
  Future<void> get idle async {
    while (_mutations != null || _worker != null) {
      final mutations = _mutations;
      if (mutations != null) await mutations;
      final worker = _worker;
      if (worker != null) await worker;
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    _unsubscribePreferences();
    for (final task in _queue) {
      _invalidate(task);
    }
    try {
      await _networkSubscription?.cancel();
    } finally {
      try {
        await idle;
      } finally {
        super.dispose();
      }
    }
  }
}
