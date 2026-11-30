import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/comic_export_coordinator.dart';
import 'package:oho/domain/chapter_directory.dart';
import 'package:oho/domain/chapter.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/imported_comic.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/local/comic_export_dialog.dart';
import 'package:oho/ui/local/local_view_model.dart';
import 'package:oho/ui/reader/reading_navigation.dart';

class LocalChaptersPage extends ConsumerStatefulWidget {
  const LocalChaptersPage({super.key, required this.comic});
  final ComicSummary comic;

  @override
  ConsumerState<LocalChaptersPage> createState() => _LocalChaptersPageState();
}

class _LocalChaptersPageState extends ConsumerState<LocalChaptersPage> {
  bool _opening = false;

  Future<void> _open(
    String id,
    List<ChapterInfo> chapters,
    ImportedComic? imported,
  ) async {
    if (_opening) return;
    _opening = true;
    final log = ref.read(appLogProvider);
    try {
      final downloads = ref.read(downloadRepositoryProvider);
      final catalog = ref.read(importedComicsRepositoryProvider);
      final directory = ChapterDirectory(
        (_) async => {
          'items': [for (final chapter in chapters) chapter.toJson()],
          'nextCursor': null,
        },
      );
      await ReadingNavigation(
        log: log,
        history: ref.read(historyRepositoryProvider),
        readLater: ref.read(readLaterRepositoryProvider),
      ).open(
        context,
        comic: widget.comic.identity,
        summary: widget.comic,
        explicitChapterId: id,
        chapterDirectory: directory,
        adjacentChapter: directory.adjacent,
        loadChapter: (id) => imported == null
            ? downloads!.chapter(widget.comic.identity, id)
            : catalog!.chapter(imported, id),
      );
    } catch (error, stack) {
      log.error(
        'reader',
        'Open local chapter failed',
        error: error,
        stack: stack,
        sourceId: widget.comic.sourceId,
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final log = ref.read(appLogProvider);
    final comic = widget.comic;
    final local = ref.watch(localComicsProvider);
    final downloaded = ref.watch(downloadedChaptersProvider);
    final downloads = ref.watch(downloadRepositoryProvider);
    final imported = local.asData?.value
        .where((item) => item.id == comic.id)
        .firstOrNull;
    final chapters =
        comic.sourceId == 'local'
              ? <ChapterInfo>[
                  for (var i = 0; i < (imported?.chapters.length ?? 0); i++)
                    ChapterInfo(
                      id: imported!.chapters[i].id,
                      title: imported.chapters[i].title,
                      order: i,
                    ),
                ]
              : <ChapterInfo>[
                  for (final content
                      in downloaded.asData?.value ?? downloads?.chapters ?? [])
                    if (content.comic.identity.key == comic.identity.key)
                      content.chapter,
                ]
          ..sort((a, b) => a.order.compareTo(b.order));
    final error = comic.sourceId == 'local' ? local.error : downloaded.error;
    return ComicListPage(
      onFailure: (action, error, stack) =>
          log.error('local', action, error: error, stack: stack),
      title: comic.title,
      loading: comic.sourceId == 'local' && local.isLoading,
      error: error == null ? null : '无法加载本地章节',
      onRetry: () {
        ref.invalidate(localComicsProvider);
        ref.invalidate(downloadedChaptersProvider);
      },
      busyMessage: ref.watch(localViewModelProvider),
      entries: [
        for (final chapter in chapters)
          ComicListEntry(
            id: chapter.id,
            title: chapter.title,
            cover: const SizedBox.shrink(),
            onOpen: () => _open(chapter.id, chapters, imported),
          ),
      ],
      entryBuilder: (entry, selected, onTap, onLongPress) => ListTile(
        key: ValueKey(entry.id),
        title: Text(entry.title),
        selected: selected,
        selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
        onTap: onTap,
        onLongPress: onLongPress,
      ),
      onExport: (ids) => exportSelectedComics(
        context,
        ref,
        {},
        selection: [
          ComicExportItem(comic.identity.key, comic.title, [
            for (final chapter in chapters)
              if (ids.contains(chapter.id)) chapter.id,
          ]),
        ],
      ),
      deleteTitle: (count) => count == chapters.length
          ? '删除全部 $count 个章节并移除本地漫画？'
          : '删除 $count 个章节？',
      deleteMessage: '',
      onDelete: (ids) async {
        final removed = await ref
            .read(localViewModelProvider.notifier)
            .deleteChapters(comic.identity, ids);
        if (removed && context.mounted) Navigator.of(context).pop();
      },
    );
  }
}
