import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../database/database.dart' as db;
import '../../database/repositories/downloads.dart';
import '../../database/repositories/preferences.dart';
import '../comics/comics.dart';

// Body image URLs are not persisted: sources resolve them again on resume.
class DownloadContent {
  DownloadContent(this.id, this.comic, this.chapter, this.pageCount);
  final String id;
  final ComicSummary comic;
  final ComicChapter chapter;
  final int pageCount;
  String get key => jsonEncode([comic.sourceId, comic.id, chapter.id]);

  String get metadata => jsonEncode({
    'source': comic.sourceId,
    'summary': comic.toJson(),
    'chapter': chapter.id,
    'chapterTitle': chapter.title,
    'order': chapter.order,
    'group': chapter.group,
    'groupId': chapter.groupId,
  });
  static DownloadContent decode(String id, String metadata, int count) {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
      throw const FormatException('无效的下载文件标识');
    }
    final data = jsonDecode(metadata) as Map;
    return DownloadContent(
      id,
      ComicSummary.fromJson(data['source'] as String, data['summary'] as Map),
      ComicChapter(
        id: data['chapter'] as String,
        title: data['chapterTitle'] as String,
        order: data['order'] as num,
        group: data['group'] as String?,
        groupId: data['groupId'] as String?,
      ),
      count,
    );
  }
}

enum DownloadState { queued, downloading, paused, failed }

class DownloadTask {
  DownloadTask(this._content, this._state, [this._error]);
  DownloadContent _content;
  DownloadState _state;
  String? _error;
  int _completed = 0;
  DownloadContent get content => _content;
  DownloadState get state => _state;
  String? get error => _error;
  int get completed => _completed;
  String get id => content.id;
}

/// Single owner of the queue, offline metadata and observable download state.
class DownloadsModel extends ChangeNotifier {
  DownloadsModel(this._repository, {PreferencesRepository? preferences})
    : _preferences = preferences ?? PreferencesRepository();
  static const wifiKey = 'downloads.wifiOnly';
  static const concurrencyKey = 'downloads.concurrency';
  static const defaultConcurrency = 4;
  static const maxConcurrency = 6;
  final DownloadsRepository _repository;
  final PreferencesRepository _preferences;
  final List<DownloadTask> _queue = [];
  final List<DownloadContent> _published = [];
  bool wifiOnly = true;
  int _concurrency = defaultConcurrency;
  int get concurrency => _concurrency;
  bool connected = false;
  bool wifi = false;
  String? error;
  List<DownloadTask> get tasks => List.unmodifiable(_queue);
  List<DownloadContent> get chapters => List.unmodifiable(_published);
  void addTask(DownloadTask task) {
    if (_queue.any(
      (item) => item.content.key == task.content.key || item.id == task.id,
    )) {
      throw ArgumentError('重复的下载任务');
    }
    _queue.add(task);
  }

  void discardChapters(Set<String> ids) =>
      _published.removeWhere((c) => ids.contains(c.id));
  void updateTask(
    DownloadTask task, {
    DownloadContent? content,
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
    task._content = content ?? task._content;
    task._state = state ?? task._state;
    if (completed != null) task._completed = completed;
    if (error != null || clearError) task._error = error;
  }

  bool get networkAllowed => connected && (!wifiOnly || wifi);
  List<DownloadContent> forComic(ComicIdentity comic) =>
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

  Future<void> restore() async {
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
    _published.clear();
    _queue.clear();
    for (final row in await _repository.chapters()) {
      _published.add(
        DownloadContent.decode(row.id, row.metadata, row.pageCount),
      );
    }
    for (final row in await _repository.tasks()) {
      _queue.add(
        DownloadTask(
          DownloadContent.decode(row.id, row.metadata, row.pageCount),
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

  Future<void> saveTask(DownloadTask task) async {
    await _repository.saveTask(
      db.DownloadTaskRecord(
        id: task.id,
        metadata: task.content.metadata,
        state: task.state.name,
        pageCount: task.content.pageCount,
        error: task.error,
      ),
    );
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

  Future<void> publish(DownloadContent content) async {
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
