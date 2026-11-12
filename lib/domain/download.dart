import 'dart:convert';

import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';

/// Committed enqueue outcomes, including chapters skipped without a new task.
class DownloadEnqueueResult {
  const DownloadEnqueueResult({
    required this.added,
    required this.alreadyQueued,
    required this.alreadyDownloaded,
  });

  final int added;
  final int alreadyQueued;
  final int alreadyDownloaded;
}

// Body image URLs are not persisted: sources resolve them again on resume.
class ChapterDownloadInfo {
  ChapterDownloadInfo(this.id, this.comic, this.chapter, this.pageCount);
  final String id;
  final ComicSummary comic;
  final ChapterInfo chapter;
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
  static ChapterDownloadInfo decode(String id, String metadata, int count) {
    if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
      throw const FormatException('无效的下载文件标识');
    }
    final data = jsonDecode(metadata) as Map;
    return ChapterDownloadInfo(
      id,
      ComicSummary.fromJson(data['source'] as String, data['summary'] as Map),
      ChapterInfo(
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

/// Page progress for a queue, including retained completed chapters.
class DownloadProgress {
  DownloadProgress(Iterable<DownloadTask> tasks) {
    for (final task in tasks) {
      completed += task.completed;
      total += task.content.pageCount;
      unknownTotal |= task.content.pageCount == 0;
      downloading |= task.state == DownloadState.downloading;
      failed |= task.state == DownloadState.failed;
      paused |= task.state == DownloadState.paused;
      runnable |=
          task.state == DownloadState.queued ||
          task.state == DownloadState.downloading;
    }
  }

  int completed = 0;
  int total = 0;
  bool unknownTotal = false;
  bool downloading = false;
  bool failed = false;
  bool paused = false;
  bool runnable = false;
  double? get value =>
      total > 0 && !unknownTotal ? (completed / total).clamp(0.0, 1.0) : null;
}

enum DownloadState { queued, downloading, paused, failed, completed }

class DownloadTask {
  DownloadTask(this._content, this._state, [this._error]);
  ChapterDownloadInfo _content;
  DownloadState _state;
  String? _error;
  int _completed = 0;
  ChapterDownloadInfo get content => _content;
  DownloadState get state => _state;
  String? get error => _error;
  int get completed => _completed;
  void update({
    ChapterDownloadInfo? content,
    DownloadState? state,
    int? completed,
    String? error,
    bool clearError = false,
  }) {
    _content = content ?? _content;
    _state = state ?? _state;
    if (completed != null) _completed = completed;
    if (error != null || clearError) _error = error;
  }

  String get id => content.id;
}
