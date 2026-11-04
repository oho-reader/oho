import 'package:oho/ui/core/comics/list/selection.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/favorites/editing.dart';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/downloads/repository.dart';
import 'package:oho/data/repositories/local_comics.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:oho/data/services/local/files.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/downloads/page.dart';
import 'package:oho/ui/local/view_model.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/annotations.dart';

enum _ImportType {
  archive('压缩包', null),
  images('图片目录，单章节', LocalDirectoryImport.images),
  archives('压缩包目录，多章节', LocalDirectoryImport.archives),
  chapterFolders('章节文件夹目录，多章节', LocalDirectoryImport.chapterFolders);

  const _ImportType(this.label, this.directoryType);
  final String label;
  final LocalDirectoryImport? directoryType;
}

class LocalComicsPage extends ConsumerStatefulWidget {
  const LocalComicsPage({super.key});

  @override
  ConsumerState<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends ConsumerState<LocalComicsPage> {
  final _query = TextEditingController();
  bool _searching = false;
  bool _opening = false;
  bool _selectingFile = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _showError(String operation, Object error) {
    if (!mounted) return;
    final detail = error is FormatException ? error.message : '$error';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$operation：$detail')));
  }

  Future<void> _import() async {
    if (_selectingFile || ref.read(localViewModelProvider) != null) return;
    setState(() => _selectingFile = true);
    try {
      final type = await showModalBottomSheet<_ImportType>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final type in _ImportType.values)
                ListTile(
                  title: Text(type.label),
                  onTap: () => Navigator.pop(context, type),
                ),
            ],
          ),
        ),
      );
      if (type == null || !mounted) return;
      final directoryType = type.directoryType;
      if (directoryType == null) {
        final file = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: ImportedComicsRepository.supportedExtensions,
        );
        if (file == null || !mounted) return;
        setState(() => _selectingFile = false);
        await ref
            .read(localViewModelProvider.notifier)
            .importArchive(file.name, file.readAsByteStream());
      } else {
        final selection = await ImportDirectorySelection.pick();
        if (selection == null) return;
        try {
          if (!mounted) return;
          setState(() => _selectingFile = false);
          await ref
              .read(localViewModelProvider.notifier)
              .importDirectory(selection.root, directoryType);
        } finally {
          await selection.close();
        }
      }
    } catch (error) {
      _showError('导入失败', error);
    } finally {
      if (mounted) setState(() => _selectingFile = false);
    }
  }

  Future<void> _open(ImportedComic comic) async {
    if (_opening) return;
    final catalog = ref.read(localCatalogProvider);
    if (catalog == null) return;
    _opening = true;
    try {
      final directory = ref
          .read(comicsProvider)
          .directory(ComicIdentity.local(comic.id));
      await ReadingNavigation(
        history: ref.read(historyProvider),
        readLater: ref.read(readLaterProvider),
      ).open(
        context,
        comic: ComicIdentity.local(comic.id),
        summary: comic.summary,
        loadChapter: (id) => catalog.chapter(comic, id),
        chapterDirectory: directory,
        adjacentChapter: directory.adjacent,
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
      final directory = downloads.directory(comic.identity);
      await ReadingNavigation(
        history: ref.read(historyProvider),
        readLater: ref.read(readLaterProvider),
      ).open(
        context,
        comic: comic.identity,
        summary: comic,
        resumePolicy: ReadingResumePolicy.firstAvailableChapter,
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
    final groups = <String, List<ChapterDownloadInfo>>{};
    for (final content
        in downloaded.asData?.value ??
            downloads?.chapters ??
            <ChapterDownloadInfo>[]) {
      groups.putIfAbsent(content.comic.identity.key, () => []).add(content);
    }
    for (final group in groups.values) {
      group.sort((a, b) => a.chapter.order.compareTo(b.chapter.order));
    }
    final comics = ref.watch(localComicsProvider);
    final catalog = ref.watch(localCatalogProvider);
    final busyMessage = ref.watch(localViewModelProvider);
    return Consumer(
      builder: (context, ref, _) {
        final entries = [
          if (downloads != null)
            for (final group in groups.values)
              ComicListEntry(
                id: group.first.comic.identity.key,
                identity: group.first.comic.identity,
                title: group.first.comic.title,
                summary: group.first.comic,
                cover: _DownloadedCover(
                  key: ValueKey(group.first.comic.identity.key),
                  downloads: downloads,
                  content: group.first,
                ),
                onOpen: () => _openDownload(group.first.comic),
                badge:
                    ref
                        .watch(sourceCatalogProvider)
                        ?.installed
                        .where(
                          (s) => s.manifest.id == group.first.comic.sourceId,
                        )
                        .firstOrNull
                        ?.manifest
                        .name ??
                    group.first.comic.sourceId,
                chapters: [
                  for (final content in group)
                    ComicChapterSelection(
                      content.id,
                      content.chapter.title,
                      group: content.chapter.group,
                    ),
                ],
              ),
          for (final comic in comics.asData?.value ?? <ImportedComic>[])
            ComicListEntry(
              id: comic.id,
              identity: ComicIdentity.local(comic.id),
              title: comic.title,
              cover: ChapterCover(chapter: catalog?.chapter(comic)),
              badge: 'Local',
              onOpen: () => _open(comic),
            ),
        ];
        final query = _query.text.trim().toLowerCase();
        final visibleEntries = entries
            .where((entry) => entry.title.toLowerCase().contains(query))
            .toList();
        final error =
            comics.error ??
            downloaded.error ??
            ref.watch(comicAnnotationsProvider).error;
        return ComicListPage(
          title: '本地',
          entries: ref.watch(comicAnnotationsProvider).decorate(visibleEntries),
          onAddToFavorites: favoriteAddAction(context, ref, visibleEntries),
          header: _searching
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    controller: _query,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: '搜索本地漫画',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                )
              : null,
          loading:
              error == null &&
              (comics.isLoading || ref.watch(comicAnnotationsProvider).loading),
          error: error == null ? null : '无法加载本地漫画或收藏进度：$error',
          onRetry: () {
            ref.read(localViewModelProvider.notifier).retry();
            ref.invalidate(downloadedChaptersProvider);
            ref.invalidate(favoritesSnapshotProvider);
            ref.invalidate(historyEntriesProvider);
          },
          busyMessage: _selectingFile ? '正在选择导入内容…' : busyMessage,
          onDelete: (ids) async {
            await ref.read(localViewModelProvider.notifier).delete(ids);
          },
          deleteTitle: (count) =>
              groups.isEmpty ? '删除 $count 本漫画？' : '删除 $count 项本地内容？',
          deleteMessage: '',
          actions: [
            IconButton(
              tooltip: '搜索本地漫画',
              onPressed: () => setState(() {
                _searching = !_searching;
                if (!_searching) _query.clear();
              }),
              icon: const Icon(Icons.search),
            ),
            IconButton(
              tooltip: '下载',
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const DownloadsPage()),
              ),
              icon: const Icon(Icons.download_outlined),
            ),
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
  final DownloadRepository downloads;
  final ChapterDownloadInfo content;
  @override
  State<_DownloadedCover> createState() => _DownloadedCoverState();
}

class _DownloadedCoverState extends State<_DownloadedCover> {
  late final Future<Uint8List?> _bytes = widget.downloads.cover(widget.content);
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    initialData: widget.downloads.cachedCover(widget.content.comic.identity),
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
