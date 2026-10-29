import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../database/database.dart' as db;
import '../database/repositories/local.dart';
import '../services/import/archive.dart';
import 'downloads.dart';
import 'history.dart';
import 'sources.dart';

/// List metadata shared by imported comics and source-provided comics.
class ComicSummary {
  const ComicSummary({
    required this.sourceId,
    required this.id,
    required this.title,
    this.coverUrl,
    this.authors = const [],
    this.tags = const [],
  });

  ComicSummary.fromJson(this.sourceId, Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      coverUrl = data['coverUrl'] as String?,
      authors = [
        for (final tag in data['tags'] as List? ?? const [])
          if ((tag as Map)['kind'] == 'author') tag['name'] as String,
      ],
      tags = [
        for (final tag in data['tags'] as List? ?? const [])
          if ((tag as Map)['kind'] != 'author') tag['name'] as String,
      ];

  final String sourceId;
  final String id;
  final String title;
  final String? coverUrl;
  final List<String> authors;
  final List<String> tags;
  ComicIdentity get identity => ComicIdentity(sourceId, id);
}

/// Detail responses merge omitted fields, while explicit null clears them.
class ComicDetails {
  ComicDetails(this.summary, {this.description, this.status});
  final ComicSummary summary;
  final String? description;
  final String? status;

  factory ComicDetails.merge(
    ComicSummary previous,
    Map data, {
    ComicDetails? previousDetails,
  }) {
    if (data['id'] != previous.id) {
      throw const SourceException('invalidData', '漫画详情 ID 不匹配');
    }
    return ComicDetails(
      ComicSummary.fromJson(previous.sourceId, {
        'id': previous.id,
        'title': previous.title,
        'coverUrl': previous.coverUrl,
        'tags': [
          for (final author in previous.authors)
            {'kind': 'author', 'name': author},
          for (final tag in previous.tags) {'kind': 'genre', 'name': tag},
        ],
        ...data,
      }),
      description: data.containsKey('description')
          ? data['description'] as String?
          : previousDetails?.description,
      status: data.containsKey('status')
          ? data['status'] as String?
          : previousDetails?.status,
    );
  }
}

class ComicChapter {
  const ComicChapter({
    required this.id,
    required this.title,
    required this.order,
    this.group,
  });
  ComicChapter.fromJson(Map data)
    : id = data['id'] as String,
      title = data['title'] as String,
      order = data['order'] as num,
      group = (data['group'] as Map?)?['title'] as String?;
  final String id;
  final String title;
  final num order;
  final String? group;
}

/// Stable comic identity, independent of any list or reading entry point.
class ComicIdentity {
  const ComicIdentity(this.source, this.id);
  const ComicIdentity.local(String id) : this('local', id);

  final String source;
  final String id;

  String get key => jsonEncode([source, id]);
}

/// One chapter in logical reading order, independent of its storage or source.
///
/// [pageCount] must be positive and stable for this instance. [readPage] accepts
/// a zero-based index and returns encoded image bytes. Calls may be concurrent,
/// may fail asynchronously, and may be repeated to retry a failed page. The
/// implementation owns any source authentication, transport and temporary cache.
abstract interface class ReadingChapter {
  String get title;
  int get pageCount;
  Future<Uint8List> readPage(int index);
}

/// Reads normalized page files, independent of how the comic was imported.
class _LocalChapter implements ReadingChapter {
  const _LocalChapter({
    required this.title,
    required this._directory,
    required this.pageCount,
  });

  @override
  final String title;
  final Directory _directory;
  @override
  final int pageCount;

  @override
  Future<Uint8List> readPage(int index) async {
    RangeError.checkValueInInterval(index, 0, pageCount - 1, 'index');
    return File(p.join(_directory.path, '$index.page')).readAsBytes();
  }
}

class LocalComic {
  const LocalComic({
    required this.id,
    required this.title,
    required this.pageCount,
    required this.importedAt,
  });

  final String id;
  final String title;
  final int pageCount;
  final DateTime importedAt;

  ComicSummary get summary =>
      ComicSummary(sourceId: 'local', id: id, title: title);
}

/// Local records, import and deletion flows, independent of favorites.
class LocalCatalog {
  LocalCatalog(
    this._repository,
    this._directory, {
    this.history,
    Future<void> Function(Directory)? removeDirectory,
  }) : _removeDirectory = removeDirectory ?? _deleteDirectory;

  static const maxArchiveBytes = 2 * 1024 * 1024 * 1024;

  final LocalCatalogRepository _repository;
  final Directory _directory;
  final Future<void> Function(Directory) _removeDirectory;
  final Map<String, ReadingChapter> _chapters = {};
  final History? history;

  LocalComic _comic(db.LocalComic row) => LocalComic(
    id: row.id,
    title: row.title,
    pageCount: row.pageCount,
    importedAt: row.importedAt,
  );

  Future<void> initialize() async {
    final ids = (await list()).map((comic) => comic.id).toSet();
    await _directory.create(recursive: true);
    // Cleans up interrupted imports and files left after committed deletions.
    await for (final entry in _directory.list(followLinks: false)) {
      if (!ids.contains(p.basename(entry.path))) {
        await entry.delete(recursive: true);
      }
    }
  }

  Future<List<LocalComic>> list() async =>
      (await _repository.list()).map(_comic).toList();

  Stream<List<LocalComic>> watch() =>
      _repository.watch().map((rows) => rows.map(_comic).toList());

  ReadingChapter chapter(LocalComic comic) => _chapters.putIfAbsent(
    comic.id,
    () => _LocalChapter(
      title: comic.title,
      directory: Directory(p.join(_directory.path, comic.id)),
      pageCount: comic.pageCount,
    ),
  );

  /// Publishes a record only after its private files are ready.
  Future<LocalComic> importArchive(
    String name,
    Stream<List<int>> contents,
  ) async {
    final extension = p.extension(name).toLowerCase();
    if (extension != '.zip' && extension != '.cbz') {
      throw const FormatException('请选择 ZIP 或 CBZ 文件');
    }
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    try {
      final pageCount = await _stageArchive(id, contents);
      final comic = LocalComic(
        id: id,
        title: p.basenameWithoutExtension(name),
        pageCount: pageCount,
        importedAt: DateTime.now(),
      );
      await _repository.insert(
        id: comic.id,
        title: comic.title,
        pageCount: comic.pageCount,
        importedAt: comic.importedAt,
      );
      return comic;
    } catch (error, stack) {
      try {
        await _discardImport(id);
      } catch (cleanupError) {
        Error.throwWithStackTrace(
          FileSystemException('导入失败：$error；清理残留失败：$cleanupError'),
          stack,
        );
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> delete(Set<String> ids) async {
    if (ids.isEmpty) return;
    // Only IDs from persisted records may become filesystem paths.
    final comics = await _repository.findAll(ids);
    await _repository.transaction(() async {
      await history?.delete(
        comics.map((comic) => ComicIdentity.local(comic.id)),
      );
      await _repository.delete(ids);
    });
    for (final comic in comics) {
      // Keep the chapter stable while history streams rebuild the old list.
      // Otherwise a new cover read can race Windows file deletion.
      await _removeFiles(comic.id);
      _chapters.remove(comic.id);
    }
  }

  static Future<void> _deleteDirectory(Directory directory) async {
    await directory.delete(recursive: true);
  }

  Future<void> _removeFiles(String name) async {
    final directory = Directory(p.join(_directory.path, name));
    if (await directory.exists()) await _removeDirectory(directory);
  }

  /// Prepares pages privately; metadata is published only after this completes.
  Future<int> _stageArchive(String id, Stream<List<int>> contents) async {
    final staging = Directory(p.join(_directory.path, '$id.pending'));
    await staging.create();
    final source = File(p.join(staging.path, 'source.zip'));
    final output = await source.open(mode: FileMode.write);
    try {
      var copied = 0;
      await for (final chunk in contents) {
        copied += chunk.length;
        if (copied > maxArchiveBytes) throw const FormatException('压缩包超过 2 GB');
        await output.writeFrom(chunk);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    final pageCount = await ArchiveImporter.extract(source.path, staging.path);
    await source.delete();
    await staging.rename(p.join(_directory.path, id));
    return pageCount;
  }

  Future<void> _discardImport(String id) async {
    await _removeFiles('$id.pending');
    await _removeFiles(id);
  }
}

/// Shared access to comic information, covers, directories and readable chapters.
/// Storage and source transport are implementation details, selected by identity.
/// LocalCatalog retains ownership of imports/deletions; SourceCatalog owns runtimes.
class Comics {
  Comics({
    this._local,
    this._sources,
    this.downloads,
    Iterable<LocalComic> localRecords = const [],
  }) : _localRecords = {for (final comic in localRecords) comic.id: comic};

  final LocalCatalog? _local;
  final SourceCatalog? _sources;
  final Downloads? downloads;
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

  ComicDirectory directory(ComicIdentity comic) =>
      ComicDirectory((cursor) async {
        if (comic.source == 'local') {
          final record = await _findLocal(comic.id);
          return {
            'items': [
              {'id': 'main', 'title': record.title, 'order': 1},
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
      if (chapterId != 'main') throw const SourceException('notFound', '章节不存在');
      final record = await _findLocal(comic.id);
      return _local!.chapter(record);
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
  final Comics _catalog;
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

/// A transient, ascending directory. Concurrent consumers share each request.
/// Invalid cursor/order/identity data fails without corrupting loaded pages.
class ComicDirectory {
  ComicDirectory(this._fetch);
  final Future<Map> Function(String? cursor) _fetch;
  final List<ComicChapter> _items = [];
  final Set<String> _cursors = {};
  String? _cursor;
  bool _complete = false;
  Future<void>? _pending;
  List<ComicChapter> get items => List.unmodifiable(_items);
  bool get complete => _complete;

  Future<void> loadNext() {
    if (_complete) return Future.value();
    return _pending ??= _load().whenComplete(() => _pending = null);
  }

  Future<void> _load() async {
    final page = await _fetch(_cursor);
    final incoming = [
      for (final value in page['items'] as List)
        ComicChapter.fromJson(value as Map),
    ];
    final ids = _items.map((item) => item.id).toSet();
    num? lastOrder = _items.lastOrNull?.order;
    for (final chapter in incoming) {
      if (!ids.add(chapter.id) ||
          !chapter.order.isFinite ||
          (lastOrder != null && chapter.order < lastOrder)) {
        throw const SourceException('invalidData', '章节必须按 order 升序且 ID 唯一');
      }
      lastOrder = chapter.order;
    }
    final next = page['nextCursor'] as String?;
    if (next != null &&
        (next == _cursor || _cursors.contains(next) || incoming.isEmpty)) {
      throw const SourceException('invalidData', '章节分页游标未前进');
    }
    if (_cursor != null) _cursors.add(_cursor!);
    _items.addAll(incoming);
    _cursor = next;
    _complete = next == null;
  }

  Future<void> loadAll() async {
    while (!complete) {
      await loadNext();
    }
  }

  Future<String> first() async {
    if (_items.isEmpty && !complete) await loadNext();
    if (_items.isEmpty) throw const SourceException('notFound', '暂无章节');
    return _items.first.id;
  }

  Future<int> _find(String id) async {
    while (true) {
      final index = _items.indexWhere((chapter) => chapter.id == id);
      if (index >= 0) return index;
      if (complete) throw const SourceException('notFound', '历史章节已失效，请重新选择章节');
      await loadNext();
    }
  }

  Future<String?> adjacent(String id, int direction) async {
    final index = await _find(id);
    final target = index + direction;
    if (target < 0) return null;
    while (target >= _items.length && !complete) {
      await loadNext();
    }
    return target < _items.length ? _items[target].id : null;
  }
}
