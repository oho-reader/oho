import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/data/repositories/imported_comics_repository.dart';
import 'package:oho/data/repositories/source_registry.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/services/export_files.dart';
import 'package:oho/data/services/local/export.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/comic_metadata.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:path/path.dart' as p;

class ComicExportItem {
  ComicExportItem(this.key, this.title, List<String> chapterIds)
    : chapterIds = List.unmodifiable(chapterIds);
  final String key;
  final String title;
  final List<String> chapterIds;
  int get chapterCount => chapterIds.length;
}

class ComicExportResult {
  const ComicExportResult(this.item, {this.file, this.error});
  final ComicExportItem item;
  final File? file;
  final String? error;
}

class ComicExportBatch {
  ComicExportBatch._(this._workspace, this.results);
  final ComicExportWorkspace _workspace;
  final List<ComicExportResult> results;
  Future<void> close({bool retainForSharing = false}) =>
      _workspace.close(retainForSharing: retainForSharing);
}

class ComicExportCoordinator {
  ComicExportCoordinator(this.local, this.downloads, {this.log, this.sources});
  final AppLog? log;
  final SourceRegistry? sources;
  final ImportedComicsRepository? local;
  final DownloadRepository? downloads;

  Future<List<ComicExportItem>> selected(Set<String> ids) async {
    final result = <ComicExportItem>[];
    for (final comic in await local?.list() ?? <ImportedComic>[]) {
      if (ids.contains(comic.id)) {
        result.add(
          ComicExportItem(ComicIdentity.local(comic.id).key, comic.title, [
            for (final chapter in comic.chapters) chapter.id,
          ]),
        );
      }
    }
    final keys = {
      for (final c in downloads?.chapters ?? [])
        if (ids.contains(c.id) || ids.contains(c.comic.identity.key))
          c.comic.identity.key,
    };
    for (final key in keys) {
      final chapter = downloads!.chapters.firstWhere(
        (c) => c.comic.identity.key == key,
      );
      result.add(
        ComicExportItem(key, chapter.comic.title, [
          for (final content in downloads!.forComic(chapter.comic.identity))
            if (ids.contains(key) || ids.contains(content.id))
              content.chapter.id,
        ]),
      );
    }
    return result;
  }

  /// One book per commit. Caller owns successful output and temporary directory.
  Future<ComicExportBatch> export(
    List<ComicExportItem> items,
    ImportCancellation cancellation, {
    void Function(int, int)? onProgress,
  }) =>
      log?.run(
        'comic_export',
        'export',
        () => _export(items, cancellation, onProgress: onProgress),
        fields: {
          'items': [
            for (final item in items)
              {
                'comicKey': item.key,
                'comicTitle': item.title,
                'chapterIds': item.chapterIds,
              },
          ],
        },
        isCancellation: (error) => error is ImportCancelled,
        resultFields: (batch) => {
          'state': cancellation.cancelled
              ? 'cancelled'
              : batch.results.any((r) => r.error != null)
              ? 'partial'
              : 'completed',
          'results': [
            for (final result in batch.results)
              {
                'comicKey': result.item.key,
                'comicTitle': result.item.title,
                'path': result.file?.path,
                'error': result.error,
              },
          ],
        },
      ) ??
      _export(items, cancellation, onProgress: onProgress);

  Future<ComicExportBatch> _export(
    List<ComicExportItem> items,
    ImportCancellation cancellation, {
    void Function(int, int)? onProgress,
  }) async {
    final workspace = await ComicExportWorkspace.create();
    try {
      return ComicExportBatch._(
        workspace,
        await _exportInto(
          items,
          workspace.directory,
          cancellation,
          onProgress: onProgress,
        ),
      );
    } catch (_) {
      await workspace.close();
      rethrow;
    }
  }

  /// Borrows the selected destination; owns and always closes the export batch.
  Future<({int saved, List<String> failed})> exportTo(
    List<ComicExportItem> items,
    ExportFiles destination,
    ImportCancellation cancellation, {
    void Function(int, int)? onProgress,
    void Function(String title)? onSaving,
  }) =>
      log?.run(
        'comic_export',
        'save',
        () => _exportTo(
          items,
          destination,
          cancellation,
          onProgress: onProgress,
          onSaving: onSaving,
        ),
        fields: {
          'items': [
            for (final item in items)
              {
                'comicKey': item.key,
                'comicTitle': item.title,
                'chapterIds': item.chapterIds,
              },
          ],
        },
        isCancellation: (error) => error is ImportCancelled,
        resultFields: (result) => {
          'state': cancellation.cancelled
              ? 'cancelled'
              : result.failed.isEmpty
              ? 'completed'
              : 'partial',
          'saved': result.saved,
          'failedTitles': result.failed,
        },
      ) ??
      _exportTo(
        items,
        destination,
        cancellation,
        onProgress: onProgress,
        onSaving: onSaving,
      );

  Future<({int saved, List<String> failed})> _exportTo(
    List<ComicExportItem> items,
    ExportFiles destination,
    ImportCancellation cancellation, {
    void Function(int, int)? onProgress,
    void Function(String title)? onSaving,
  }) async {
    final batch = await export(items, cancellation, onProgress: onProgress);
    var saved = 0;
    final failed = <String>[];
    try {
      for (final result in batch.results) {
        final file = result.file;
        if (file == null) {
          failed.add(result.item.title);
          continue;
        }
        onSaving?.call(result.item.title);
        try {
          await destination.save(file);
          saved++;
        } catch (error, stack) {
          failed.add(result.item.title);
          log?.record(
            LogLevel.error,
            'comic_export',
            'save_failed',
            message: result.item.title,
            fields: {
              'comicKey': result.item.key,
              'comicTitle': result.item.title,
              'chapterIds': result.item.chapterIds,
              'path': file.path,
            },
            error: error,
            stack: stack,
          );
        }
      }
      return (saved: saved, failed: failed);
    } finally {
      await batch.close();
    }
  }

  Future<List<ComicExportResult>> _exportInto(
    List<ComicExportItem> items,
    Directory destination,
    ImportCancellation cancellation, {
    void Function(int, int)? onProgress,
  }) async {
    final result = <ComicExportResult>[];
    for (var i = 0; i < items.length; i++) {
      if (cancellation.cancelled) break;
      final item = items[i];
      final safeName = item.title
          .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
          .trim();
      final name = safeName.isEmpty
          ? 'comic'
          : safeName.substring(0, safeName.length.clamp(0, 80));
      final output = File(
        p.join(
          destination.path,
          '${(i + 1).toString().padLeft(4, '0')}-$name.zip',
        ),
      );
      try {
        final identity = jsonDecode(item.key) as List;
        final source = identity[0] as String;
        final id = identity[1] as String;
        if (source == 'local') {
          final comic = (await local!.list()).firstWhere((c) => c.id == id);
          final chapters = comic.chapters
              .where((chapter) => item.chapterIds.contains(chapter.id))
              .toList();
          if (chapters.isEmpty || chapters.length != item.chapterCount) {
            throw StateError('所选章节已发生变化，请重新选择');
          }
          final original = comic.metadata;
          final metadata = ComicMetadata(
            title: comic.title,
            description: original.description,
            authors: original.authors,
            tags: original.tags,
            series: original.series,
            number: original.number,
            volume: original.volume,
            originalSource: original.originalSource,
            originalComicId: original.originalComicId,
            stableId: comic.id,
            summary: original.summary,
          );
          await ComicArchiveWriter.write(
            output,
            title: comic.title,
            metadata: metadata,
            chapters: chapters,
            loadChapter: (id) async => local!.chapter(comic, id),
            cancellation: cancellation,
          );
        } else {
          final comicId = ComicIdentity(source, id);
          final chapters = downloads!
              .forComic(comicId)
              .where((chapter) => item.chapterIds.contains(chapter.chapter.id))
              .toList();
          if (chapters.isEmpty || chapters.length != item.chapterCount) {
            throw StateError('所选章节已发生变化，请重新选择');
          }
          final summary = chapters.first.comic;
          final display = sources?.display(source) ?? SourceDisplay.empty;
          final metadata = ComicMetadata(
            title: summary.title,
            authors: display.authorNames(summary),
            tags: [
              for (final item in ComicProjection.from(summary, display).tags)
                if (item.text != null) item.text!,
            ],
            originalSource: source,
            originalComicId: id,
            stableId: sha256
                .convert(utf8.encode(comicId.key))
                .toString()
                .substring(0, 32),
            summary: summary,
          );
          await ComicArchiveWriter.write(
            output,
            title: summary.title,
            metadata: metadata,
            chapters: [
              for (final c in chapters)
                ImportedChapterInfo(
                  id: c.chapter.id,
                  title: c.chapter.title,
                  pageCount: c.pageCount,
                ),
            ],
            loadChapter: (id) => downloads!.chapter(comicId, id),
            cancellation: cancellation,
          );
        }
        result.add(ComicExportResult(item, file: output));
      } catch (error, stack) {
        log?.record(
          LogLevel.error,
          'comic_export',
          'package_failed',
          message: item.title,
          fields: {
            'comicKey': item.key,
            'comicTitle': item.title,
            'chapterIds': item.chapterIds,
            'path': output.path,
          },
          error: error,
          stack: stack,
        );
        if (await output.exists()) await output.delete();
        result.add(ComicExportResult(item, error: '$error'));
        if (error is ImportCancelled) break;
      }
      onProgress?.call(i + 1, items.length);
    }
    return result;
  }
}
