import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../comic_detail/comic_detail_page.dart';
import '../shared/comic_list.dart';
import '../shared/library_content.dart';
import '../shared/library_metadata.dart';
import 'read_later_controller.dart';

class ReadLaterPage extends ConsumerWidget {
  const ReadLaterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(readLaterEntriesProvider);
    final entries = queue.asData?.value ?? [];
    final content = ref.watch(comicsProvider);
    final sources = ref.watch(sourceCatalogProvider);
    final presentation = LibraryContent();
    return LibraryView(
      builder: (context, metadata) => ComicListPage(
        key: const PageStorageKey('read-later'),
        title: '稍后再看',
        entries: metadata.decorate([
          for (final comic in entries)
            ComicListEntry(
              id: comic.identity.key,
              identity: comic.identity,
              title: comic.title,
              summary: comic,
              cover: presentation.cover(
                content,
                comic.identity,
                summary: comic,
              ),
              badge: comic.sourceId == 'local'
                  ? 'Local'
                  : sources?.installed
                            .where((s) => s.manifest.id == comic.sourceId)
                            .firstOrNull
                            ?.manifest
                            .name ??
                        comic.sourceId,
              onOpen: () => openComicDetail(context, comic),
            ),
        ]),
        onRefreshInformation: (comic) async {
          await ref.read(comicsProvider).refreshInformation(comic);
        },
        loading: queue.isLoading,
        error: queue.hasError ? '无法加载稍后再看：${queue.error}' : null,
        onRetry: () => ref.invalidate(readLaterEntriesProvider),
        emptyText: '暂无稍后再看的作品',
        onDelete: (ids) async {
          await ref
              .read(readLaterProvider)
              ?.delete(
                entries
                    .where((comic) => ids.contains(comic.identity.key))
                    .map((comic) => comic.identity),
              );
        },
        deleteTitle: (count) => '移除 $count 部作品？',
        deleteMessage: '仅从稍后再看中移除，不影响收藏、下载和阅读历史。',
      ),
    );
  }
}
