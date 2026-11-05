import 'package:oho/ui/core/comics/list/selection.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/favorites/editing.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/core/comics/annotations.dart';

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _presentation = ComicNavigation();

  @override
  Widget build(BuildContext context) {
    final content = ref.watch(readingContentProvider);
    final history = ref.watch(historyEntriesProvider);
    return Consumer(
      builder: (context, ref, _) {
        final entries = history.asData?.value ?? [];
        final resolved = content.asData?.value;
        final error =
            content.error ??
            history.error ??
            ref.watch(comicAnnotationsProvider).error;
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
              badge: entry.source == 'local'
                  ? 'Local'
                  : ref
                            .watch(sourceCatalogProvider)
                            ?.installed
                            .where((s) => s.manifest.id == entry.source)
                            .firstOrNull
                            ?.manifest
                            .name ??
                        entry.source,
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
          key: const PageStorageKey('history'),
          title: '历史',
          entries: ref.watch(comicAnnotationsProvider).decorate(listEntries),
          onAddToFavorites: favoriteAddAction(context, ref, listEntries),
          onRefreshInformation: (comic) async {
            await ref.read(refreshComicInformationProvider)(comic);
          },
          loading:
              error == null &&
              (content.isLoading ||
                  history.isLoading ||
                  ref.watch(comicAnnotationsProvider).loading),
          error: error == null ? null : '无法加载历史：$error',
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
          deleteMessage: '将同时清除所选漫画的阅读进度，此操作不可撤销。漫画文件不受影响。',
        );
      },
    );
  }
}
