import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/data/repositories/preferences/comment_filters.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/comic_detail/comments_view_model.dart';

import '../helpers/memory_preferences.dart';

class _Comments extends ComicRepository {
  int? failingPage;
  int requests = 0;
  Completer<void>? gate;

  @override
  Future<ComicCommentPage> comments(
    ComicIdentity comic,
    int page, {
    String? commentId,
  }) async {
    requests++;
    await gate?.future;
    if (page == failingPage) throw StateError('Unavailable');
    return ComicCommentPage({
      'totalPages': 3,
      'canReadReplies': true,
      'items': [
        {
          'id': '$page',
          'author': 'spoiler',
          'content': page < 3 ? 'SPOILER $page' : 'Safe body',
          'replyCount': 12,
        },
      ],
    });
  }
}

void main() {
  for (final commentId in [null, 'parent']) {
    test(
      'toggles filtering of loaded ${commentId ?? 'comments'} locally',
      () async {
        final filters = CommentFilterPreferences(store: MemoryPreferences());
        await filters.add('spoiler');
        final catalog = _Comments();
        final model = CommentsViewModel(
          catalog,
          const ComicIdentity('site', 'comic'),
          filters: Future.value(filters),
          commentId: commentId,
        );
        await model.loadNext();
        expect(model.filterEnabled, isTrue);
        expect(model.filteredCount, 2);
        expect(model.items, hasLength(1));
        final requests = catalog.requests;

        model.setFilterEnabled(false);
        expect(model.filteredCount, 0);
        expect(model.items, hasLength(3));
        expect(model.hides(model.items!.first), isFalse);
        await filters.add('safe');
        expect(model.items, hasLength(3));

        model.setFilterEnabled(true);
        expect(model.items, isEmpty);
        expect(model.filteredCount, 3);
        expect(catalog.requests, requests);
        expect(filters.keywords, ['spoiler', 'safe']);
        model.dispose();
        filters.dispose();
      },
    );
  }

  test(
    'refiltering an empty list advances pages and can exhaust all results',
    () async {
      final filters = CommentFilterPreferences(store: MemoryPreferences());
      final catalog = _Comments();
      final model = CommentsViewModel(
        catalog,
        const ComicIdentity('site', 'comic'),
        filters: Future.value(filters),
      );
      await model.loadNext();
      expect(model.page, 1);
      catalog.gate = Completer<void>();
      await filters.add('spoiler');
      expect(model.loading, isTrue);
      expect(model.items, isEmpty);
      catalog.gate!.complete();
      while (model.loading) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(model.items!.single.content, 'Safe body');
      await filters.add('safe');
      expect(model.items, isEmpty);
      expect(model.hasMore, isFalse);
      await model.refresh();
      expect(model.items, isEmpty);
      expect(model.page, 3);
      model.dispose();
      filters.dispose();
    },
  );
  test(
    'keeps filtered pagination retryable after a later page fails',
    () async {
      final filters = CommentFilterPreferences(store: MemoryPreferences());
      await filters.add('spoiler');
      final catalog = _Comments()..failingPage = 2;
      final model = CommentsViewModel(
        catalog,
        const ComicIdentity('site', 'comic'),
        filters: Future.value(filters),
      );
      await model.loadNext();
      expect(model.error, isA<StateError>());
      expect(model.page, 1);
      expect(model.items, isEmpty);
      catalog.failingPage = null;
      await model.loadNext();
      expect(model.error, isNull);
      expect(model.items!.single.content, 'Safe body');
      model.dispose();
      filters.dispose();
    },
  );

  test('waits for preferences and tolerates disposal during loading', () async {
    final filters = CommentFilterPreferences(store: MemoryPreferences());
    final ready = Completer<CommentFilterPreferences>();
    final model = CommentsViewModel(
      _Comments(),
      const ComicIdentity('site', 'comic'),
      filters: ready.future,
    );
    final loading = model.loadNext();
    expect(model.items, isNull);
    model.dispose();
    ready.complete(filters);
    await loading;
    await filters.add('spoiler');
    filters.dispose();
  });

  for (final commentId in [null, 'parent']) {
    test(
      'filters ${commentId == null ? 'comments' : 'replies'} and skips hidden pages',
      () async {
        final filters = CommentFilterPreferences(store: MemoryPreferences());
        await filters.add('spoiler');
        final model = CommentsViewModel(
          _Comments(),
          const ComicIdentity('site', 'comic'),
          filters: Future.value(filters),
          commentId: commentId,
        );
        await model.loadNext();
        expect(model.items!.map((item) => item.content), ['Safe body']);
        expect(model.items!.single.replyCount, 12);
        expect(model.page, 3);
        expect(model.hasMore, isFalse);
        await filters.remove(0);
        expect(model.items!.map((item) => item.id), ['1', '2', '3']);
        await filters.add('safe');
        expect(model.items!.map((item) => item.id), ['1', '2']);
        model.dispose();
        await filters.add('more');
        filters.dispose();
      },
    );
  }
}
