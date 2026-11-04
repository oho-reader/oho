import 'package:oho/ui/core/comics/cover.dart';
import 'package:oho/ui/core/comics/list/selection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/comic_detail/page.dart';
import 'package:oho/ui/core/comics/state.dart';
import 'package:oho/ui/core/comics/list/item.dart';
import 'package:oho/ui/core/comics/annotations.dart';

class ReadLaterPage extends ConsumerWidget {
  const ReadLaterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(readLaterEntriesProvider);
    final entries = queue.asData?.value ?? [];
    final content = ref.watch(comicsProvider);
    final sources = ref.watch(sourceCatalogProvider);
    return Consumer(
      builder: (context, ref, _) => ComicListPage(
        key: const PageStorageKey('read-later'),
        title: '稍后再看',
        entries: ref.watch(comicAnnotationsProvider).decorate([
          for (final comic in entries)
            ComicListEntry(
              id: comic.identity.key,
              identity: comic.identity,
              title: comic.title,
              summary: comic,
              cover: comicIdentityCover(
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
          await ref.read(refreshComicInformationProvider)(comic);
        },
        loading: queue.isLoading,
        error: queue.hasError ? '无法加载稍后再看：${queue.error}' : null,
        onRetry: () => ref.invalidate(readLaterEntriesProvider),
        onDelete: (ids) async {
          await ref.read(deleteReadLaterEntriesProvider)(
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
