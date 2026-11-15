import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';

import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/reader/reading_navigation.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/download_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/download.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/domain/reader.dart';
import 'package:oho/ui/downloads/downloads_page.dart';
import 'package:oho/ui/local/local_view_model.dart';
import 'package:oho/ui/local/local_chapters_page.dart';
import 'package:oho/ui/core/feedback/confirmation_dialog.dart';
import 'package:oho/ui/core/feedback/destructive_menu_label.dart';
import 'package:oho/ui/local/comic_export_dialog.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';

class LocalComicsPage extends ConsumerStatefulWidget {
  const LocalComicsPage({super.key});

  @override
  ConsumerState<LocalComicsPage> createState() => _LocalComicsPageState();
}

class _LocalComicsPageState extends ConsumerState<LocalComicsPage> {
  final _query = TextEditingController();
  bool _searching = false;
  bool _opening = false;
  late final AppLog _log;

  @override
  void initState() {
    super.initState();
    _log = ref.read(appLogProvider);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _showError(String operation, Object error, StackTrace stack) {
    _log.failure('local', 'Local comic operation failed', error, stack);
    if (!mounted) return;
    final detail = error is FormatException ? error.message : '$error';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$operation：$detail')));
  }

  Future<void> _open(ImportedComic comic) async {
    if (_opening) return;
    final catalog = ref.read(importedComicsRepositoryProvider);
    if (catalog == null) return;
    _opening = true;
    try {
      await openComicDetail(context, comic.summary);
    } catch (error, stack) {
      _showError('打开失败', error, stack);
    } finally {
      _opening = false;
    }
  }

  Future<void> _openDownload(ComicSummary comic) async {
    if (_opening) return;
    final downloads = ref.read(downloadRepositoryProvider);
    if (downloads == null) return;
    _opening = true;
    try {
      final chapters = downloads.forComic(comic.identity);
      if (chapters.isEmpty) return;
      final directory = downloads.directory(comic.identity);
      await ReadingNavigation(
        log: _log,
        history: ref.read(historyRepositoryProvider),
        readLater: ref.read(readLaterRepositoryProvider),
      ).open(
        context,
        comic: comic.identity,
        summary: comic,
        resumePolicy: ReadingResumePolicy.firstAvailableChapter,
        loadChapter: (id) => downloads.chapter(comic.identity, id),
        adjacentChapter: directory.adjacent,
        chapterDirectory: directory,
      );
    } catch (error, stack) {
      _showError('打开失败', error, stack);
    } finally {
      _opening = false;
    }
  }

  Future<void> _showMenu(
    ComicListEntry entry,
    List<ComicListEntry> entries,
    Offset position,
  ) async {
    final comic = entry.summary!;
    final size = MediaQuery.sizeOf(context);
    final action = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(position & Size.zero, Offset.zero & size),
      items: [
        const PopupMenuItem(value: 'chapters', child: Text('查看章节')),
        if (comic.sourceId != 'local')
          const PopupMenuItem(value: 'detail', child: Text('跳转详情')),
        const PopupMenuItem(value: 'favorite', child: Text('添加收藏')),
        const PopupMenuItem(value: 'export', child: Text('导出漫画')),
        const PopupMenuItem(
          value: 'delete',
          child: DestructiveMenuLabel('删除漫画'),
        ),
      ],
    );
    if (!mounted || action == null) return;
    try {
      switch (action) {
        case 'chapters':
          await Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => LocalChaptersPage(comic: comic)),
          );
        case 'detail':
          await openComicDetail(context, comic);
        case 'favorite':
          final added = await favoriteAddAction(
            context,
            ref,
            entries,
          )?.call({entry.id});
          if (added == true && mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('已更新收藏')));
          }
        case 'export':
          await exportSelectedComics(context, ref, {entry.id});
        case 'delete':
          final confirmed = await showConfirmationDialog(
            context,
            title: '删除《${entry.title}》？',
            confirmLabel: '删除',
            destructive: true,
          );
          if (confirmed == true && mounted) {
            await ref.read(localViewModelProvider.notifier).delete({entry.id});
          }
      }
    } catch (error, stack) {
      _showError('操作失败', error, stack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final downloaded = ref.watch(downloadedChaptersProvider);
    final downloads = ref.watch(downloadRepositoryProvider);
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
    final catalog = ref.watch(importedComicsRepositoryProvider);
    final busyMessage = ref.watch(localViewModelProvider);
    return Consumer(
      builder: (context, ref, _) {
        final sourceNames = ref.watch(sourceNamesProvider);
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
                    sourceNames[group.first.comic.sourceId] ??
                    group.first.comic.sourceId,
              ),
          for (final comic in comics.asData?.value ?? <ImportedComic>[])
            ComicListEntry(
              id: comic.id,
              identity: ComicIdentity.local(comic.id),
              title: comic.title,
              summary: comic.summary,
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
          onFailure: (action, error, stack) =>
              _log.failure('local', action, error, stack),
          title: '本地',
          showSelectionAction: true,
          onEntryLongPress: (id, position) => _showMenu(
            visibleEntries.firstWhere((entry) => entry.id == id),
            visibleEntries,
            position,
          ),
          entries: ref
              .watch(comicDisplayProvider)
              .prepare(
                ref.watch(comicAnnotationsProvider).decorate(visibleEntries),
              ),
          onAddToFavorites: favoriteAddAction(context, ref, visibleEntries),
          onExport: (ids) => exportSelectedComics(context, ref, ids),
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
          error: error == null ? null : '无法加载本地漫画',
          onRetry: () {
            ref.read(localViewModelProvider.notifier).retry();
            ref.invalidate(downloadedChaptersProvider);
            ref.invalidate(favoritesSnapshotProvider);
            ref.invalidate(historyEntriesProvider);
          },
          busyMessage: busyMessage,
          onDelete: (ids) async {
            await ref.read(localViewModelProvider.notifier).delete(ids);
          },
          deleteTitle: (count) => '删除 $count 本漫画？',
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
