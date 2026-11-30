import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/preferences/comment_filter_preferences.dart';
import 'package:oho/domain/comic.dart';

final commentsViewModelProvider = Provider.autoDispose
    .family<CommentsViewModel, ComicIdentity>(
      (ref, comic) {
        final controller = CommentsViewModel(
          ref.watch(comicRepositoryProvider),
          comic,
          log: ref.watch(appLogProvider),
          filters: ref.watch(commentFilterPreferencesProvider.future),
        );
        ref.onDispose(controller.dispose);
        unawaited(controller.loadNext());
        return controller;
      },
      dependencies: [
        comicRepositoryProvider,
        commentFilterPreferencesProvider,
        appLogProvider,
      ],
    );

final commentRepliesViewModelProvider = Provider.autoDispose
    .family<CommentsViewModel, (ComicIdentity, String)>(
      (ref, key) {
        final controller = CommentsViewModel(
          ref.watch(comicRepositoryProvider),
          key.$1,
          log: ref.watch(appLogProvider),
          commentId: key.$2,
          filters: ref.watch(commentFilterPreferencesProvider.future),
        );
        ref.onDispose(controller.dispose);
        unawaited(controller.loadNext());
        return controller;
      },
      dependencies: [
        comicRepositoryProvider,
        commentFilterPreferencesProvider,
        appLogProvider,
      ],
    );

class CommentsViewModel extends ChangeNotifier {
  CommentsViewModel(
    this.catalog,
    this.comic, {
    this.commentId,
    this.log,
    required Future<CommentFilterPreferences> filters,
  }) : _filtersFuture = filters;

  final AppLog? log;
  final Future<CommentFilterPreferences> _filtersFuture;
  CommentFilterPreferences? _filters;
  final ComicRepository catalog;
  final ComicIdentity comic;
  final String? commentId;
  bool canReadReplies = false;
  List<ComicComment>? _items;
  int page = 0;
  int? totalPages;
  bool loading = false;
  Object? error;
  bool _disposed = false;
  bool _filterEnabled = true;

  bool get filterEnabled => _filterEnabled;
  int get filteredCount => _items?.where(hides).length ?? 0;

  void setFilterEnabled(bool enabled) {
    if (_disposed || _filterEnabled == enabled) return;
    _filterEnabled = enabled;
    _filtersChanged();
  }

  List<ComicComment>? get items =>
      _items?.where((item) => !hides(item)).toList();

  bool hides(ComicComment comment) =>
      _filterEnabled && (_filters?.hides(comment.content) ?? false);
  bool get hasMore => totalPages == null || page < totalPages!;

  void _filtersChanged() {
    if (_disposed) return;
    notifyListeners();
    if (items?.isEmpty == true && hasMore && error == null) {
      unawaited(loadNext());
    }
  }

  Future<void> loadNext() => _load();

  Future<void> _load({bool refresh = false}) async {
    if (_disposed || loading || (!refresh && !hasMore)) return;
    error = null;
    loading = true;
    if (refresh) {
      _items = null;
      page = 0;
      totalPages = null;
    }
    notifyListeners();
    try {
      final filters = await _filtersFuture;
      if (_disposed) return;
      if (_filters == null) {
        _filters = filters;
        filters.addListener(_filtersChanged);
      }
      do {
        final target = page + 1;
        final result = commentId == null
            ? await catalog.comments(comic, target)
            : await catalog.comments(comic, target, commentId: commentId);
        if (_disposed) return;
        canReadReplies = result.canReadReplies;
        final ids = _items?.map((item) => item.id).toSet() ?? <String>{};
        _items = [
          ...?_items,
          for (final item in result.items)
            if (ids.add(item.id)) item,
        ];
        page = target;
        totalPages = result.totalPages;
      } while (items!.isEmpty && hasMore);
    } catch (failure, stack) {
      log?.error(
        'comments',
        'Load comments failed',
        error: failure,
        stack: stack,
        sourceId: comic.source,
      );
      if (!_disposed) error = failure;
    } finally {
      if (!_disposed) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refresh() => _load(refresh: true);

  @override
  void dispose() {
    _disposed = true;
    _filters?.removeListener(_filtersChanged);
    super.dispose();
  }
}
