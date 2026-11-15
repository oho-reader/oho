import 'package:oho/data/providers.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/ui/reader/reading_navigation.dart';
import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _presentation = ComicNavigation();
  bool _opening = false;

  Future<void> _continueReading(ComicSummary comic) async {
    if (_opening) return;
    final content = ref.read(readingContentProvider).asData?.value;
    if (content == null) return;
    _opening = true;
    final log = ref.read(appLogProvider);
    try {
      final directory = content.directory(
        comic.identity,
        gallery: comic.readingMode == 'gallery',
      );
      await ReadingNavigation(
        log: log,
        history: ref.read(historyRepositoryProvider),
        readLater: ref.read(readLaterRepositoryProvider),
      ).open(
        context,
        comic: comic.identity,
        summary: comic,
        loadChapter: (id) => content.chapter(comic.identity, id),
        chapterDirectory: directory,
        adjacentChapter: directory.adjacent,
      );
    } catch (error, stack) {
      log.failure(
        'reader',
        'Continue reading from history failed',
        error,
        stack,
        sourceId: comic.sourceId,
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
    final content = ref.watch(readingContentProvider);
    final history = ref.watch(historyEntriesProvider);
    final annotations = ref.watch(comicAnnotationsProvider);
    final sourceNames = ref.watch(sourceNamesProvider);
    final entries = history.asData?.value ?? [];
    final resolved = content.asData?.value;
    final error = content.error ?? history.error ?? annotations.error;
    final listEntries = [
      for (final entry in entries)
        ComicListEntry(
          id: entry.identity.key,
          identity: entry.identity,
          title: entry.summary.title,
          summary: entry.summary,
          cover: comicIdentityCover(
            resolved,
            entry.identity,
            summary: entry.summary,
          ),
          footer: '第 ${entry.chapterNumber} 章 - 第 ${entry.pageIndex + 1} 页',
          badge: sourceNames[entry.source] ?? entry.source,
          onOpen: () => _presentation.open(
            context,
            ref,
            resolved,
            entry.identity,
            title: entry.summary.title,
            summary: entry.summary,
          ),
        ),
    ];
    return ComicListPage(
      onFailure: (action, error, stack) =>
          log.failure('history', action, error, stack),
      key: const PageStorageKey('history'),
      title: '历史',
      entryMenuActions: (entry) => [
        PopupMenuItem(
          value: () => _continueReading(entry.summary!),
          child: const Text('继续阅读'),
        ),
        if (entry.summary!.sourceId != 'local')
          PopupMenuItem(value: entry.onOpen, child: const Text('查看详情')),
      ],
      entryDeleteLabel: '删除历史',
      entries: ref
          .watch(comicDisplayProvider)
          .prepare(annotations.decorate(listEntries)),
      onAddToFavorites: favoriteAddAction(context, ref, listEntries),
      onRefreshInformation: (comic) async {
        await ref.read(refreshComicInformationProvider)(comic);
      },
      loading:
          error == null &&
          (content.isLoading || history.isLoading || annotations.loading),
      error: error == null ? null : '无法加载历史',
      onRetry: () {
        ref.invalidate(localComicsProvider);
        ref.invalidate(readingContentProvider);
        ref.invalidate(historyEntriesProvider);
        ref.invalidate(favoritesSnapshotProvider);
      },
      onDelete: (ids) async {
        await ref.read(deleteHistoryEntriesProvider)(
          entries
              .where((entry) => ids.contains(entry.identity.key))
              .map((entry) => entry.identity),
        );
      },
      deleteTitle: (count) => '删除 $count 条历史？',
      deleteMessage: '',
    );
  }
}
