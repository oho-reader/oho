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
    directory = catalog.directory(identity, gallery: isGallery);
  }
  final ComicsService catalog;
  ComicDetails details;
  ComicIdentity get identity => details.summary.identity;
  late ComicDirectoryService directory;
  bool get isGallery => details.readingMode == 'gallery';
  DetailThumbnails? thumbnails;
  bool loadingDetails = false;
  bool canComment = false;
  bool loadingChapters = false;
  String? _selectedGroup;
  bool _hasSelectedGroup = false;
  final _expandedGroups = <String?>{};
  final _descendingGroups = <String?>{};

  Map<String?, String> get chapterGroups => directory.groups;
  String? get selectedGroup =>
      _hasSelectedGroup && chapterGroups.containsKey(_selectedGroup)
      ? _selectedGroup
      : chapterGroups.keys.firstOrNull;
  bool get hasChapterGroups => directory.hasGroups;
  bool get expanded => _expandedGroups.contains(selectedGroup);
  bool get descending => _descendingGroups.contains(selectedGroup);
  Iterable<ComicChapter> get _groupChapters =>
      directory.groupItems(selectedGroup);

  void selectGroup(String? id) {
    if (!chapterGroups.containsKey(id) || selectedGroup == id) return;
    _selectedGroup = id;
    _hasSelectedGroup = true;
    _changed();
  }

  Object? detailError;
  Object? chapterError;
  bool _disposed = false;
  bool _refreshing = false;

  List<ComicChapter> get visibleChapters {
    final chapters = _groupChapters.toList();
    final ordered = descending ? chapters.reversed : chapters;
    return (expanded ? ordered : ordered.take(10)).toList();
  }

  int get groupChapterCount => _groupChapters.length;
  bool get canExpand => groupChapterCount > 10 || !directory.complete;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    // Refresh never races a pending directory page or reverses stale results.
    if (_refreshing || loadingDetails || loadingChapters || _disposed) return;
    _refreshing = true;
    try {
      directory = catalog.directory(identity, gallery: isGallery);
      await loadDetails();
      if (detailError != null || _disposed) return;
      directory = details.offline
          ? catalog.downloads!.directory(identity)
          : catalog.directory(identity, gallery: isGallery);
      if (!isGallery) await loadChapters();
      thumbnails?.removeListener(_changed);
      thumbnails?.dispose();
      thumbnails = null;
      try {
        final result = await catalog.thumbnails(details.summary);
        if (_disposed) {
          result?.dispose();
          return;
        }
        thumbnails = result;
        result?.addListener(_changed);
        await result?.loadNext();
      } catch (_) {
        // An unavailable source must not break the existing detail actions.
      }
      _changed();
    } finally {
      _refreshing = false;
    }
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
      final supported =
          !result.offline && await catalog.supportsComments(identity);
      if (!_disposed) {
        details = result;
        canComment = supported;
      }
    } catch (error) {
      if (!_disposed) detailError = error;
    } finally {
      loadingDetails = false;
      _changed();
    }
  }

  Future<void> loadChapters() async {
    if (isGallery || loadingChapters || _disposed) return;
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
        // Discover every group before presenting tabs or per-group counts.
        if (!_disposed && target.items.any((c) => c.groupId != null)) {
          await target.loadAll();
        }
      }
    } catch (error) {
      if (!_disposed) chapterError = error;
    } finally {
      loadingChapters = false;
      _changed();
    }
  }

  void toggleExpanded() {
    if (expanded) {
      _expandedGroups.remove(selectedGroup);
    } else {
      _expandedGroups.add(selectedGroup);
    }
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
        if (!_disposed) _descendingGroups.add(selectedGroup);
      } catch (error) {
        if (!_disposed) chapterError = error;
      } finally {
        loadingChapters = false;
        _changed();
      }
    } else {
      if (descending) {
        _descendingGroups.remove(selectedGroup);
      } else {
        _descendingGroups.add(selectedGroup);
      }
      _changed();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    thumbnails?.removeListener(_changed);
    thumbnails?.dispose();
    super.dispose();
  }
}
