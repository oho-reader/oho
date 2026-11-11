import 'package:flutter_test/flutter_test.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

DownloadTask _task(int total, int completed, DownloadState state) =>
    DownloadTask(
      ChapterDownloadInfo(
        '$total:$completed',
        const ComicSummary(sourceId: 'site', id: 'comic', title: 'Comic'),
        const ChapterInfo(id: 'chapter', title: 'Chapter', order: 0),
        total,
      ),
      state,
    )..update(completed: completed);

void main() {
  test('progress sums page counts rather than averaging chapters', () {
    final progress = DownloadProgress([
      _task(10, 5, DownloadState.downloading),
      _task(30, 0, DownloadState.queued),
      _task(10, 5, DownloadState.paused),
    ]);
    expect(progress.completed, 10);
    expect(progress.total, 50);
    expect(progress.value, 0.2);
    expect(progress.downloading, isTrue);
    expect(progress.runnable, isTrue);
    expect(progress.paused, isTrue);
  });

  test('a partially unknown total has no misleading percentage', () {
    final progress = DownloadProgress([
      _task(10, 10, DownloadState.paused),
      _task(0, 0, DownloadState.queued),
    ]);
    expect(progress.completed, 10);
    expect(progress.unknownTotal, isTrue);
    expect(progress.value, isNull);
  });

  test('paused and failed work is not runnable', () {
    final progress = DownloadProgress([
      _task(10, 2, DownloadState.paused),
      _task(10, 3, DownloadState.failed),
    ]);
    expect(progress.value, 0.25);
    expect(progress.runnable, isFalse);
    expect(progress.downloading, isFalse);
    expect(progress.failed, isTrue);
  });

  test(
    'completed tasks contribute to totals without changing pending states',
    () {
      final progress = DownloadProgress([
        _task(20, 5, DownloadState.paused),
        _task(10, 10, DownloadState.completed),
      ]);
      expect(progress.completed, 15);
      expect(progress.total, 30);
      expect(progress.value, 0.5);
      expect(progress.paused, isTrue);
      expect(progress.downloading, isFalse);
      expect(progress.runnable, isFalse);
    },
  );

  test('completed tasks do not hide unknown pending totals', () {
    final progress = DownloadProgress([
      _task(0, 0, DownloadState.queued),
      _task(10, 10, DownloadState.completed),
    ]);
    expect(progress.completed, 10);
    expect(progress.unknownTotal, isTrue);
    expect(progress.value, isNull);
  });

  test('empty progress has no percentage', () {
    final progress = DownloadProgress([]);
    expect(progress.value, isNull);
    expect(progress.total, 0);
    expect(progress.completed, 0);
    expect(progress.runnable, isFalse);
  });
}
