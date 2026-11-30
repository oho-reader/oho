import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/read_later_repository.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/repositories/comic_repository.dart';
import 'package:oho/data/services/images/comic_thumbnails.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';

final comicDetailViewModelProvider = Provider.autoDispose
    .family<ComicDetailViewModel, ComicSummary>(
      (ref, summary) {
        final controller = ComicDetailViewModel(
          ref.watch(comicRepositoryProvider),
          summary,
          ref.watch(downloadRepositoryProvider),
          ref.watch(readLaterRepositoryProvider),
          log: ref.watch(appLogProvider),
        );
        ref.onDispose(controller.dispose);
        unawaited(controller.refresh());
        return controller;
      },
      dependencies: [
        comicRepositoryProvider,
        downloadRepositoryProvider,
        readLaterRepositoryProvider,
        appLogProvider,
      ],
    );

/// Route-scoped presentation state. Fetched directories never go into SQLite.
class ComicDetailViewModel extends ChangeNotifier {
  ComicDetailViewModel(
    this.catalog,
    ComicSummary summary,
    this.downloads,
    this.readLater, {
    this.log,
  }) : details = ComicDetails(summary) {
    directory = ChapterDirectory.fromItems(const []);
  }
  final AppLog? log;
  final DownloadRepository? downloads;
  final ReadLaterRepository? readLater;
  Future<DownloadEnqueueResult> downloadGallery() async {
    final repository = downloads;
    if (repository == null) throw StateError('下载服务尚未就绪');
    return repository.enqueue(details.summary, [
      ChapterInfo(id: galleryChapterId, title: details.summary.title, order: 0),
    ], cover: await catalog.cachedCover(details.summary));
  }

  Future<void> toggleReadLater(bool included) async {
    if (included) {
      await readLater?.delete([identity]);
    } else {
      await readLater?.add(details.summary);
    }
  }

  Future<void> toggleFollowing(bool included) async {
    if (included) {
      await catalog.following?.delete(identity);
    } else {
      await catalog.following?.add(details.summary, directory.items);
    }
  }

  final ComicRepository catalog;
  ComicDetails details;
  ComicIdentity get identity => details.summary.identity;
  late ChapterDirectory directory;
  bool get isGallery => details.readingMode == 'gallery';
  ComicThumbnails? thumbnails;
  Object? thumbnailPreparationError;
  bool preparingThumbnails = false;
  Object? get thumbnailError => thumbnailPreparationError ?? thumbnails?.error;
  bool loadingDetails = false;
  bool canComment = false;
  bool canLike = false;
  bool liking = false;

  Future<void> toggleLike() async {
    if (_disposed ||
        busy ||
        !canLike ||
        (details.isLiked && !details.canUnlike)) {
      return;
    }
    liking = true;
    _changed();
    try {
      final before = details;
      final result = await catalog.setLike(identity, !before.isLiked);
      if (_disposed) return;
      var count = result.likesCount ?? before.likesCount;
      if (result.likesCount == null &&
          count != null &&
          result.isLiked != before.isLiked) {
        count += result.isLiked ? 1 : -1;
        if (count < 0) count = 0;
      }
      details = details.withLike(
        ComicLike(isLiked: result.isLiked, likesCount: count),
      );
    } finally {
      liking = false;
      _changed();
    }
  }

  List<ComicSummary> recommendations = const [];
  bool hasRecommendations = false;
  bool loadingRecommendations = false;
  Object? recommendationError;
  int _recommendationGeneration = 0;

  Future<void> retryRecommendations() async {
    if (_disposed || loadingRecommendations || recommendationError == null) {
      return;
    }
    await _loadRecommendations();
  }

  Future<void> _loadRecommendations() {
    final logger = log;
    if (logger == null) return _performLoadRecommendations();
    final previous = recommendationError;
    return logger.withContext({
      'comicId': identity.id,
      'comicTitle': details.summary.title,
      if (previous != null) 'retryOf': logger.operationFor(previous),
    }, _performLoadRecommendations);
  }

  Future<void> _performLoadRecommendations() async {
    final generation = ++_recommendationGeneration;
    recommendations = const [];
    recommendationError = null;
    loadingRecommendations = true;
    hasRecommendations = false;
    _changed();
    try {
      final supported = await catalog.supportsRecommendations(identity);
      if (_disposed || generation != _recommendationGeneration) return;
      hasRecommendations = supported;
      if (!supported) return;
      _changed();
      final result = await catalog.recommendations(identity);
      if (_disposed || generation != _recommendationGeneration) return;
      recommendations = result;
    } catch (error, stack) {
      log?.failure(
        'comic',
        'Load recommendations failed',
        error,
        stack,
        sourceId: identity.source,
      );
      if (!_disposed && generation == _recommendationGeneration) {
        hasRecommendations = true;
        recommendationError = error;
      }
    } finally {
      if (!_disposed && generation == _recommendationGeneration) {
        loadingRecommendations = false;
        _changed();
      }
    }
  }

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
  Iterable<ChapterInfo> get _groupChapters =>
      directory.groupItems(selectedGroup);

  void selectGroup(String? id) {
    if (!chapterGroups.containsKey(id) || selectedGroup == id) return;
    _selectedGroup = id;
    _hasSelectedGroup = true;
    _changed();
  }

  Object? detailError;
  bool _disposed = false;
  bool _refreshing = false;
  bool refreshingInformation = false;
  bool get busy =>
      _refreshing || loadingDetails || refreshingInformation || liking;
  bool ready = false;
  int _generation = 0;

  List<ChapterInfo> get visibleChapters {
    final chapters = _groupChapters.toList();
    final ordered = descending ? chapters.reversed : chapters;
    return (expanded ? ordered : ordered.take(10)).toList();
  }

  int get groupChapterCount => _groupChapters.length;
  bool get canExpand => groupChapterCount > 10;
  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    // Mandatory detail refreshes never overlap; recommendations own a separate generation.
    if (busy || _disposed) return;
    _refreshing = true;
    ready = false;
    detailError = null;
    final generation = ++_generation;
    unawaited(_loadRecommendations());
    thumbnails?.removeListener(_changed);
    thumbnails?.dispose();
    thumbnails = null;
    thumbnailPreparationError = null;
    preparingThumbnails = false;
    _changed();
    try {
      await loadDetails();
      if (detailError != null || _disposed) return;
      ready = true;
      unawaited(_prepareThumbnails(generation));
    } finally {
      _refreshing = false;
      _changed();
    }
  }

  /// Manual refresh stages all mandatory data, preserving this page on failure.
  Future<void> refreshInformation() async {
    if (busy || _disposed) return;
    refreshingInformation = true;
    unawaited(_loadRecommendations());
    _changed();
    try {
      final result = await catalog.refreshInformation(details.summary);
      if (_disposed) return;
      details = result.details;
      directory = result.directory;
      detailError = null;
      ready = true;
      thumbnails?.removeListener(_changed);
      thumbnails?.dispose();
      thumbnails = null;
      thumbnailPreparationError = null;
      preparingThumbnails = false;
      final generation = ++_generation;
      _selectedGroup = null;
      _hasSelectedGroup = false;
      _expandedGroups.clear();
      _descendingGroups.clear();
      try {
        canComment = await catalog.supportsComments(identity);
        canLike = await catalog.supportsLikes(identity);
      } catch (_) {
        canComment = false;
        canLike = false;
      }
      if (!_disposed) unawaited(_prepareThumbnails(generation));
    } finally {
      refreshingInformation = false;
      _changed();
    }
  }

  Future<void> retryThumbnails() async {
    if (_disposed || preparingThumbnails) return;
    final current = thumbnails;
    if (current != null) {
      await current.loadNext();
    } else {
      await _prepareThumbnails(_generation);
    }
  }

  Future<void> _prepareThumbnails(int generation) async {
    preparingThumbnails = true;
    thumbnailPreparationError = null;
    _changed();
    try {
      final result = await catalog.thumbnails(details.summary);
      if (_disposed || generation != _generation) {
        result?.dispose();
        return;
      }
      thumbnails = result;
      result?.addListener(_changed);
      // Metadata pages and image bytes load only as the user approaches them.
      _changed();
    } catch (error, stack) {
      log?.failure(
        'comic',
        'Prepare thumbnails failed',
        error,
        stack,
        sourceId: identity.source,
      );
      if (!_disposed && generation == _generation) {
        thumbnailPreparationError = error;
      }
    } finally {
      if (!_disposed && generation == _generation) {
        preparingThumbnails = false;
        _changed();
      }
    }
  }

  Future<void> loadDetails() async {
    if (loadingDetails || liking || _disposed) return;
    loadingDetails = true;
    detailError = null;
    _changed();
    try {
      final result = await catalog.details(
        details.summary,
        previousDetails: details,
      );
      final supported = await catalog.supportsComments(identity);
      final likesSupported = await catalog.supportsLikes(identity);
      if (!_disposed) {
        details = result;
        directory = catalog.directoryFromDetails(result);
        canComment = supported;
        canLike = likesSupported;
      }
    } catch (error, stack) {
      log?.failure(
        'comic',
        'Load comic details failed',
        error,
        stack,
        sourceId: identity.source,
      );
      if (!_disposed) detailError = error;
    } finally {
      loadingDetails = false;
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
    if (descending) {
      _descendingGroups.remove(selectedGroup);
    } else {
      _descendingGroups.add(selectedGroup);
    }
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    thumbnails?.removeListener(_changed);
    thumbnails?.dispose();
    super.dispose();
  }
}
