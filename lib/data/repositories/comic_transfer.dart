import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/local_comics.dart';
import 'package:oho/data/services/local/export.dart';
import 'package:oho/data/services/local/import.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/comic_metadata.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:path/path.dart' as p;

class ComicExportItem {
  const ComicExportItem(
    this.key,
    this.title,
    this.chapterCount, {
    this.downloaded = false,
  });
  final String key;
  final String title;
  final int chapterCount;
  final bool downloaded;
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

class ComicTransferRepository {
  ComicTransferRepository(this.local, this.downloads);
  final ImportedComicsRepository? local;
  final DownloadRepository? downloads;

  Future<List<ComicExportItem>> selected(Set<String> ids) async {
    final result = <ComicExportItem>[];
    for (final comic in await local?.list() ?? <ImportedComic>[]) {
      if (ids.contains(comic.id)) {
        result.add(
          ComicExportItem(
            ComicIdentity.local(comic.id).key,
            comic.title,
            comic.chapters.length,
          ),
        );
      }
    }
    final keys = {
      for (final c in downloads?.chapters ?? [])
        if (ids.contains(c.id)) c.comic.identity.key,
    };
    for (final key in keys) {
      final chapter = downloads!.chapters.firstWhere(
        (c) => c.comic.identity.key == key,
      );
      result.add(
        ComicExportItem(
          key,
          chapter.comic.title,
          downloads!.forComic(chapter.comic.identity).length,
          downloaded: true,
        ),
      );
    }
    return result;
  }

  /// One book per commit. Caller owns successful output and temporary directory.
  Future<ComicExportBatch> export(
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
            chapters: comic.chapters,
            loadChapter: (id) async => local!.chapter(comic, id),
            cancellation: cancellation,
          );
        } else {
          final comicId = ComicIdentity(source, id);
          final chapters = downloads!.forComic(comicId);
          if (chapters.isEmpty) throw StateError('没有可导出的完整章节');
          final summary = chapters.first.comic;
          final metadata = ComicMetadata(
            title: summary.title,
            authors: summary.authors,
            tags: summary.tagNames,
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
      } catch (error) {
        if (await output.exists()) await output.delete();
        result.add(ComicExportResult(item, error: '$error'));
        if (error is ImportCancelled) break;
      }
      onProgress?.call(i + 1, items.length);
    }
    return result;
  }
}
