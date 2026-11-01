import 'dart:typed_data';

import '../../models/comics/comics.dart';
import '../downloads/downloads.dart';
import '../source/catalog.dart';
import 'directory.dart';
import 'local.dart';

export '../../models/comics/comics.dart';
export '../../models/comics/local.dart';
export 'directory.dart';
export 'local.dart';

/// Shared access to comic information, covers, directories and readable chapters.
/// Storage and source transport are implementation details, selected by identity.
/// LocalComicsService retains ownership of imports/deletions; SourceService owns runtimes.
class ComicsService {
  ComicsService({
    this._local,
    this._sources,
    this.downloads,
    Iterable<LocalComic> localRecords = const [],
  }) : _localRecords = {for (final comic in localRecords) comic.id: comic};

  final LocalComicsService? _local;
  final SourceService? _sources;
  final DownloadService? downloads;
  final Map<String, LocalComic> _localRecords;

  Future<LocalComic> _findLocal(String id) async {
    final local = _local;
    final comic = local == null
        ? null
        : (await local.list()).where((comic) => comic.id == id).firstOrNull;
    if (comic == null) throw const SourceException('notFound', '漫画内容不可用');
    return comic;
  }

  Future<SourcePlugin> _plugin(ComicIdentity comic) async {
    final sources = _sources;
    if (sources == null) throw const SourceException('notFound', '漫画源不可用');
    return sources.load(comic.source);
  }

  Future<ComicDetails> details(
    ComicSummary summary, {
    ComicDetails? previousDetails,
  }) async {
    if (summary.sourceId == 'local') {
      return ComicDetails((await _findLocal(summary.id)).summary);
    }
    final plugin = await _plugin(summary.identity);
    return ComicDetails.merge(
      summary,
      await plugin.call('getComic', {'comicId': summary.id}) as Map,
      previousDetails: previousDetails,
    );
  }

  Future<bool> supportsComments(ComicIdentity comic) async =>
      comic.source != 'local' && (await _plugin(comic)).supports('getComments');

  Future<ComicCommentPage> comments(ComicIdentity comic, int page) async {
    if (page < 1) {
      throw const SourceException('invalidData', 'Invalid comment page');
    }
    return ComicCommentPage(
      await (await _plugin(comic))
              .call('getComments', {'comicId': comic.id, 'page': page})
          as Map,
    );
  }

  /// Only the explicitly selected source interprets input. No cross-source guessing.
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
  Future<ComicDetails> detailsByIdentity(ComicIdentity comic) async {
    if (comic.source == 'local') {
      return ComicDetails((await _findLocal(comic.id)).summary);
    }
    final data = await (await _plugin(
      comic,
    )).call('getComic', {'comicId': comic.id}) as Map;
    return ComicDetails.merge(
      ComicSummary(sourceId: comic.source, id: comic.id, title: comic.id),
      data,
    );
  }

  Future<Uint8List> sourceImage(String sourceId, String url) async =>
      (await _plugin(ComicIdentity(sourceId, ''))).readCover(url);

  /// Missing optional cover metadata is normal, not a source failure.
  Future<Uint8List?> cover(ComicSummary summary) async {
    if (summary.sourceId == 'local') {
      return (await chapter(summary.identity, 'main')).readPage(0);
    }
    if (summary.coverUrl == null || summary.coverUrl!.isEmpty) return null;
    return (await _plugin(summary.identity)).readCover(summary.coverUrl!);
  }

  /// Library thumbnails use published downloads when available, otherwise the
  /// source's cover resolver. Chapter caches alone only cover imported comics.
  Future<Uint8List?> thumbnail(ComicSummary summary) async {
    if (summary.sourceId == 'local') return cover(summary);
    final offline = downloads?.forComic(summary.identity).firstOrNull;
    if (offline != null) return downloads!.cover(offline);
    final resolved = summary.coverUrl == null || summary.coverUrl!.isEmpty
        ? (await details(summary)).summary
        : summary;
    return cover(resolved);
  }

  ComicDirectoryService directory(ComicIdentity comic) =>
      ComicDirectoryService((cursor) async {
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
        return await (await _plugin(comic))
                .call('getChapters', {'comicId': comic.id, 'cursor': cursor})
            as Map;
      });

  Future<ReadingChapter> chapter(ComicIdentity comic, String chapterId) async {
    if (downloads?.contains(comic, chapterId) == true) {
      return downloads!.chapter(comic, chapterId);
    }
    if (comic.source == 'local') {
      final record = await _findLocal(comic.id);
      return _local!.chapter(record, chapterId);
    }
    final data = await (await _plugin(
      comic,
    )).call('getChapter', {'comicId': comic.id, 'chapterId': chapterId}) as Map;
    return _SourceChapter(this, comic, chapterId, data);
  }

  /// A synchronous thumbnail lookup for an already loaded local-list snapshot.
  /// It never starts network or filesystem discovery during Widget build.
  ReadingChapter? cachedChapter(ComicIdentity identity) {
    final comic = identity.source == 'local'
        ? _localRecords[identity.id]
        : null;
    return comic == null || _local == null ? null : _local.chapter(comic);
  }

  Future<ReadingChapter?> availableChapter(ComicIdentity identity) async {
    try {
      final result = await chapter(identity, 'main');
      await result.readPage(0);
      return result;
    } catch (_) {
      return null;
    }
  }
}

class _SourceChapter implements ReadingChapter {
  _SourceChapter(this._catalog, this._comic, this._chapterId, Map data)
    : title = data['title'] as String,
      _pages = [
        for (final page in data['pages'] as List)
          Map<String, Object?>.from(page as Map),
      ];
  final ComicsService _catalog;
  final ComicIdentity _comic;
  final String _chapterId;
  final List<Map<String, Object?>> _pages;
  @override
  final String title;
  @override
  int get pageCount => _pages.length;
  @override
  Future<Uint8List> readPage(int index) async {
    RangeError.checkValidIndex(index, _pages, 'index');
    return (await _catalog._plugin(_comic)).readImage({
      'comicId': _comic.id,
      'chapterId': _chapterId,
      'pageIndex': index,
      'page': _pages[index],
    });
  }
}
