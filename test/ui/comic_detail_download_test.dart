import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/comics/thumbnails.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/ui/comic_detail/view_model.dart';
import 'package:oho/ui/comic_detail/page.dart';

const _comic = ComicSummary(
  sourceId: 'hitomi',
  id: '1877711',
  title: 'Test gallery',
  readingMode: 'gallery',
);

class _Comics extends ComicRepository {
  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async => ComicDetails(summary);

  @override
  Future<bool> supportsComments(ComicIdentity comic) async => false;

  @override
  Future<DetailThumbnails?> thumbnails(ComicSummary summary) async => null;
}

class _Downloads implements DownloadRepository {
  _Downloads(this.result);
  final DownloadEnqueueResult result;
  final submittedChapters = <ChapterInfo>[];

  @override
  Future<DownloadEnqueueResult> enqueue(
    ComicSummary comic,
    Iterable<ChapterInfo> chapters, {
    Uint8List? cover,
  }) async {
    expect(comic.identity.key, _comic.identity.key);
    submittedChapters.addAll(chapters);
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  for (final (result, message) in [
    (
      const DownloadEnqueueResult(
        added: 1,
        alreadyQueued: 0,
        alreadyDownloaded: 0,
      ),
      '已加入下载队列',
    ),
    (
      const DownloadEnqueueResult(
        added: 0,
        alreadyQueued: 1,
        alreadyDownloaded: 0,
      ),
      '已在下载队列中，请查看队列状态',
    ),
    (
      const DownloadEnqueueResult(
        added: 0,
        alreadyQueued: 0,
        alreadyDownloaded: 1,
      ),
      '已下载完成，请在本地查看',
    ),
  ]) {
    testWidgets('gallery download feedback: $message', (tester) async {
      final downloads = _Downloads(result);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            comicsProvider.overrideWithValue(_Comics()),
            downloadsProvider.overrideWithValue(downloads),
          ],
          child: const MaterialApp(home: ComicDetailPage(summary: _comic)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('下载'));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      if (result.added == 0) {
        expect(find.text('已加入下载队列'), findsNothing);
      }
      expect(
        downloads.submittedChapters.single.id,
        ComicRepository.galleryUnitId,
      );
      expect(tester.takeException(), isNull);
    });
  }

  test(
    'unavailable downloads fail rather than silently report success',
    () async {
      final model = ComicDetailViewModel(ComicRepository(), _comic, null, null);
      addTearDown(model.dispose);
      await expectLater(model.downloadGallery(), throwsStateError);
    },
  );

  for (final result in [
    const DownloadEnqueueResult(
      added: 1,
      alreadyQueued: 0,
      alreadyDownloaded: 0,
    ),
    const DownloadEnqueueResult(
      added: 0,
      alreadyQueued: 1,
      alreadyDownloaded: 0,
    ),
    const DownloadEnqueueResult(
      added: 0,
      alreadyQueued: 0,
      alreadyDownloaded: 1,
    ),
  ]) {
    test(
      'gallery preserves committed enqueue outcome ${result.added}/${result.alreadyQueued}/${result.alreadyDownloaded}',
      () async {
        final downloads = _Downloads(result);
        final model = ComicDetailViewModel(
          ComicRepository(),
          _comic,
          downloads,
          null,
        );
        addTearDown(model.dispose);
        expect(await model.downloadGallery(), same(result));
        expect(
          downloads.submittedChapters.single.id,
          ComicRepository.galleryUnitId,
        );
      },
    );
  }
}
