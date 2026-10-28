import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../database/database.dart' as db;
import '../database/repositories/downloads.dart';
import '../services/downloads/images.dart';
import 'comics.dart';

// URLs are deliberately not persisted: sources resolve them again on resume.
class DownloadContent {
  DownloadContent(this.id, this.comic, this.chapter, this.pageCount);
  final String id;
  final ComicSummary comic;
  final ComicChapter chapter;
  final int pageCount;
  String get key => jsonEncode([comic.sourceId, comic.id, chapter.id]);

  String get metadata => jsonEncode({
    'source': comic.sourceId,
    'comic': comic.id,
    'title': comic.title,
    'chapter': chapter.id,
    'chapterTitle': chapter.title,
    'order': chapter.order,
    'group': chapter.group,
  });
  static DownloadContent decode(String id, String metadata, int count) {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
      throw const FormatException('无效的下载文件标识');
    }
    final data = jsonDecode(metadata) as Map;
    return DownloadContent(
      id,
      ComicSummary(
        sourceId: data['source'] as String,
        id: data['comic'] as String,
        title: data['title'] as String,
      ),
      ComicChapter(
        id: data['chapter'] as String,
        title: data['chapterTitle'] as String,
        order: data['order'] as num,
        group: data['group'] as String?,
      ),
      count,
    );
  }
}

enum DownloadState { queued, downloading, paused, failed }

class DownloadTask {
  DownloadTask(this._content, this._state, [this._error]);
  DownloadContent _content;
  DownloadContent get content => _content;
  DownloadState _state;
  String? _error;
  int _completed = 0;
  int _revision = 0;
  String get id => content.id;
  DownloadState get state => _state;
  String? get error => _error;
  int get completed => _completed;
}

/// Owns durable queue, private checkpoints and published offline chapters.
/// All mutations (including file commits) are serialized; network work never
/// holds that lock. Revision checks discard late results after pause/cancel.
class Downloads extends ChangeNotifier {
  Downloads(
    this._repository,
    this._directory, {
    required this._loadChapter,
    SharedPreferencesAsync? preferences,
    Future<void> Function(Uint8List)? validateImage,
  }) : _preferences = preferences ?? SharedPreferencesAsync(),
       _validateImage = validateImage ?? validateDownloadedImage;

  static const wifiKey = 'downloads.wifiOnly';
  final DownloadsRepository _repository;
  final Directory _directory;
  final Future<ReadingChapter> Function(ComicIdentity, String) _loadChapter;
  final SharedPreferencesAsync _preferences;
  final Future<void> Function(Uint8List) _validateImage;
  final _tasks = <DownloadTask>[];
  final _chapters = <DownloadContent>[];
  Future<void>? _mutations;
  Future<void>? _closing;
  Future<void>? _worker;
  StreamSubscription<List<ConnectivityResult>>? _networkSubscription;
  bool _wifiOnly = true;
  bool _connected = false;
  bool _wifi = false;
  bool _closed = false;
  String? _error;
  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  List<DownloadContent> get chapters => List.unmodifiable(_chapters);
  bool get wifiOnly => _wifiOnly;
  bool get networkAllowed => _connected && (!_wifiOnly || _wifi);
  String? get error => _error;

  List<DownloadContent> forComic(ComicIdentity comic) =>
      _chapters.where((c) => c.comic.identity.key == comic.key).toList()
        ..sort((a, b) => a.chapter.order.compareTo(b.chapter.order));

  ComicDirectory directory(ComicIdentity comic) => ComicDirectory(
    (_) async => {
      'items': [
        for (final content in forComic(comic))
          {
            'id': content.chapter.id,
            'title': content.chapter.title,
            'order': content.chapter.order,
          },
      ],
      'nextCursor': null,
    },
  );

  Future<Uint8List> cover(DownloadContent content) =>
      _page(content.id, 0).readAsBytes();

  bool contains(ComicIdentity comic, String chapterId) => _chapters.any(
    (c) => c.comic.identity.key == comic.key && c.chapter.id == chapterId,
  );
  bool pending(ComicIdentity comic, String chapterId) => _tasks.any(
    (t) =>
        t.content.comic.identity.key == comic.key &&
        t.content.chapter.id == chapterId,
  );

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

  Future<void> _save(DownloadTask task) => _repository.saveTask(
    db.DownloadTaskRecord(
      id: task.id,
      metadata: task.content.metadata,
      state: task.state.name,
      pageCount: task.content.pageCount,
      error: task.error,
    ),
  );

  Future<void> initialize({bool monitorNetwork = true}) async {
    await _directory.create(recursive: true);
    _wifiOnly = await _preferences.getBool(wifiKey) ?? true;
    for (final row in await _repository.chapters()) {
      _chapters.add(
        DownloadContent.decode(row.id, row.metadata, row.pageCount),
      );
    }
    for (final row in await _repository.tasks()) {
      final content = DownloadContent.decode(
        row.id,
        row.metadata,
        row.pageCount,
      );
      final task = DownloadTask(content, DownloadState.paused, row.error);
      task._completed = await _count(content);
      _tasks.add(task);
      await _save(task);
    }
    final ids = {..._tasks.map((t) => t.id), ..._chapters.map((c) => c.id)};
    await for (final entry in _directory.list(followLinks: false)) {
      if (!ids.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      } else if (entry is Directory) {
        await for (final file in entry.list(followLinks: false)) {
          if (file.path.endsWith('.pending')) await file.delete();
        }
      }
    }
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
    final wasAllowed = networkAllowed;
    _connected = connected;
    _wifi = wifi;
    if (wasAllowed && !networkAllowed) {
      for (final task in _tasks) {
        task._revision++;
      }
    }
    _changed();
    _pump();
  }

  Future<void> setWifiOnly(bool value) => _serialize(() async {
    await _preferences.setBool(wifiKey, value);
    _wifiOnly = value;
    for (final task in _tasks) {
      task._revision++;
    }
    _changed();
    _pump();
  });

  Future<void> enqueue(ComicSummary comic, Iterable<ComicChapter> chapters) =>
      _serialize(() async {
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
          _tasks.add(task);
        }
        _changed();
        _pump();
      });

  Future<void> pause([String? id]) => _serialize(() async {
    for (final task in _tasks.where((t) => id == null || t.id == id)) {
      task._revision++;
      task._state = DownloadState.paused;
      await _save(task);
    }
    _changed();
  });
  Future<void> resume([String? id]) => _serialize(() async {
    _error = null;
    for (final task in _tasks.where((t) => id == null || t.id == id)) {
      if (task.state == DownloadState.downloading ||
          task.state == DownloadState.queued) {
        continue;
      }
      task._revision++;
      task._state = DownloadState.queued;
      task._error = null;
      await _save(task);
    }
    _changed();
    _pump();
  });
  Future<void> cancel(String id) => _serialize(() async {
    final task = _tasks.where((t) => t.id == id).firstOrNull;
    if (task == null) return;
    await _repository.removeTask(id);
    task._revision++;
    _tasks.remove(task);
    await _removeFiles(id);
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

  Future<void> deleteChapters(Set<String> ids) => _serialize(() async {
    final selected = _chapters.where((c) => ids.contains(c.id)).toList();
    await _repository.removeChapters(selected.map((c) => c.id).toSet());
    _chapters.removeWhere((c) => ids.contains(c.id));
    _changed();
    for (final content in selected) {
      await _removeFiles(content.id);
    }
  });

  /// Validates the entire chapter before exposing even its first page.
  Future<ReadingChapter> chapter(ComicIdentity comic, String chapterId) async {
    final content = forComic(comic)
        .where((c) => c.chapter.id == chapterId)
        .firstOrNull;
    if (content == null) throw StateError('本地没有完整下载此章节');
    try {
      for (var i = 0; i < content.pageCount; i++) {
        await _validateImage(await _page(content.id, i).readAsBytes());
      }
    } catch (_) {
      throw StateError('章节文件缺失或损坏，请在本地删除后重新下载');
    }
    return _DownloadedReadingChapter(
      content,
      (i) => _page(content.id, i).readAsBytes(),
    );
  }

  bool _valid(DownloadTask task, int revision) =>
      !_closed &&
      networkAllowed &&
      _tasks.contains(task) &&
      task._revision == revision &&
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
    final revision = task._revision;
    try {
      final started = await _serialize(() async {
        if (_closed ||
            !_tasks.contains(task) ||
            task._revision != revision ||
            task.state != DownloadState.queued) {
          return false;
        }
        task._state = DownloadState.downloading;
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
        task._content = DownloadContent(
          task.id,
          task.content.comic,
          task.content.chapter,
          chapter.pageCount,
        );
        await _folder(task.id).create(recursive: true);
        task._completed = await _count(task.content);
        await _save(task);
        _changed();
      });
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
        task._completed = chapter.pageCount - missing.length;
        _changed();
      });
      for (var offset = 0; offset < missing.length; offset += 2) {
        if (!_valid(task, revision)) return;
        await Future.wait(
          missing.skip(offset).take(2).map((index) async {
            Uint8List? bytes;
            for (var attempt = 0; attempt < 3; attempt++) {
              if (!_valid(task, revision)) return;
              try {
                bytes = await chapter.readPage(index);
                await _validateImage(bytes);
                break;
              } on FileSystemException {
                rethrow;
              } catch (_) {
                if (attempt == 2) rethrow;
              }
            }
            if (bytes == null) return;
            await _serialize(() async {
              if (!_valid(task, revision)) return;
              final target = _page(task.id, index);
              final temporary = File('${target.path}.pending');
              await temporary.writeAsBytes(bytes!, flush: true);
              if (await target.exists()) await target.delete();
              await temporary.rename(target.path);
              task._completed++;
              _changed();
            });
          }),
        );
      }
      await _serialize(() async {
        if (!_valid(task, revision)) return;
        if (await _count(task.content) != chapter.pageCount) {
          throw StateError('章节图片不完整');
        }
        await _repository.publish(
          db.DownloadedChapterRecord(
            id: task.id,
            metadata: task.content.metadata,
            pageCount: chapter.pageCount,
          ),
        );
        _chapters.add(task.content);
        _tasks.remove(task);
        _changed();
      });
    } catch (error) {
      await _serialize(() async {
        if (!_tasks.contains(task) || task._revision != revision || _closed) {
          return;
        }
        if (error is FileSystemException &&
            {28, 112, 39}.contains(error.osError?.errorCode)) {
          _error = '存储空间不足，请释放空间后手动继续';
          for (final item in _tasks) {
            item._revision++;
            item._state = DownloadState.paused;
            await _save(item);
          }
        } else {
          task._state = DownloadState.failed;
          task._error = '$error';
          await _save(task);
        }
        _changed();
      });
    } finally {
      await _serialize(() async {
        if (_tasks.contains(task) && task.state == DownloadState.downloading) {
          task._state = DownloadState.queued;
          await _save(task);
          _changed();
        }
      });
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
      task._revision++;
    }
    await _networkSubscription?.cancel();
    await idle;
    super.dispose();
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
