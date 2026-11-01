import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../services/comics/comics.dart';
import '../../models/comics/pagination.dart';

final commentsControllerProvider = Provider.autoDispose
    .family<CommentsController, ComicIdentity>((ref, comic) {
      final controller = CommentsController(ref.watch(comicsProvider), comic);
      ref.onDispose(controller.dispose);
      unawaited(controller.load(1));
      return controller;
    }, dependencies: [comicsProvider]);

class CommentsController extends ChangeNotifier {
  CommentsController(this.catalog, this.comic);
  final ComicsService catalog;
  final ComicIdentity comic;
  List<ComicComment>? items;
  int page = 1;
  int? totalPages;
  bool loading = false;
  Object? error;
  int _request = 0;
  bool _disposed = false;

  ComicPaginationState get pagination => ComicPaginationState(
    index: page - 1,
    totalPages: totalPages,
    loading: loading,
    error: error?.toString(),
    pages: {if (items != null) page - 1: ComicPage(items: const [])},
  );

  Future<void> load(int target, {bool refresh = false}) async {
    if (_disposed ||
        loading ||
        target < 1 ||
        (!refresh && totalPages != null && target > totalPages!)) {
      return;
    }
    final request = ++_request;
    page = target;
    items = null;
    error = null;
    loading = true;
    if (refresh) totalPages = null;
    notifyListeners();
    try {
      final result = await catalog.comments(comic, target);
      if (_disposed || request != _request) return;
      items = result.items;
      totalPages = result.totalPages;
    } catch (failure) {
      if (!_disposed && request == _request) error = failure;
    } finally {
      if (!_disposed && request == _request) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> refresh() => load(1, refresh: true);
  @override
  void dispose() {
    _disposed = true;
    _request++;
    super.dispose();
  }
}
