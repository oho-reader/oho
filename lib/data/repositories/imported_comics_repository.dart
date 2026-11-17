import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:oho/data/repositories/history_repository.dart';
import 'package:oho/data/stores/imported_comics_store.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/files.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/domain/comic_metadata.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/imported_comic.dart';

class PreparedComicImport {
  PreparedComicImport._(this._session, this.comics);
  final ComicImportSession _session;
  final List<PlannedComic> comics;
  Future<void> close() => _session.close();
}

/// Local records, import and deletion flows, independent of favorites.
class ImportedComicsRepository {
  ImportedComicsRepository(
    this._repository,
    Directory directory, {
    this.history,
    this.log,
    Future<void> Function(Directory)? removeDirectory,
  }) : _files = ImportedComicFiles(directory, removeDirectory: removeDirectory);

  static const supportedExtensions = ImportedComicFiles.supportedExtensions;
  static const maxArchiveBytes = ImportedComicFiles.maxArchiveBytes;

  final AppLog? log;
  final ImportedComicsStore _repository;
  final HistoryRepository? history;
  final ImportedComicFiles _files;
  final Map<String, ChapterContent> _chapters = {};
  Future<void> _mutations = Future.value();
  static const _maxCoverBytes = 32 * 1024 * 1024;
  static const _maxCovers = 128;
  final _covers = <String, Uint8List>{};
  final _coverRequests = <String, Future<Uint8List>>{};
  int _coverBytes = 0;

  /// Preserve MemoryImage identity across routes without retaining body pages.
  Uint8List? cachedCover(String id) => _covers[id];

  Future<Uint8List> cover(String id) {
    final cached = _covers.remove(id);
    if (cached != null) {
      _covers[id] = cached;
      return Future.value(cached);
    }
    return _coverRequests.putIfAbsent(id, () {
      late final Future<Uint8List> request;
      request = (() async {
        try {
          final comic = (await list())
              .where((comic) => comic.id == id)
              .firstOrNull;
          if (comic == null) throw StateError('漫画内容不可用');
          final bytes = await chapter(comic).readPage(0);
          if (identical(_coverRequests[id], request) &&
              bytes.length <= _maxCoverBytes) {
            _covers[id] = bytes;
            _coverBytes += bytes.length;
            while (_coverBytes > _maxCoverBytes ||
                _covers.length > _maxCovers) {
              _coverBytes -= _covers.remove(_covers.keys.first)!.length;
            }
          }
          return bytes;
        } finally {
          if (identical(_coverRequests[id], request)) {
            _coverRequests.remove(id);
          }
        }
      })();
      return request;
    });
  }

  void _forgetCover(String id) {
    _coverRequests.remove(id);
    _coverBytes -= _covers.remove(id)?.length ?? 0;
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final result = _mutations.then((_) => action());
    _mutations = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  static String _marker(String title, int pages, String chapters) =>
      jsonEncode([title, pages, chapters]);
  static String _chaptersJson(ImportedComic comic) => jsonEncode({
    'items': comic.chapters.map((chapter) => chapter.toJson()).toList(),
    'metadata': comic.metadata.toJson(),
  });

  Future<void> initialize() async {
    await _files.initialize({
      for (final row in await _repository.list())
        row.id: _marker(row.title, row.pageCount, row.chapters),
    });
  }

  ImportedComic _comic(StoredImportedComic row) => ImportedComic(
    id: row.id,
    title: row.title,
    pageCount: row.pageCount,
    importedAt: row.importedAt,
    chapters: List.unmodifiable(
      (_catalog(row.chapters)['items'] as List).map(
        (value) => ImportedChapterInfo.fromJson(value as Map),
      ),
    ),
    metadata: ComicMetadata.fromJson(
      _catalog(row.chapters)['metadata'] as Map? ?? {},
    ),
  );
  static Map _catalog(String json) {
    final value = jsonDecode(json);
    return value is List ? {'items': value} : value as Map;
  }

  Future<List<ImportedComic>> list() async =>
      (await _repository.list()).map(_comic).toList();
  Stream<List<ImportedComic>> watch() =>
      _repository.watch().map((rows) => rows.map(_comic).toList());
  Future<void> _insert(ImportedComic comic) {
    if (comic.pageCount <= 0 ||
        comic.id.isEmpty ||
        comic.title.isEmpty ||
        comic.chapters.isEmpty ||
        comic.chapters.any((chapter) => chapter.pageCount <= 0) ||
        comic.chapters.fold(0, (sum, chapter) => sum + chapter.pageCount) !=
            comic.pageCount) {
      throw ArgumentError('无效的本地漫画');
    }
    return _repository.insert(
      id: comic.id,
      title: comic.title,
      pageCount: comic.pageCount,
      importedAt: comic.importedAt,
      chapters: _chaptersJson(comic),
    );
  }

  ChapterContent chapter(ImportedComic comic, [String? chapterId]) {
    final metadata = chapterId == null
        ? comic.chapters.first
        : comic.chapters
              .where((chapter) => chapter.id == chapterId)
              .firstOrNull;
    if (metadata == null) throw const FormatException('章节不存在');
    return _chapters.putIfAbsent(
      '${comic.id}/${metadata.id}',
      () => _files.chapter(comic.id, metadata),
    );
  }

  Future<PreparedComicImport> prepareImport({
    ImportEntry? directory,
    String? name,
    Stream<List<int>>? contents,
    required bool multiple,
    required ImportCancellation cancellation,
  }) =>
      log?.run(
        'import',
        'prepare',
        () => _prepareImport(
          directory: directory,
          name: name,
          contents: contents,
          multiple: multiple,
          cancellation: cancellation,
        ),
        fields: {'path': directory?.path ?? name, 'multiple': multiple},
        isCancellation: (error) => error is ImportCancelled,
        resultFields: (prepared) => {
          'comics': [
            for (final comic in prepared.comics)
              {
                'comicTitle': comic.title,
                'pages': comic.pageCount,
                'error': comic.error,
              },
          ],
        },
      ) ??
      _prepareImport(
        directory: directory,
        name: name,
        contents: contents,
        multiple: multiple,
        cancellation: cancellation,
      );

  Future<PreparedComicImport> _prepareImport({
    ImportEntry? directory,
    String? name,
    Stream<List<int>>? contents,
    required bool multiple,
    required ImportCancellation cancellation,
  }) async {
    final session = await ComicImportSession.create(cancellation);
    try {
      final root = directory ?? await session.archive(name!, contents!);
      return PreparedComicImport._(
        session,
        await session.inspect(root, multiple: multiple),
      );
    } catch (_) {
      await session.close();
      rethrow;
    }
  }

  Future<ImportedComic?> importPlan(
    PlannedComic plan, {
    required ImportCancellation cancellation,
    bool replace = false,
  }) => _serialize(() async {
    cancellation.check();
    if (plan.error != null) throw FormatException(plan.error!);
    final id = plan.metadata.stableId;
    if (id != null && !RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) {
      throw const FormatException('无效的漫画身份');
    }
    final previous = id == null
        ? null
        : (await list()).where((c) => c.id == id).firstOrNull;
    if (previous != null && !replace) return null;
    return _publish(
      plan.title,
      (staging) => _files.preparePlan(plan, staging, cancellation),
      metadata: plan.metadata,
      stableId: id,
      replacing: previous != null,
      cancellation: cancellation,
    );
  });

  /// Publishes a record only after every chapter's private files are ready.
  Future<ImportedComic> _publish(
    String title,
    Future<List<ImportedChapterInfo>> Function(Directory) prepare, {
    ComicMetadata metadata = const ComicMetadata(),
    String? stableId,
    bool replacing = false,
    ImportCancellation? cancellation,
    DateTime? importedAt,
  }) async {
    final operation = log?.newOperation();
    final watch = Stopwatch()..start();
    final random = Random.secure();
    final id =
        stableId ??
        List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    final fields = <String, Object?>{
      'comicId': id,
      'comicTitle': title,
      'replacing': replacing,
    };
    log?.record(
      LogLevel.info,
      'import',
      'started',
      operation: operation,
      parent: log?.currentOperation,
      sourceId: 'local',
      fields: fields,
    );
    var published = false;
    var backedUp = false;
    try {
      final staging = await _files.createStaging(id);
      final chapters = await prepare(staging);
      cancellation?.check();
      final comic = ImportedComic(
        id: id,
        title: title,
        pageCount: chapters.fold(0, (sum, chapter) => sum + chapter.pageCount),
        importedAt: importedAt ?? DateTime.now(),
        chapters: List.unmodifiable(chapters),
        metadata: metadata,
      );
      await _files.markCatalog(
        staging,
        _marker(comic.title, comic.pageCount, _chaptersJson(comic)),
      );
      cancellation?.check();
      if (replacing) {
        // A prior committed replacement may have left a cleanup-only backup.
        await _files.remove('$id.previous');
        await _files.rename(id, '$id.previous');
        backedUp = true;
      }
      await _files.publish(staging, id);
      published = true;
      await _insert(comic);
      _forgetCover(id);
      _chapters.removeWhere((key, _) => key.startsWith('$id/'));
      if (backedUp) {
        // Publication succeeded. Stale backup cleanup must not undo the commit.
        try {
          await _files.remove('$id.previous');
        } catch (_) {}
      }
      log?.record(
        LogLevel.info,
        'import',
        'completed',
        operation: operation,
        sourceId: 'local',
        fields: {
          ...fields,
          'durationMs': watch.elapsedMilliseconds,
          'pages': comic.pageCount,
        },
      );
      return comic;
    } catch (error, stack) {
      log?.record(
        error is ImportCancelled ? LogLevel.info : LogLevel.error,
        'import',
        error is ImportCancelled ? 'cancelled' : 'failed',
        operation: operation,
        sourceId: 'local',
        fields: {...fields, 'durationMs': watch.elapsedMilliseconds},
        error: error,
        stack: stack,
      );
      try {
        await _files.remove('$id.pending');
        if (published) await _files.remove(id);
        if (backedUp) await _files.rename('$id.previous', id);
      } catch (cleanupError, cleanupStack) {
        log?.record(
          LogLevel.warning,
          'import',
          'cleanup_failed',
          operation: operation,
          sourceId: 'local',
          fields: fields,
          error: cleanupError,
          stack: cleanupStack,
        );
        Error.throwWithStackTrace(
          FileSystemException('导入失败：$error；清理残留失败：$cleanupError'),
          stack,
        );
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> deleteChapters(String comicId, Set<String> chapterIds) =>
      _serialize(() async {
        final comic = (await list()).where((c) => c.id == comicId).firstOrNull;
        if (comic == null) return;
        final remaining = comic.chapters
            .where((chapter) => !chapterIds.contains(chapter.id))
            .toList();
        if (remaining.length == comic.chapters.length) return;
        if (remaining.isEmpty) {
          await _delete({comicId});
          return;
        }
        await _publish(
          comic.title,
          (staging) => _files.prepareChapters(comic, remaining, staging),
          metadata: comic.metadata,
          stableId: comic.id,
          replacing: true,
          importedAt: comic.importedAt,
        );
      });

  Future<void> delete(Set<String> ids) => _serialize(() => _delete(ids));

  Future<void> _delete(Set<String> ids) async {
    if (ids.isEmpty) return;
    // Only IDs from persisted records may become filesystem paths.
    final comics = (await _repository.findAll(ids)).map(_comic).toList();
    await _repository.delete(ids);
    for (final comic in comics) {
      _forgetCover(comic.id);
    }
    for (final comic in comics) {
      await _files.remove(comic.id);
      _chapters.removeWhere((key, _) => key.startsWith('${comic.id}/'));
    }
  }
}
