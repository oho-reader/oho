import 'package:flutter/foundation.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/following_repository.dart';

import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/data/services/images/comic_thumbnails.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/data/services/comic_cache.dart';
import 'package:oho/data/services/sources/instance.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/domain/source.dart';

/// Shared access to comic information, covers, directories and readable chapters.
/// Storage and source transport are implementation details, selected by identity.
/// ImportedComicsRepository retains ownership of imports/deletions; SourceRepository owns runtimes.
class ComicRepository implements Listenable {
  ComicRepository({
    this._local,
    this._sources,
    this._downloads,
    this._cache,
    this.following,
    this.log,
    Iterable<ImportedComic> localRecords = const [],
  }) : _localRecords = {for (final comic in localRecords) comic.id: comic};

  final ImportedComicsRepository? _local;
  final SourceRepository? _sources;
  final DownloadRepository? _downloads;
  final ComicCache? _cache;
  final FollowingRepository? following;
  final AppLog? log;
  final _titles = <String, String>{};

  Future<T> _trace<T>(
    ComicIdentity comic,
    String action,
    Future<T> Function() work, {
    String? title,
    Map<String, Object?> fields = const {},
    LogPolicy policy = LogPolicy.operation,
  }) {
    if (title != null) {
      _titles.remove(comic.key);
      _titles[comic.key] = title;
      if (_titles.length > 256) _titles.remove(_titles.keys.first);
    }
    final name = title ?? _titles[comic.key];
    return log?.run(
          'comic',
          action,
          work,
          sourceId: comic.source,
          policy: policy,
          fields: {'comicId': comic.id, 'comicTitle': ?name, ...fields},
          resultFields: (value) => {
            if (value is ChapterContent) ...{
              'chapterTitle': value.title,
              'pages': value.pageCount,
            },
            if (value is ComicDetails) 'comicTitle': value.summary.title,
            if (value is Uint8List) 'bytes': value.length,
            if (value is List && value is! Uint8List) 'count': value.length,
          },
        ) ??
        work();
  }

  /// Observers borrow thumbnail invalidations, not cache or download ownership.
  @override
  void addListener(VoidCallback listener) {
    _cache?.addListener(listener);
    _downloads?.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _cache?.removeListener(listener);
    _downloads?.removeListener(listener);
  }

  final _refreshes =
      <String, Future<({ComicDetails details, ChapterDirectory directory})>>{};
  final _refreshEpochs = <String, int>{};

  /// Fetch everything before touching published metadata or artwork. This never
  /// uses offline fallback, cached details, cached covers or chapter bodies.
  Future<({ComicDetails details, ChapterDirectory directory})>
  refreshInformation(ComicSummary summary) {
    final key = summary.identity.key;
    return _refreshes.putIfAbsent(key, () async {
      try {
        return await _trace(
          summary.identity,
          'refresh_information',
          () => _refreshInformation(summary),
          title: summary.title,
        );
      } finally {
        _refreshes.remove(key);
      }
    });
  }

  Future<({ComicDetails details, ChapterDirectory directory})>
  _refreshInformation(ComicSummary summary) async {
    if (summary.sourceId == 'local') {
      throw const SourceException('unsupported', '本地导入漫画不支持刷新信息');
    }
    final plugin = await _plugin(summary.identity);
    final revision = _revision(summary.sourceId);
    final sourceEpoch = _cache?.sourceEpoch(summary.sourceId);
    final data = await plugin.call('getComic', {'comicId': summary.id}) as Map;
    // Start from the response, not any prior list/detail fields. The source's
    // default reading mode still applies when getComic omits its override.
    final fresh = ComicSummary.fromJson(summary.sourceId, {
      'readingMode': plugin.readingMode,
      ...data,
    });
    final details = ComicDetails.merge(fresh, data);
    if (fresh.id != summary.id) {
      throw const SourceException('invalidData', '漫画详情 ID 不匹配');
    }
    final directory = directoryFromDetails(details);
    final url = fresh.coverUrl;
    final bytes = url == null || url.isEmpty
        ? null
        : await plugin.readCover(url);
    if (_revision(summary.sourceId) != revision ||
        _cache?.sourceEpoch(summary.sourceId) != sourceEpoch) {
      throw const SourceException('invalidData', '漫画源已变化，请重新刷新');
    }
    // Fresh source observations own canonical ingestion. Cover publication must
    // not overwrite that shared content with this staged response.
    final downloadService = _downloads;
    if (downloadService != null) {
      await downloadService.replaceCover(fresh.identity, bytes, () async {});
    }
    await _cache?.replaceDetails(details, revision, bytes);
    _refreshEpochs[fresh.identity.key] =
        (_refreshEpochs[fresh.identity.key] ?? 0) + 1;
    await following?.observe(details.summary, directory.items);
    return (details: details, directory: directory);
  }

  String _revision(String source) =>
      _sources?.registry.categorySources
          .where((entry) => entry.id == source)
          .firstOrNull
          ?.revision ??
      '';
  final Map<String, ImportedComic> _localRecords;

  Future<ImportedComic> _findLocal(String id) async {
    final local = _local;
    final comic = local == null
        ? null
        : (await local.list()).where((comic) => comic.id == id).firstOrNull;
    if (comic == null) throw const SourceException('notFound', '漫画内容不可用');
    return comic;
  }

  Future<SourceInstance> _plugin(ComicIdentity comic) async {
    final sources = _sources;
    if (sources == null) throw const SourceException('notFound', '漫画源不可用');
    return sources.load(comic.source);
  }

  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) => _trace(
    summary.identity,
    'load_details',
    () => _details(summary),
    title: summary.title,
  );

  Future<ComicDetails> _details(ComicSummary summary) async {
    if (summary.sourceId == 'local') {
      final comic = await _findLocal(summary.id);
      final metadata = comic.metadata;
      return ComicDetails(
        comic.summary,
        description: [
          if (metadata.description?.isNotEmpty == true) metadata.description!,
          if (metadata.series != null) '系列：${metadata.series}',
          if (metadata.volume != null) '卷：${metadata.volume}',
          if (metadata.number != null) '期：${metadata.number}',
          if (metadata.originalSource != null)
            '原始来源：${metadata.originalSource}',
        ].join('\n\n'),
        chapters: [
          for (var index = 0; index < comic.chapters.length; index++)
            ChapterInfo(
              id: comic.chapters[index].id,
              title: comic.chapters[index].title,
              order: index,
            ),
        ],
      );
    }
    final epoch = _cache?.comicEpoch(summary.identity);
    final plugin = await _plugin(summary.identity);
    final data = await plugin.call('getComic', {'comicId': summary.id}) as Map;
    final fresh = ComicSummary.fromJson(summary.sourceId, {
      'readingMode': plugin.readingMode,
      ...data,
    });
    if (fresh.id != summary.id) {
      throw const SourceException('invalidData', '漫画详情 ID 不匹配');
    }
    final result = ComicDetails.merge(fresh, data);
    // Cache invalidation may suppress a cache write, never replace this request's
    // successful response with a different request's display snapshot.
    if (_cache?.comicEpoch(summary.identity) == epoch) {
      _cache?.rememberDetails(summary.sourceId, result.summary.toJson());
    }
    await following?.observe(
      result.summary,
      directoryFromDetails(result).items,
    );
    return result;
  }

  Future<ComicThumbnails?> thumbnails(ComicSummary summary) async {
    final comic = summary.identity;
    final offline = _downloads?.forComic(comic) ?? [];
    if (comic.source == 'local' || offline.isNotEmpty) {
      final units = comic.source == 'local'
          ? (await _findLocal(comic.id)).chapters
                .map((c) => (c.id, c.pageCount))
                .toList()
          : offline.map((c) => (c.chapter.id, c.pageCount)).toList();
      final total = units.fold<int>(0, (count, unit) => count + unit.$2);
      return ComicThumbnails(
        gallery: summary.readingMode == 'gallery',
        fetch: (cursor) async {
          final start = cursor == null ? 0 : int.parse(cursor);
          final items = <Map<String, Object?>>[];
          var offset = 0;
          for (
            var unitIndex = 0;
            unitIndex < units.length && items.length < 24;
            unitIndex++
          ) {
            final unit = units[unitIndex];
            final first = (start - offset).clamp(0, unit.$2);
            for (
              var page = first;
              page < unit.$2 && items.length < 24;
              page++
            ) {
              items.add({
                'id': '${unit.$1}/$page',
                'pageIndex': page,
                if (summary.readingMode != 'gallery') 'chapterId': unit.$1,
                'image': {'url': 'https://local.invalid/$unitIndex/$page'},
              });
            }
            offset += unit.$2;
          }
          final end = start + items.length;
          return {'items': items, 'nextCursor': end < total ? '$end' : null};
        },
        read: (request) async {
          final path = Uri.parse(request['url'] as String).pathSegments;
          final unitIndex = int.parse(path[0]);
          final pageIndex = int.parse(path[1]);
          if (comic.source != 'local') {
            return _downloads!.thumbnail(offline[unitIndex], pageIndex);
          }
          return (await chapter(
            comic,
            units[unitIndex].$1,
          )).readPage(pageIndex);
        },
      );
    }
    final plugin = await _plugin(comic);
    if (!plugin.supports('getThumbnails')) return null;
    return ComicThumbnails(
      gallery: summary.readingMode == 'gallery',
      fetch: (cursor) async => await plugin.call('getThumbnails', {
        'comicId': comic.id,
        'cursor': cursor,
      }) as Map,
      read: (request) => _trace(
        comic,
        'load_thumbnail',
        () => plugin.readThumbnail(request),
        title: summary.title,
        fields: {'url': request['url'], 'crop': request['crop']},
      ),
    );
  }

  Future<bool> supportsRecommendations(ComicIdentity comic) async {
    if (comic.source == 'local') return true;
    try {
      return (await _plugin(comic)).supports('getRecommendations');
    } on SourceException catch (error) {
      if ({'notFound', 'disabled'}.contains(error.code)) return false;
      rethrow;
    }
  }

  Future<List<ComicSummary>> recommendations(ComicIdentity comic) =>
      _trace(comic, 'load_recommendations', () => _recommendations(comic));

  Future<List<ComicSummary>> _recommendations(ComicIdentity comic) async {
    if (comic.source == 'local') {
      final record = await _findLocal(comic.id);
      final metadata = record.metadata;
      return [
        if (metadata.originalSource != null &&
            metadata.originalComicId != null &&
            metadata.originalSource != 'local')
          metadata.summary ??
              ComicSummary(
                sourceId: metadata.originalSource!,
                id: metadata.originalComicId!,
                title: record.title,
              ),
      ];
    }
    final plugin = await _plugin(comic);
    final result =
        await plugin.call('getRecommendations', {'comicId': comic.id}) as Map;
    return [
      for (final item in result['items'] as List)
        ComicSummary.fromJson(comic.source, item as Map),
    ];
  }

  Future<bool> supportsLikes(ComicIdentity comic) async {
    if (comic.source == 'local') return false;
    try {
      return (await _plugin(comic)).supports('setLike');
    } on SourceException catch (error) {
      if ({'notFound', 'disabled'}.contains(error.code)) return false;
      rethrow;
    }
  }

  Future<ComicLike> setLike(ComicIdentity comic, bool isLiked) async {
    final plugin = await _plugin(comic);
    final result = await plugin.call('setLike', {
      'comicId': comic.id,
      'isLiked': isLiked,
    }) as Map;
    return ComicLike(
      isLiked: result['isLiked'] as bool,
      likesCount: result['likesCount'] as int?,
    );
  }

  Future<bool> supportsComments(ComicIdentity comic) async {
    if (comic.source == 'local') return false;
    try {
      return (await _plugin(comic)).supports('getComments');
    } on SourceException catch (error) {
      if ({'notFound', 'disabled'}.contains(error.code)) return false;
      rethrow;
    }
  }

  Future<ComicCommentPage> comments(
    ComicIdentity comic,
    int page, {
    String? commentId,
  }) async {
    if (page < 1 || (commentId != null && commentId.trim().isEmpty)) {
      throw const SourceException('invalidData', 'Invalid comment page');
    }
    final plugin = await _plugin(comic);
    return ComicCommentPage(
      await plugin.call(
        commentId == null ? 'getComments' : 'getCommentReplies',
        {'comicId': comic.id, 'page': page, 'commentId': ?commentId},
      ) as Map,
      canReadReplies: plugin.supports('getCommentReplies'),
    );
  }

  /// Sources interpret shortcuts themselves. Resolving never fetches details.
  Future<List<ComicInputSuggestion>> inputSuggestions(String input) async {
    input = input.trim();
    final sources = _sources;
    if (sources == null || input.isEmpty) return [];
    final candidates = sources.registry.inputResolvers;
    final results = await Future.wait([
      for (final source in candidates)
        () async {
          try {
            final identity = await resolveInput(source.id, input);
            if (identity == null) return null;
            final plugin = await _plugin(identity);
            if (!sources.registry.inputResolvers.contains(source)) return null;
            return (
              sourceName: source.name,
              comic: ComicSummary(
                sourceId: identity.source,
                id: identity.id,
                title: identity.id,
                readingMode: plugin.readingMode,
              ),
            );
          } catch (_) {
            // A failing resolver must not hide other sources' shortcuts.
            return null;
          }
        }(),
    ]);
    return results.whereType<ComicInputSuggestion>().toList();
  }

  /// Interpret input using one explicit source; identities remain source-local.
  Future<ComicIdentity?> resolveInput(String sourceId, String input) async {
    final sources = _sources;
    if (sources == null || sourceId == 'local') return null;
    final plugin = await sources.load(sourceId);
    if (!plugin.supports('resolveInput')) return null;
    final result = await plugin.call('resolveInput', {'input': input}) as Map?;
    return result == null
        ? null
        : ComicIdentity(sourceId, result['comicId'] as String);
  }

  /// Direct-input identities do not require a pre-existing list summary.
  Future<ComicDetails> detailsByIdentity(ComicIdentity comic) =>
      _trace(comic, 'load_details', () => _detailsByIdentity(comic));

  Future<ComicDetails> _detailsByIdentity(ComicIdentity comic) async {
    if (comic.source == 'local') {
      return details((await _findLocal(comic.id)).summary);
    }
    final epoch = _cache?.comicEpoch(comic);
    final plugin = await _plugin(comic);
    final data = await plugin.call('getComic', {'comicId': comic.id}) as Map;
    final fresh = ComicSummary.fromJson(comic.source, {
      'readingMode': plugin.readingMode,
      ...data,
    });
    if (fresh.id != comic.id) {
      throw const SourceException('invalidData', '漫画详情 ID 不匹配');
    }
    final result = ComicDetails.merge(fresh, data);
    if (_cache?.comicEpoch(comic) == epoch) {
      _cache?.rememberDetails(comic.source, result.summary.toJson());
    }
    await following?.observe(
      result.summary,
      directoryFromDetails(result).items,
    );
    return result;
  }

  Future<Uint8List> sourceImage(String sourceId, String url) {
    Future<Uint8List> read() async =>
        (await _plugin(ComicIdentity(sourceId, ''))).readCover(url);
    return log?.run(
          'source',
          'read_image',
          read,
          policy: LogPolicy.diagnostic,
          sourceId: sourceId,
          fields: {'url': url},
          resultFields: (bytes) => {'bytes': bytes.length},
        ) ??
        read();
  }

  /// Missing optional cover metadata is normal, not a source failure.
  Future<Uint8List?> cover(ComicSummary summary) => _trace(
    summary.identity,
    'load_cover',
    () => _cover(summary),
    title: summary.title,
    policy: LogPolicy.diagnostic,
  );

  Future<Uint8List?> _cover(ComicSummary summary) async {
    if (summary.sourceId == 'local') {
      if (_local != null) return _local.cover(summary.id);
      return (await chapter(
        summary.identity,
        await directory(summary.identity).first(),
      )).readPage(0);
    }
    final offline = _downloads?.forComic(summary.identity).firstOrNull;
    if (offline != null) return _downloads!.cover(offline);
    if (summary.coverUrl == null || summary.coverUrl!.isEmpty) return null;
    Future<Uint8List> fetch() async =>
        (await _plugin(summary.identity)).readCover(summary.coverUrl!);
    return _cache == null
        ? fetch()
        : _cache.cover(summary, _revision(summary.sourceId), fetch);
  }

  /// Identifies the current thumbnail request, including source invalidations.
  Object thumbnailKey(ComicSummary summary) {
    if (_downloads?.forComic(summary.identity).isNotEmpty == true) {
      return (
        'download',
        summary.identity.key,
        _cache?.comicEpoch(summary.identity),
        _refreshEpochs[summary.identity.key],
      );
    }
    return (
      summary.identity.key,
      summary.coverUrl,
      _revision(summary.sourceId),
      _cache?.sourceEpoch(summary.sourceId),
      _cache?.comicEpoch(summary.identity),
      _refreshEpochs[summary.identity.key],
    );
  }

  void touchThumbnail(ComicSummary summary) {
    if (_downloads?.forComic(summary.identity).isNotEmpty == true) return;
    _cache?.touch(summary, _revision(summary.sourceId));
  }

  Uint8List? cachedThumbnail(ComicSummary summary) {
    if (_downloads?.forComic(summary.identity).isNotEmpty == true) {
      return _downloads!.cachedCover(summary.identity);
    }
    if (summary.sourceId == 'local') return _local?.cachedCover(summary.id);
    return _cache?.peekCover(summary, _revision(summary.sourceId));
  }

  /// Library thumbnails use published downloads when available, otherwise the
  /// source's cover resolver. Chapter caches alone only cover imported comics.
  Future<Uint8List?> thumbnail(ComicSummary summary) => cover(summary);

  ChapterDirectory directoryFromDetails(ComicDetails details) =>
      ChapterDirectory.fromItems(
        details.readingMode == 'gallery'
            ? [const ChapterInfo(id: galleryChapterId, title: '', order: 0)]
            : details.chapters,
      );

  /// Non-detail entry points fetch one complete detail response; detail/read/download
  /// callers reuse directoryFromDetails instead of requesting the source twice.
  ChapterDirectory directory(ComicIdentity comic, {bool gallery = false}) =>
      ChapterDirectory((cursor) async {
        if (gallery) {
          return {
            'items': [
              {'id': galleryChapterId, 'title': '', 'order': 0},
            ],
            'nextCursor': null,
          };
        }
        if (comic.source == 'local') {
          final record = await _findLocal(comic.id);
          return {
            'items': [
              for (var index = 0; index < record.chapters.length; index++)
                {
                  'id': record.chapters[index].id,
                  'title': record.chapters[index].title,
                  'order': index,
                },
            ],
            'nextCursor': null,
          };
        }
        final details = await detailsByIdentity(comic);
        return {
          'items': [
            for (final chapter in directoryFromDetails(details).items)
              chapter.toJson(),
          ],
          'nextCursor': null,
        };
      });

  Future<ChapterContent> chapter(ComicIdentity comic, String chapterId) =>
      _trace(
        comic,
        'load_chapter',
        () => _chapter(comic, chapterId),
        fields: {'chapterId': chapterId},
      );

  Future<ChapterContent> _chapter(ComicIdentity comic, String chapterId) async {
    if (_downloads?.contains(comic, chapterId) == true) {
      log?.record(
        LogLevel.info,
        'comic',
        'offline_chapter',
        policy: LogPolicy.diagnostic,
        sourceId: comic.source,
        fields: {
          'comicId': comic.id,
          'chapterId': chapterId,
          'cacheHit': true,
          'storage': 'download',
        },
      );
      return _downloads!.chapter(comic, chapterId);
    }
    if (comic.source == 'local') {
      final record = await _findLocal(comic.id);
      log?.record(
        LogLevel.info,
        'comic',
        'offline_chapter',
        policy: LogPolicy.diagnostic,
        sourceId: 'local',
        fields: {
          'comicId': comic.id,
          'comicTitle': record.title,
          'chapterId': chapterId,
          'storage': 'import',
        },
      );
      return _local!.chapter(record, chapterId);
    }
    final sources = _sources;
    if (sources == null) throw const SourceException('notFound', '漫画源不可用');
    return sources.chapter(comic, chapterId);
  }

  /// A synchronous thumbnail lookup for an already loaded local-list snapshot.
  /// It never starts network or filesystem discovery during Widget build.
  ChapterContent? cachedChapter(ComicIdentity identity) {
    final comic = identity.source == 'local'
        ? _localRecords[identity.id]
        : null;
    return comic == null || _local == null ? null : _local.chapter(comic);
  }

  Future<ChapterContent?> availableChapter(ComicIdentity identity) async {
    try {
      final result = await chapter(identity, await directory(identity).first());
      await result.readPage(0);
      return result;
    } catch (_) {
      return null;
    }
  }
}
