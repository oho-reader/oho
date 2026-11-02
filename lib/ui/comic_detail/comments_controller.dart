import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../services/comics/comics.dart';

final commentsControllerProvider = Provider.autoDispose
    .family<CommentsController, ComicIdentity>((ref, comic) {
      final controller = CommentsController(ref.watch(comicsProvider), comic);
      ref.onDispose(controller.dispose);
      unawaited(controller.loadNext());
      return controller;
    }, dependencies: [comicsProvider]);

class CommentsController extends ChangeNotifier {
  CommentsController(this.catalog, this.comic);
  final ComicsService catalog;
  final ComicIdentity comic;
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
      final result = await catalog.comments(comic, target);
      if (_disposed) return;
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
