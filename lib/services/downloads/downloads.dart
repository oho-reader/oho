import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'images.dart';
import 'covers.dart';
import '../../models/comics/comics.dart';
import '../../models/sources/api.dart' show SourceException;
import '../comics/directory.dart';

import '../../models/downloads/downloads.dart';
export '../../models/downloads/downloads.dart';

/// Owns durable queue, private checkpoints and published offline chapters.
/// All mutations (including file commits) are serialized; network work never
/// holds that lock. Revision checks discard late results after pause/cancel.
class DownloadService implements Listenable {
  DownloadService(
    this.model,
    this._directory, {
    required this._loadChapter,
    required this._loadCover,
    Future<void> Function(Uint8List)? validateImage,
    Future<void> Function(Duration)? retryDelay,
  }) : _validateImage = validateImage ?? validateDownloadedImage,
       _retryDelay = retryDelay ?? Future<void>.delayed;

  /// Owned by this service; disposed only after workers and mutations settle.
  final DownloadsModel model;
  @override
  void addListener(VoidCallback listener) => model.addListener(listener);
  @override
  void removeListener(VoidCallback listener) => model.removeListener(listener);

  static const wifiKey = DownloadsModel.wifiKey;
  final Directory _directory;
  final Future<ReadingChapter> Function(ComicIdentity, String) _loadChapter;
  final Future<Uint8List?> Function(ComicSummary) _loadCover;
  late final _covers = DownloadCovers(
    Directory(p.join(_directory.path, 'covers')),
  );
  final Future<void> Function(Uint8List) _validateImage;
  final Future<void> Function(Duration) _retryDelay;
  VoidCallback? _wakePages;
  List<DownloadTask> get _tasks => model.tasks;
  List<DownloadContent> get _chapters => model.chapters;
  final _revisions = Expando<int>();
  int _revision(DownloadTask task) => _revisions[task] ?? 0;
  void _invalidate(DownloadTask task) {
    _revisions[task] = _revision(task) + 1;
    _wakePages?.call();
  }

  Future<void>? _mutations;
  Future<void>? _closing;
  Future<void>? _worker;
  StreamSubscription<List<ConnectivityResult>>? _networkSubscription;
  bool get _wifiOnly => model.wifiOnly;
  bool get _connected => model.connected;
  set _connected(bool value) => model.connected = value;
  bool get _wifi => model.wifi;
  set _wifi(bool value) => model.wifi = value;
  bool _closed = false;
  String? get _error => model.error;
  set _error(String? value) => model.error = value;
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  List<DownloadContent> get chapters => List.unmodifiable(_chapters);
  bool get wifiOnly => _wifiOnly;
  int get concurrency => model.concurrency;
  bool get networkAllowed => _connected && (!_wifiOnly || _wifi);
  String? get error => _error;

  List<DownloadContent> forComic(ComicIdentity comic) => model.forComic(comic);

  ComicDirectoryService directory(ComicIdentity comic) => ComicDirectoryService(
    (_) async => {
      'items': [
        for (final content in forComic(comic)) content.chapter.toJson(),
      ],
      'nextCursor': null,
    },
  );

  Uint8List? cachedCover(ComicIdentity comic) => _covers.cached(comic);

  Future<Uint8List?> cover(DownloadContent content) =>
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
        _tasks.any((task) => task.content.comic.identity.key == comic.key);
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
    for (final task in _tasks) task.content.comic.identity.key,
    for (final chapter in _chapters) chapter.comic.identity.key,
  });

  /// Offline previews validate only the requested local page, not the whole book.
  Future<Uint8List> thumbnail(DownloadContent content, int pageIndex) async {
    RangeError.checkValueInInterval(pageIndex, 0, content.pageCount - 1);
    final bytes = await _page(content.id, pageIndex).readAsBytes();
    await _validateImage(bytes);
    return bytes;
  }

  bool contains(ComicIdentity comic, String chapterId) =>
      model.contains(comic, chapterId);
  bool pending(ComicIdentity comic, String chapterId) =>
      model.pending(comic, chapterId);

  Future<T> _command<T>(Future<T> Function() action) {
    if (_closed) return Future.error(StateError('DownloadService is closed'));
    return _serialize(() {
      if (_closed) throw StateError('DownloadService is closed');
      return action();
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
    if (!_closed) model.changed();
  }

  Directory _folder(String id) => Directory(p.join(_directory.path, id));
  File _page(String id, int index) =>
      File(p.join(_folder(id).path, '$index.page'));
  Future<void> _removeFiles(String id) async {
    final folder = _folder(id);
    if (await folder.exists()) await folder.delete(recursive: true);
  }

  Future<int> _count(DownloadContent content) async {
    var count = 0;
    for (var i = 0; i < content.pageCount; i++) {
      final file = _page(content.id, i);
      if (await file.exists() && await file.length() > 0) count++;
    }
    return count;
  }

  Future<void> _save(DownloadTask task) => model.saveTask(task);

  Future<void> initialize({bool monitorNetwork = true}) async {
    if (_closed) throw StateError('DownloadService is closed');
    await _directory.create(recursive: true);
    await model.restore();
    for (final task in _tasks) {
      model.updateTask(task, completed: await _count(task.content));
      await _save(task);
    }
    final ids = {
      'covers',
      ..._tasks.map((t) => t.id),
      ..._chapters.map((c) => c.id),
    };
    await for (final entry in _directory.list(followLinks: false)) {
      if (!ids.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      } else if (entry is Directory) {
        await for (final file in entry.list(followLinks: false)) {
          if (file.path.endsWith('.pending')) await file.delete();
        }
      }
    }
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
      for (final task in _tasks) {
        _invalidate(task);
      }
    }
    _changed();
    _pump();
  }

  Future<void> setWifiOnly(bool value) => _command(() async {
    await model.setWifiOnly(value);
    for (final task in _tasks) {
      _invalidate(task);
    }
    _changed();
    _pump();
  });

  Future<void> setConcurrency(int value) => _command(() async {
    await model.setConcurrency(value);
    _changed();
    _wakePages?.call();
  });

  Future<void> enqueue(ComicSummary comic, Iterable<ComicChapter> chapters) =>
      _command(() async {
        final ordered = chapters.toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        for (final chapter in ordered) {
          if (contains(comic.identity, chapter.id) ||
              pending(comic.identity, chapter.id)) {
            continue;
          }
          final random = Random.secure();
          final id = List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
          final task = DownloadTask(
            DownloadContent(id, comic, chapter, 0),
            DownloadState.queued,
          );
          await _save(task);
        }
        _changed();
        _pump();
      });

  Future<void> pause([String? id]) => _command(() async {
    for (final task in _tasks.where((t) => id == null || t.id == id)) {
      _invalidate(task);
      model.updateTask(task, state: DownloadState.paused);
      await _save(task);
    }
    _changed();
  });
  Future<void> resume([String? id]) => _command(() async {
    _error = null;
    for (final task in _tasks.where((t) => id == null || t.id == id)) {
      if (task.state == DownloadState.downloading ||
          task.state == DownloadState.queued) {
        continue;
      }
      _invalidate(task);
      model.updateTask(task, state: DownloadState.queued, clearError: true);
      await _save(task);
    }
    _changed();
    _pump();
  });
  Future<void> cancel(String id) => _command(() async {
    final task = _tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    await model.removeTask(id);
    _invalidate(task);
    await _removeFiles(id);
    await _retainCovers();
    _changed();
  });
  Future<void> cancelSource(String source) async {
    for (final id
        in _tasks
            .where((t) => t.content.comic.sourceId == source)
            .map((t) => t.id)
            .toList()) {
      await cancel(id);
    }
  }

  Future<void> deleteChapters(Set<String> ids) => _command(() async {
    final selected = _chapters.where((c) => ids.contains(c.id)).toList();
    await model.removeChapters(selected.map((c) => c.id).toSet());
    _changed();
    for (final content in selected) {
      await _removeFiles(content.id);
    }
    await _retainCovers();
  });

  /// Opening is metadata-only; missing or corrupt pages fail when read/decoded.
  Future<ReadingChapter> chapter(ComicIdentity comic, String chapterId) async {
    final content = forComic(comic)
        .where((c) => c.chapter.id == chapterId)
        .firstOrNull;
    if (content == null) throw StateError('本地没有完整下载此章节');
    return _DownloadedReadingChapter(
      content,
      (i) => _page(content.id, i).readAsBytes(),
    );
  }

  bool _valid(DownloadTask task, int revision) =>
      !_closed &&
      networkAllowed &&
      _tasks.contains(task) &&
      _revision(task) == revision &&
      task.state == DownloadState.downloading;

  void _pump() {
    if (_closed || !networkAllowed || _worker != null) return;
    _worker =
        Future<void>(() async {
              while (!_closed && networkAllowed) {
                final task = _tasks
                    .where((t) => t.state == DownloadState.queued)
                    .firstOrNull;
                if (task == null) break;
                await _download(task);
              }
            })
            .catchError((Object error) {
              _error = '下载队列异常：$error';
              _changed();
            })
            .whenComplete(() {
              _worker = null;
              if (!_closed &&
                  _tasks.any((t) => t.state == DownloadState.queued) &&
                  networkAllowed &&
                  _error == null) {
                _pump();
              }
            });
  }

  Future<void> _download(DownloadTask task) async {
    final revision = _revision(task);
    try {
      final started = await _serialize(() async {
        if (_closed ||
            !_tasks.contains(task) ||
            _revision(task) != revision ||
            task.state != DownloadState.queued) {
          return false;
        }
        model.updateTask(task, state: DownloadState.downloading);
        await _save(task);
        _changed();
        return true;
      });
      if (!started || !_valid(task, revision)) return;
      final chapter = await _loadChapter(
        task.content.comic.identity,
        task.content.chapter.id,
      );
      if (chapter.pageCount <= 0) throw StateError('章节没有图片');
      await _serialize(() async {
        if (!_valid(task, revision)) return;
        if (task.content.pageCount != 0 &&
            task.content.pageCount != chapter.pageCount) {
          await _removeFiles(task.id);
        }
        model.updateTask(
          task,
          content: DownloadContent(
            task.id,
            task.content.comic,
            task.content.chapter,
            chapter.pageCount,
          ),
        );
        await _folder(task.id).create(recursive: true);
        model.updateTask(task, completed: await _count(task.content));
        await _save(task);
        _changed();
      });
      if (!_valid(task, revision)) return;
      if (!await _covers.contains(task.content.comic.identity)) {
        final cover = await _loadCover(task.content.comic);
        if (!_valid(task, revision)) return;
        if (cover != null) await _validateImage(cover);
        await _serialize(() async {
          if (_valid(task, revision) &&
              !await _covers.contains(task.content.comic.identity)) {
            await _covers.save(task.content.comic.identity, cover);
          }
        });
      }
      if (!_valid(task, revision)) return;
      final missing = <int>[];
      for (var i = 0; i < chapter.pageCount; i++) {
        if (!_valid(task, revision)) return;
        final file = _page(task.id, i);
        // Validate checkpoint files too; corrupt files are downloaded again.
        try {
          await _validateImage(await file.readAsBytes());
        } catch (_) {
          missing.add(i);
        }
      }
      await _serialize(() async {
        if (!_valid(task, revision)) return;
        model.updateTask(task, completed: chapter.pageCount - missing.length);
        _changed();
      });
      await _downloadPages(task, revision, chapter, missing);
      await _serialize(() async {
        if (!_valid(task, revision)) return;
        if (await _count(task.content) != chapter.pageCount) {
          throw StateError('章节图片不完整');
        }
        await model.publish(task.content);
        _changed();
      });
    } catch (error) {
      await _serialize(() async {
        if (!_tasks.contains(task) || _revision(task) != revision || _closed) {
          return;
        }
        if (error is FileSystemException &&
            {28, 112, 39}.contains(error.osError?.errorCode)) {
          _error = '存储空间不足，请释放空间后手动继续';
          for (final item in _tasks) {
            _invalidate(item);
            model.updateTask(item, state: DownloadState.paused);
            await _save(item);
          }
        } else {
          model.updateTask(task, state: DownloadState.failed, error: '$error');
          await _save(task);
        }
        _changed();
      });
    } finally {
      await _serialize(() async {
        if (_tasks.contains(task) && task.state == DownloadState.downloading) {
          model.updateTask(task, state: DownloadState.queued);
          await _save(task);
          _changed();
        }
      });
    }
  }

  bool _transient(Object error) =>
      error is TimeoutException ||
      error is SocketException ||
      error is SourceException &&
          {'timeout', 'networkError', 'busy'}.contains(error.code);

  /// Refill on every committed page. Backoff never occupies an active slot.
  /// Drain old work before returning so chapters and revisions cannot overlap.
  Future<void> _downloadPages(
    DownloadTask task,
    int revision,
    ReadingChapter chapter,
    List<int> missing,
  ) async {
    final ready = Queue<(int, int)>.from(missing.map((i) => (i, 1)));
    final running = <Future<void>>{};
    final cooling = <Future<void>>{};
    final random = Random();
    final stopped = Completer<void>();
    Object? failure;
    StackTrace? failureStack;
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
              final bytes = await chapter.readPage(index);
              if (!_valid(task, revision)) return;
              await _validateImage(bytes);
              await _serialize(() async {
                if (!_valid(task, revision)) return;
                final target = _page(task.id, index);
                final temporary = File('${target.path}.pending');
                await temporary.writeAsBytes(bytes, flush: true);
                if (await target.exists()) await target.delete();
                await temporary.rename(target.path);
                model.updateTask(task, completed: task.completed + 1);
                _changed();
              });
            } catch (error, stack) {
              if (!_valid(task, revision) || failure != null) return;
              if (attempt < 3 && _transient(error)) {
                late final Future<void> delay;
                delay =
                    Future.any<void>([
                          Future<void>.sync(
                            () => _retryDelay(
                              Duration(
                                milliseconds:
                                    1000 * (1 << (attempt - 1)) +
                                    random.nextInt(251),
                              ),
                            ),
                          ),
                          stopped.future,
                        ])
                        .then((_) {
                          if (_valid(task, revision) && failure == null) {
                            ready.add((index, attempt + 1));
                          }
                        })
                        .catchError((Object error, StackTrace stack) {
                          failure ??= error;
                          failureStack ??= stack;
                        })
                        .whenComplete(() {
                          cooling.remove(delay);
                          wake();
                        });
                cooling.add(delay);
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
        while (ready.isNotEmpty && running.length < concurrency) {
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
    for (final task in _tasks) {
      _invalidate(task);
    }
    try {
      await _networkSubscription?.cancel();
    } finally {
      try {
        await idle;
      } finally {
        model.dispose();
      }
    }
  }
}

class _DownloadedReadingChapter implements ReadingChapter {
  _DownloadedReadingChapter(this._content, this._read);
  final DownloadContent _content;
  final Future<Uint8List> Function(int) _read;
  @override
  String get title => _content.chapter.title;
  @override
  int get pageCount => _content.pageCount;
  @override
  Future<Uint8List> readPage(int index) {
    RangeError.checkValueInInterval(index, 0, pageCount - 1);
    return _read(index);
  }
}
