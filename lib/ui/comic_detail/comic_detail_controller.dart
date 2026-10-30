import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../services/comics/comics.dart';

final comicDetailControllerProvider = Provider.autoDispose
    .family<ComicDetailController, ComicSummary>((ref, summary) {
      final controller = ComicDetailController(
        ref.watch(comicsProvider),
        summary,
      );
      ref.onDispose(controller.dispose);
      unawaited(controller.refresh());
      return controller;
    }, dependencies: [comicsProvider]);

/// Route-scoped presentation state. Fetched directories never go into SQLite.
class ComicDetailController extends ChangeNotifier {
  ComicDetailController(this.catalog, ComicSummary summary)
    : details = ComicDetails(summary) {
    directory = catalog.directory(identity);
  }
  final ComicsService catalog;
  ComicDetails details;
  ComicIdentity get identity => details.summary.identity;
  late ComicDirectoryService directory;
  bool loadingDetails = false;
  bool loadingChapters = false;
  bool expanded = false;
  bool descending = false;
  Object? detailError;
  Object? chapterError;
  bool _disposed = false;

  List<ComicChapter> get visibleChapters {
    final chapters = directory.items;
    final ordered = descending ? chapters.reversed : chapters;
    return (expanded ? ordered : ordered.take(10)).toList();
  }

  bool get canExpand => directory.items.length > 10 || !directory.complete;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    // Refresh never races a pending directory page or reverses stale results.
    if (loadingDetails || loadingChapters) return;
    directory = catalog.directory(identity);
    await Future.wait([loadDetails(), loadChapters()]);
  }

  Future<void> loadDetails() async {
    if (loadingDetails || _disposed) return;
    loadingDetails = true;
    detailError = null;
    _changed();
    try {
      final result = await catalog.details(
        details.summary,
        previousDetails: details,
      );
      if (!_disposed) details = result;
    } catch (error) {
      if (!_disposed) detailError = error;
    } finally {
      loadingDetails = false;
      _changed();
    }
  }

  Future<void> loadChapters() async {
    if (loadingChapters || _disposed) return;
    loadingChapters = true;
    chapterError = null;
    _changed();
    try {
      final target = directory;
      if (descending) {
        await target.loadAll();
      } else {
        do {
          await target.loadNext();
        } while (!_disposed && target.items.length < 10 && !target.complete);
      }
    } catch (error) {
      if (!_disposed) chapterError = error;
    } finally {
      loadingChapters = false;
      _changed();
    }
  }

  void toggleExpanded() {
    expanded = !expanded;
    _changed();
  }

  Future<void> toggleOrder() async {
    if (loadingChapters) return;
    // Reverse only a complete directory, not a misleading reversed first page.
    if (!descending && !directory.complete) {
      loadingChapters = true;
      chapterError = null;
      _changed();
      try {
        await directory.loadAll();
        if (!_disposed) descending = true;
      } catch (error) {
        if (!_disposed) chapterError = error;
      } finally {
        loadingChapters = false;
        _changed();
      }
    } else {
      descending = !descending;
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
