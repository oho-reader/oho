import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/services/images/comic_thumbnails.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/comic_detail/comic_detail_view_model.dart';

const _comic = ComicSummary(sourceId: 'site', id: 'book', title: 'Comic');
const _recommended = ComicSummary(
  sourceId: 'site',
  id: 'other',
  title: 'Recommended comic',
);
const _chapters = [ChapterInfo(id: 'first', title: 'First chapter', order: 1)];

class _Comics extends ComicRepository {
  bool supported = true;
  int detailCalls = 0;
  int recommendationCalls = 0;
  int refreshCalls = 0;
  Future<ComicDetails> Function()? detailResponse;
  Future<List<ComicSummary>> Function() recommendationResponse = () async => [
    _recommended,
  ];

  @override
  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async {
    detailCalls++;
    return detailResponse == null
        ? ComicDetails(summary, chapters: _chapters)
        : detailResponse!();
  }

  @override
  Future<bool> supportsRecommendations(ComicIdentity comic) async => supported;
  @override
  Future<List<ComicSummary>> recommendations(ComicIdentity comic) {
    recommendationCalls++;
    return recommendationResponse();
  }

  @override
  Future<bool> supportsComments(ComicIdentity comic) async => false;
  @override
  Future<bool> supportsLikes(ComicIdentity comic) async => false;
  @override
  Future<ComicThumbnails?> thumbnails(ComicSummary summary) async => null;
  @override
  Future<({ComicDetails details, ChapterDirectory directory})>
  refreshInformation(ComicSummary summary) async {
    refreshCalls++;
    final result = await details(summary);
    return (details: result, directory: directoryFromDetails(result));
  }
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('detail and recommendations start in parallel; slow recommendations never block reading', () async {
    final catalog = _Comics();
    final details = Completer<ComicDetails>();
    final recommendations = Completer<List<ComicSummary>>();
    catalog.detailResponse = () => details.future;
    catalog.recommendationResponse = () => recommendations.future;
    final model = ComicDetailViewModel(catalog, _comic, null, null);
    addTearDown(model.dispose);
    final loading = model.refresh();
    await _settle();
    expect(catalog.detailCalls, 1);
    expect(catalog.recommendationCalls, 1);
    details.complete(ComicDetails(_comic, chapters: _chapters));
    await loading;
    expect(model.ready, isTrue);
    expect(model.directory.complete, isTrue);
    expect(model.directory.items.single.id, 'first');
    expect(model.loadingRecommendations, isTrue);
    recommendations.complete([_recommended]);
    await _settle();
    expect(model.recommendations.single.id, 'other');
    expect(model.loadingRecommendations, isFalse);
  });

  test('unsupported source never requests recommendations', () async {
    final catalog = _Comics()..supported = false;
    final model = ComicDetailViewModel(catalog, _comic, null, null);
    addTearDown(model.dispose);
    await model.refresh();
    await _settle();
    expect(model.ready, isTrue);
    expect(model.hasRecommendations, isFalse);
    expect(catalog.recommendationCalls, 0);
    await model.retryRecommendations();
    expect(catalog.recommendationCalls, 0);
  });

  test(
    'failure clears old recommendations; only failures may retry independently',
    () async {
      final catalog = _Comics();
      final model = ComicDetailViewModel(catalog, _comic, null, null);
      addTearDown(model.dispose);
      await model.refresh();
      await _settle();
      expect(model.recommendations, [_recommended]);
      await model.retryRecommendations();
      expect(catalog.recommendationCalls, 1);
      final error = StateError('Recommendations unavailable');
      catalog.recommendationResponse = () async => throw error;
      await model.refreshInformation();
      await _settle();
      expect(catalog.refreshCalls, 1);
      expect(catalog.recommendationCalls, 2);
      expect(model.ready, isTrue);
      expect(model.detailError, isNull);
      expect(model.recommendations, isEmpty);
      expect(model.recommendationError, same(error));
      catalog.recommendationResponse = () async => [];
      await model.retryRecommendations();
      expect(catalog.recommendationCalls, 3);
      expect(catalog.detailCalls, 2);
      expect(model.recommendationError, isNull);
      expect(model.recommendations, isEmpty);
      await model.retryRecommendations();
      expect(catalog.recommendationCalls, 3);
    },
  );

  test('late recommendation responses cannot overwrite newer whole-page refresh results', () async {
    final catalog = _Comics();
    final old = Completer<List<ComicSummary>>();
    catalog.recommendationResponse = () => old.future;
    final model = ComicDetailViewModel(catalog, _comic, null, null);
    addTearDown(model.dispose);
    await model.refresh();
    catalog.recommendationResponse = () async => [];
    await model.refreshInformation();
    await _settle();
    old.complete([_recommended]);
    await _settle();
    expect(model.recommendations, isEmpty);
    expect(model.recommendationError, isNull);
    expect(model.loadingRecommendations, isFalse);
  });

  test(
    'disposing a page ignores outstanding recommendation failures',
    () async {
      final catalog = _Comics();
      final pending = Completer<List<ComicSummary>>();
      catalog.recommendationResponse = () => pending.future;
      final model = ComicDetailViewModel(catalog, _comic, null, null);
      await model.refresh();
      model.dispose();
      pending.completeError(StateError('Late failure'));
      await _settle();
    },
  );

  for (final supported in [false, true]) {
    testWidgets(
      'recommendation retry appears only on section failure, supported: $supported',
      (tester) async {
        tester.view.physicalSize = const Size(800, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final catalog = _Comics()..supported = supported;
        catalog.recommendationResponse = () async =>
            throw StateError('Recommendations unavailable');
        await tester.pumpWidget(
          ProviderScope(
            overrides: [comicRepositoryProvider.overrideWithValue(catalog)],
            child: const MaterialApp(home: ComicDetailPage(summary: _comic)),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('First chapter'), findsOneWidget);
        expect(
          find.textContaining('推荐加载失败'),
          supported ? findsOneWidget : findsNothing,
        );
        expect(find.text('重试'), supported ? findsOneWidget : findsNothing);
        if (supported) {
          catalog.recommendationResponse = () async => [];
          await tester.tap(find.text('重试'));
          await tester.pumpAndSettle();
          expect(catalog.recommendationCalls, 2);
          expect(catalog.detailCalls, 1);
          expect(find.text('重试'), findsNothing);
          expect(find.textContaining('推荐加载失败'), findsNothing);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
