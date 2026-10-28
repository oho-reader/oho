import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/navigation.dart';
import '../../app/providers.dart';
import '../../models/comics.dart';
import '../../models/downloads.dart';
import '../downloads/downloads_controller.dart';
import '../favorites/favorites_controller.dart';
import '../history/history_controller.dart';
import '../shared/library_metadata.dart';
import '../shared/comic_list.dart';
import '../shared/comic_cover.dart';
import 'local_controller.dart';

class LocalComicsPage extends ConsumerStatefulWidget {
  const LocalComicsPage({super.key});

  @override
  ConsumerState<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends ConsumerState<LocalComicsPage> {
  bool _opening = false;
  bool _selectingFile = false;

  void _showError(String operation, Object error) {
    if (!mounted) return;
    final detail = error is FormatException ? error.message : '$error';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$operation：$detail')));
  }

  Future<void> _import() async {
    if (_selectingFile || ref.read(localControllerProvider) != null) return;
    setState(() => _selectingFile = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['zip', 'cbz'],
      );
      if (file == null || !mounted) return;
      setState(() => _selectingFile = false);
      await ref
          .read(localControllerProvider.notifier)
          .importArchive(file.name, file.readAsByteStream());
    } catch (error) {
      _showError('导入失败', error);
    } finally {
      if (mounted) setState(() => _selectingFile = false);
    }
  }

  Future<void> _open(LocalComic comic) async {
    if (_opening) return;
    final catalog = ref.read(localCatalogProvider);
    if (catalog == null) return;
    _opening = true;
    try {
      await ReadingNavigation(
        history: ref.read(historyProvider),
        readLater: ref.read(readLaterProvider),
      ).open(
        context,
        comic: ComicIdentity.local(comic.id),
        summary: comic.summary,
        firstChapterId: 'main',
        loadChapter: (_) => catalog.chapter(comic),
        chapterDirectory: ref
            .read(comicsProvider)
            .directory(ComicIdentity.local(comic.id)),
      );
    } catch (error) {
      _showError('打开失败', error);
    } finally {
      _opening = false;
    }
  }

  Future<void> _openDownload(ComicSummary comic) async {
    if (_opening) return;
    final downloads = ref.read(downloadsProvider);
    if (downloads == null) return;
    _opening = true;
    try {
      final chapters = downloads.forComic(comic.identity);
      if (chapters.isEmpty) return;
      final history = ref.read(historyProvider);
      final previous = await history?.find(comic.identity);
      final available = chapters.any(
        (c) => c.chapter.id == previous?.chapterId,
      );
      if (!mounted) return;
      final directory = downloads.directory(comic.identity);
      await ReadingNavigation(
        history: history,
        readLater: ref.read(readLaterProvider),
      ).open(
        context,
        comic: comic.identity,
        summary: comic,
        firstChapterId: chapters.first.chapter.id,
        explicitChapterId: previous != null && !available
            ? chapters.first.chapter.id
            : null,
        loadChapter: (id) => downloads.chapter(comic.identity, id),
        adjacentChapter: directory.adjacent,
        chapterDirectory: directory,
      );
    } catch (error) {
      _showError('打开失败', error);
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final downloaded = ref.watch(downloadedChaptersProvider);
    final downloads = ref.watch(downloadsProvider);
    final groups = <String, List<DownloadContent>>{};
    for (final content in downloaded.asData?.value ?? <DownloadContent>[]) {
      groups.putIfAbsent(content.comic.identity.key, () => []).add(content);
    }
    for (final group in groups.values) {
      group.sort((a, b) => a.chapter.order.compareTo(b.chapter.order));
    }
    final comics = ref.watch(localComicsProvider);
    final catalog = ref.watch(localCatalogProvider);
    final busyMessage = ref.watch(localControllerProvider);
    return LibraryView(
      builder: (context, metadata) {
        final entries = [
          if (downloads != null)
            for (final group in groups.values)
              ComicListEntry(
                id: group.first.comic.identity.key,
                identity: group.first.comic.identity,
                title: group.first.comic.title,
                cover: _DownloadedCover(
                  key: ValueKey(group.first.id),
                  downloads: downloads,
                  content: group.first,
                ),
                onOpen: () => _openDownload(group.first.comic),
                footer: Text('${group.length} 章已下载'),
                chapters: [
                  for (final content in group)
                    ComicChapterSelection(content.id, content.chapter.title),
                ],
              ),
          for (final comic in comics.asData?.value ?? <LocalComic>[])
            ComicListEntry(
              id: comic.id,
              identity: ComicIdentity.local(comic.id),
              title: comic.title,
              cover: ChapterCover(chapter: catalog?.chapter(comic)),
              onOpen: () => _open(comic),
            ),
        ];
        final error = comics.error ?? downloaded.error ?? metadata.error;
        return ComicListPage(
          title: '本地漫画',
          entries: metadata.decorate(entries),
          onAddToFavorites: metadata.addAction(context, entries),
          loading:
              error == null &&
              (comics.isLoading || downloaded.isLoading || metadata.loading),
          error: error == null ? null : '无法加载本地漫画或收藏进度：$error',
          onRetry: () {
            ref.read(localControllerProvider.notifier).retry();
            ref.invalidate(downloadedChaptersProvider);
            ref.invalidate(favoritesSnapshotProvider);
            ref.invalidate(historyEntriesProvider);
          },
          emptyText: '暂无本地漫画',
          busyMessage: _selectingFile ? '正在选择文件…' : busyMessage,
          onDelete: (ids) async {
            await downloads?.deleteChapters(ids);
            await ref.read(localControllerProvider.notifier).delete(ids);
          },
          deleteTitle: (count) =>
              groups.isEmpty ? '删除 $count 本漫画？' : '删除 $count 项本地内容？',
          deleteMessage:
              '将删除所选本地文件，此操作不可撤销。导入漫画同时删除历史和进度，下载漫画保留共享阅读进度。原始压缩包不受影响。',
          actions: [
            IconButton(
              tooltip: '导入漫画',
              onPressed: catalog == null || comics.isLoading ? null : _import,
              icon: const Icon(Icons.add),
            ),
          ],
        );
      },
    );
  }
}

class _DownloadedCover extends StatefulWidget {
  const _DownloadedCover({
    super.key,
    required this.downloads,
    required this.content,
  });
  final Downloads downloads;
  final DownloadContent content;
  @override
  State<_DownloadedCover> createState() => _DownloadedCoverState();
}

class _DownloadedCoverState extends State<_DownloadedCover> {
  late final Future<Uint8List> _bytes = widget.downloads.cover(widget.content);
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) => ComicCover(
      image: snapshot.hasData ? MemoryImage(snapshot.data!) : null,
    ),
  );
}
