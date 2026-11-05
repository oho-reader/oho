import 'dart:convert';
import 'dart:io';

import 'package:oho/data/services/local/archive.dart';
import 'package:oho/data/services/local/comic_info.dart';
import 'package:oho/data/services/local/container_archive.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/domain/comic_metadata.dart';
import 'package:oho/utils/natural_compare.dart';
import 'package:path/path.dart' as p;

class ImportCancelled implements Exception {
  const ImportCancelled();
  @override
  String toString() => '已取消';
}

class ImportCancellation {
  bool cancelled = false;
  void check() {
    if (cancelled) throw const ImportCancelled();
  }
}

class PlannedChapter {
  const PlannedChapter(this.id, this.title, this.images);
  final String id;
  final String title;
  final List<ImportEntry> images;
}

class PlannedComic {
  const PlannedComic({
    required this.title,
    this.chapters = const [],
    this.metadata = const ComicMetadata(),
    this.warnings = const [],
    this.error,
  });
  final String title;
  final List<PlannedChapter> chapters;
  final ComicMetadata metadata;
  final List<String> warnings;
  final String? error;
  int get pageCount => chapters.fold(0, (sum, c) => sum + c.images.length);
}

/// Owns container indexes and private copies of compressed inputs. Images stay
/// virtual until confirmation. The caller owns borrowed directory/SAF access.
class ComicImportSession {
  ComicImportSession._(this._temporary, this.cancellation);
  final Directory _temporary;
  final ImportCancellation cancellation;
  int _next = 0;
  Future<void>? _closing;
  ContainerArchive? _archives;
  final Map<String, ImportEntry> _expanded = {};

  static Future<ComicImportSession> create(
    ImportCancellation cancellation,
  ) async => ComicImportSession._(
    await Directory.systemTemp.createTemp('oho-import-'),
    cancellation,
  );
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    try {
      await _archives?.close();
    } finally {
      await _temporary.delete(recursive: true);
    }
  }

  static bool isArchive(ImportEntry entry) =>
      !entry.isDirectory &&
      ArchiveImporter.supportedExtensions.contains(
        p.extension(entry.name).toLowerCase().replaceFirst('.', ''),
      );
  static bool _image(ImportEntry entry) =>
      !entry.isDirectory &&
      ArchiveImporter.imageExtensions.contains(
        p.extension(entry.name).toLowerCase(),
      );
  static bool _container(ImportEntry entry) =>
      entry.isDirectory || isArchive(entry);
  static bool _ignored(ImportEntry entry) =>
      entry.name.startsWith('.') || entry.name == '__MACOSX';

  Future<ImportEntry> archive(String name, Stream<List<int>> stream) async {
    final path = p.join(_temporary.path, '${_next++}.archive');
    final sink = await File(path).open(mode: FileMode.write);
    var size = 0;
    try {
      await for (final chunk in stream) {
        cancellation.check();
        size += chunk.length;
        if (size > ArchiveImporter.maxExtractedBytes) {
          throw const FormatException('压缩包超过 2 GB');
        }
        await sink.writeFrom(chunk);
      }
    } finally {
      await sink.close();
    }
    return ImportEntry(path, name, isDirectory: false);
  }

  Future<ImportEntry> _folder(ImportEntry entry) async {
    cancellation.check();
    if (entry.isDirectory) return entry;
    if (!isArchive(entry)) throw const FormatException('不支持的容器格式');
    if (_expanded.containsKey(entry.path)) return _expanded[entry.path]!;
    final ImportEntry source;
    if (entry is ArchiveImportEntry) {
      // A nested archive needs random access to its compressed container. Only
      // that container is materialized, never its image entries during preview.
      final path = p.join(_temporary.path, '${_next++}.archive');
      await entry.writeTo(path, maxBytes: ArchiveImporter.maxExtractedBytes);
      cancellation.check();
      source = ImportEntry(path, entry.name, isDirectory: false);
    } else {
      source = p.isWithin(_temporary.path, entry.path)
          ? entry
          : await archive(entry.name, entry.openRead());
    }
    final archives = _archives ??= await ContainerArchive.create();
    final result = await archives.open(
      source.path,
      p.basenameWithoutExtension(entry.name),
    );
    cancellation.check();
    _expanded[entry.path] = result;
    return result;
  }

  Future<List<ImportEntry>> _children(ImportEntry entry) async {
    cancellation.check();
    final entries = (await (await _folder(
      entry,
    )).children()).where((e) => !_ignored(e)).toList();
    if (entries.length > ArchiveImporter.maxPages * 2) {
      throw const FormatException('目录条目过多');
    }
    entries.sort((a, b) => naturalCompare(a.name, b.name));
    return entries;
  }

  Future<List<int>> _readSmall(ImportEntry entry) async {
    final bytes = <int>[];
    await for (final chunk in entry.openRead()) {
      cancellation.check();
      if (bytes.length + chunk.length > ComicInfo.maxBytes) {
        throw const FormatException('元数据超过 1 MB');
      }
      bytes.addAll(chunk);
    }
    return bytes;
  }

  Future<ComicMetadata?> _comicInfo(
    List<ImportEntry> entries,
    List<String> warnings,
  ) async {
    final entry = entries
        .where((e) => !e.isDirectory && e.name.toLowerCase() == 'comicinfo.xml')
        .firstOrNull;
    if (entry == null) return null;
    try {
      return ComicInfo.read(await _readSmall(entry));
    } on ImportCancelled {
      rethrow;
    } catch (error) {
      warnings.add('ComicInfo 无法读取，已忽略：$error');
      return null;
    }
  }

  Future<List<PlannedComic>> inspect(
    ImportEntry root, {
    required bool multiple,
  }) async {
    final entries = await _children(root);
    final manifest = entries
        .where((e) => e.name == 'oho-collection.json' && !e.isDirectory)
        .firstOrNull;
    List<ImportEntry> candidates;
    if (manifest != null) {
      if (!multiple) {
        throw const FormatException('这是漫画集合，请选择多部漫画后导入');
      }
      final json = jsonDecode(utf8.decode(await _readSmall(manifest))) as Map;
      if (json['type'] != 'oho-comic-collection') {
        throw const FormatException('无效的漫画集合清单');
      }
      final names = (json['comics'] as List).cast<String>();
      if (names.length > 1000 || names.toSet().length != names.length) {
        throw const FormatException('无效的漫画集合清单');
      }
      candidates = [
        for (final name in names)
          entries.firstWhere(
            (e) => e.name == name && _container(e),
            orElse: () => throw const FormatException('集合清单包含缺失或无效的漫画包'),
          ),
      ];
    } else if (multiple) {
      if (entries.any(_image)) {
        throw const FormatException('多部模式的外层不能直接包含图片，请选择单部漫画或整理目录');
      }
      candidates = entries.where(_container).toList();
    } else {
      candidates = [root];
    }
    if (candidates.isEmpty) throw const FormatException('没有找到漫画');
    if (candidates.length > 1000) {
      throw const FormatException('单次最多导入 1000 部漫画');
    }
    final result = <PlannedComic>[];
    for (final candidate in candidates) {
      cancellation.check();
      try {
        result.add(await _inspectComic(candidate));
      } on ImportCancelled {
        rethrow;
      } catch (error) {
        result.add(PlannedComic(title: candidate.name, error: '$error'));
      }
    }
    return result;
  }

  Future<PlannedComic> _inspectComic(ImportEntry root) async {
    final entries = await _children(root);
    final warnings = <String>[];
    final rootInfo = await _comicInfo(entries, warnings);
    final images = entries.where(_image).toList();
    final containers = entries.where(_container).toList();
    if (images.isNotEmpty && containers.isNotEmpty) {
      throw const FormatException('根目录图片与章节容器混杂');
    }
    final chapters = <PlannedChapter>[];
    final chapterInfo = <ComicMetadata>[];
    if (images.isNotEmpty) {
      chapters.add(
        PlannedChapter('main', rootInfo?.title ?? root.name, images),
      );
    } else {
      for (final container in containers) {
        final contents = await _children(container);
        if (contents.any(_container)) {
          throw FormatException('章节 ${container.name} 层级过深，只支持直接包含图片');
        }
        final pages = contents.where(_image).toList();
        if (pages.isEmpty) throw FormatException('章节 ${container.name} 没有图片');
        final info = await _comicInfo(contents, warnings);
        if (info != null) chapterInfo.add(info);
        chapters.add(
          PlannedChapter(
            chapters.isEmpty ? 'main' : '${chapters.length}',
            info?.title ??
                (container.isDirectory
                    ? container.name
                    : p.basenameWithoutExtension(container.name)),
            pages,
          ),
        );
      }
    }
    if (chapters.isEmpty) throw const FormatException('没有可导入的图片');
    if (chapters.fold(0, (n, c) => n + c.images.length) >
        ArchiveImporter.maxPages) {
      throw const FormatException('整本漫画超过 10000 页');
    }
    final first = chapterInfo.firstOrNull;
    ComicMetadata metadata = ComicMetadata(
      // A chapter Title is not the book's title.
      title: rootInfo?.title ?? first?.series,
      description: rootInfo?.description ?? first?.description,
      authors: rootInfo?.authors.isNotEmpty == true
          ? rootInfo!.authors
          : {for (final c in chapterInfo) ...c.authors}.toList(),
      tags: rootInfo?.tags.isNotEmpty == true
          ? rootInfo!.tags
          : {for (final c in chapterInfo) ...c.tags}.toList(),
      series: rootInfo?.series ?? first?.series,
      number: rootInfo?.number,
      volume: rootInfo?.volume,
    );
    final own = entries
        .where((e) => !e.isDirectory && e.name == 'oho-comic.json')
        .firstOrNull;
    if (own != null) {
      try {
        final data = jsonDecode(utf8.decode(await _readSmall(own))) as Map;
        if (data['type'] != 'oho-comic') {
          throw const FormatException('无效的 Oho 元数据');
        }
        final restored = ComicMetadata.fromJson(data['metadata'] as Map);
        if (restored.stableId == null ||
            !RegExp(r'^[a-f0-9]{32}$').hasMatch(restored.stableId!)) {
          throw const FormatException('无效的漫画身份');
        }
        final saved = (data['chapters'] as List).cast<Map>();
        if (saved.length != chapters.length) {
          throw const FormatException('章节数量不匹配');
        }
        final ids = <String>{};
        final restoredChapters = <PlannedChapter>[];
        for (var i = 0; i < saved.length; i++) {
          final id = saved[i]['id'] as String;
          if (id.isEmpty ||
              id.length > 4096 ||
              !ids.add(id) ||
              saved[i]['pageCount'] != chapters[i].images.length) {
            throw const FormatException('章节身份或页数不匹配');
          }
          restoredChapters.add(
            PlannedChapter(id, saved[i]['title'] as String, chapters[i].images),
          );
        }
        chapters
          ..clear()
          ..addAll(restoredChapters);
        metadata = restored;
      } on ImportCancelled {
        rethrow;
      } catch (error) {
        warnings.add('Oho 元数据无效，不自动关联原漫画：$error');
      }
    }
    final fallback = root.isDirectory
        ? root.name
        : p.basenameWithoutExtension(root.name);
    return PlannedComic(
      title: metadata.title ?? fallback,
      chapters: chapters,
      metadata: metadata,
      warnings: warnings,
    );
  }
}
