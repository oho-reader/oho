import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/comics/repository.dart';
import 'package:oho/domain/comic.dart';

final commentsViewModelProvider = Provider.autoDispose
    .family<CommentsViewModel, ComicIdentity>((ref, comic) {
      final controller = CommentsViewModel(ref.watch(comicsProvider), comic);
      ref.onDispose(controller.dispose);
      unawaited(controller.loadNext());
      return controller;
    }, dependencies: [comicsProvider]);

final commentRepliesViewModelProvider = Provider.autoDispose
    .family<CommentsViewModel, (ComicIdentity, String)>((ref, key) {
      final controller = CommentsViewModel(
        ref.watch(comicsProvider),
        key.$1,
        commentId: key.$2,
      );
      ref.onDispose(controller.dispose);
      unawaited(controller.loadNext());
      return controller;
    }, dependencies: [comicsProvider]);

class CommentsViewModel extends ChangeNotifier {
  CommentsViewModel(this.catalog, this.comic, {this.commentId});
  final ComicRepository catalog;
  final ComicIdentity comic;
  final String? commentId;
  bool canReadReplies = false;
  List<ComicComment>? items;
  int page = 0;
  int? totalPages;
  bool loading = false;
  Object? error;
  bool _disposed = false;

  bool get hasMore => totalPages == null || page < totalPages!;

  Future<void> loadNext() => _load();

  Future<void> _load({bool refresh = false}) async {
    if (_disposed || loading || (!refresh && !hasMore)) return;
    final target = refresh ? 1 : page + 1;
    error = null;
    loading = true;
    if (refresh) {
      items = null;
      page = 0;
      totalPages = null;
    }
    notifyListeners();
    try {
      final result = commentId == null
          ? await catalog.comments(comic, target)
          : await catalog.comments(comic, target, commentId: commentId);
      if (_disposed) return;
      canReadReplies = result.canReadReplies;
      final ids = items?.map((item) => item.id).toSet() ?? <String>{};
      items = [
        ...?items,
        for (final item in result.items)
          if (ids.add(item.id)) item,
      ];
      page = target;
      totalPages = result.totalPages;
    } catch (failure) {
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
    super.dispose();
  }
}
