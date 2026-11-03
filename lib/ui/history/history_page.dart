import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../favorites/favorites_controller.dart';
import '../local/local_controller.dart';
import '../shared/comic_list.dart';
import '../shared/content_controller.dart';
import '../shared/library_content.dart';
import '../shared/library_metadata.dart';
import 'history_controller.dart';

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _presentation = LibraryContent();

  @override
  Widget build(BuildContext context) {
    final content = ref.watch(readingContentProvider);
    final history = ref.watch(historyEntriesProvider);
    return LibraryView(
      builder: (context, metadata) {
        final entries = history.asData?.value ?? [];
        final resolved = content.asData?.value;
        final error = content.error ?? history.error ?? metadata.error;
        final listEntries = [
          for (final entry in entries)
            ComicListEntry(
              id: entry.identity.key,
              identity: entry.identity,
              title: entry.summary.title,
              summary: entry.summary,
              cover: _presentation.cover(
                resolved,
                entry.identity,
                summary: entry.summary,
              ),
              coverLabel: '${entry.pageIndex + 1}/${entry.pageCount}',
              badge: entry.source == 'local'
                  ? 'Local'
                  : metadata.sources?.installed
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
          entries: metadata.decorate(listEntries),
          onAddToFavorites: metadata.addAction(context, listEntries),
          onRefreshInformation: (comic) async {
            await ref.read(comicsProvider).refreshInformation(comic);
          },
          loading:
              error == null &&
              (content.isLoading || history.isLoading || metadata.loading),
          error: error == null ? null : '无法加载历史：$error',
          onRetry: () {
            ref.invalidate(localComicsProvider);
            ref.invalidate(readingContentProvider);
            ref.invalidate(historyEntriesProvider);
            ref.invalidate(favoritesSnapshotProvider);
          },
          emptyText: '暂无阅读历史',
          onDelete: (ids) async {
            await ref
                .read(historyProvider)
                ?.delete(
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
