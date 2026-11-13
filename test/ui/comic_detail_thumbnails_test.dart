import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/services/images/comic_thumbnails.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/comic_detail/thumbnail_feedback.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';

const _comic = ComicSummary(
  sourceId: 'site',
  id: '46735',
  title: 'Test gallery',
  readingMode: 'gallery',
);

class _Comics extends ComicRepository {
  bool hasPreviews = true;
  bool failPreparation = false;
  bool failBatch = true;
  int detailCalls = 0;
  int thumbnailCalls = 0;

  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async {
    detailCalls++;
    return ComicDetails(summary);
  }

  @override
  Future<bool> supportsComments(ComicIdentity comic) async => false;

  @override
  Future<ComicThumbnails?> thumbnails(ComicSummary summary) async {
    thumbnailCalls++;
    if (!hasPreviews) return null;
    if (failPreparation) throw StateError('Preparation failed');
    return ComicThumbnails(
      gallery: true,
      fetch: (_) async {
        if (failBatch) throw StateError('Batch failed');
        return {'items': [], 'nextCursor': null};
      },
      read: (_) async => Uint8List(0),
    );
  }
}

void main() {
  testWidgets('unsupported previews hide the entire section', (tester) async {
    final catalog = _Comics()..hasPreviews = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [comicRepositoryProvider.overrideWithValue(catalog)],
        child: const MaterialApp(home: ComicDetailPage(summary: _comic)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Test gallery'), findsOneWidget);
    expect(find.text('预览'), findsNothing);
    expect(find.byType(ThumbnailFeedback), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('completed empty previews hide the entire section', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final catalog = _Comics()..failBatch = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [comicRepositoryProvider.overrideWithValue(catalog)],
        child: const MaterialApp(home: ComicDetailPage(summary: _comic)),
      ),
    );
    await tester.pumpAndSettle();

    expect(catalog.thumbnailCalls, 1);
    expect(find.text('Test gallery'), findsOneWidget);
    expect(find.text('预览'), findsNothing);
    expect(find.byType(ThumbnailFeedback), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test(
    'preparation errors preserve ready details and retry independently',
    () async {
      final catalog = _Comics()..failPreparation = true;
      final model = ComicDetailViewModel(catalog, _comic, null, null);
      addTearDown(model.dispose);
      await model.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(model.ready, isTrue);
      expect(model.thumbnailError, isA<StateError>());
      expect(model.detailError, isNull);
      catalog.failPreparation = false;
      await model.retryThumbnails();
      expect(model.thumbnailError, isNull);
      expect(model.thumbnails, isNotNull);
      expect(catalog.detailCalls, 1);
      expect(catalog.thumbnailCalls, 2);
    },
  );

  testWidgets(
    'batch failure stays local, notifies via Snackbar, and hides empty previews after retry',
    (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final catalog = _Comics();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [comicRepositoryProvider.overrideWithValue(catalog)],
          child: const MaterialApp(home: ComicDetailPage(summary: _comic)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Test gallery'), findsOneWidget);
      expect(find.byTooltip('重试缩略图'), findsOneWidget);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('Batch failed'), findsOneWidget);
      catalog.failBatch = false;
      await tester.tap(find.byTooltip('重试缩略图'));
      await tester.pumpAndSettle();
      expect(find.text('预览'), findsNothing);
      expect(find.byType(ThumbnailFeedback), findsNothing);
      expect(find.byTooltip('重试缩略图'), findsNothing);
      expect(find.text('Test gallery'), findsOneWidget);
      expect(catalog.detailCalls, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty previews show only the fallback icon without an error', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ThumbnailFeedback(onRetry: () {})),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
