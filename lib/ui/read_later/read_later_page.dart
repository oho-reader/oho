import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';

class ReadLaterPage extends ConsumerWidget {
  const ReadLaterPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final log = ref.read(appLogProvider);
    final queue = ref.watch(readLaterEntriesProvider);
    final entries = queue.asData?.value ?? [];
    final content = ref.watch(comicRepositoryProvider);
    final sourceNames = ref.watch(sourceNamesProvider);
    final annotations = ref.watch(comicAnnotationsProvider);
    return ComicListPage(
      onFailure: (action, error, stack) =>
          log.error('readLater', action, error: error, stack: stack),
      key: const PageStorageKey('read-later'),
      title: '稍后再看',
      entryMenuActions: (entry) => [
        PopupMenuItem(value: entry.onOpen, child: const Text('查看详情')),
      ],
      entryDeleteLabel: '移出稍后再看',
      entries: ref
          .watch(comicDisplayProvider)
          .prepare(
            annotations.decorate([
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
                  badge: sourceNames[comic.sourceId] ?? comic.sourceId,
                  onOpen: () => openComicDetail(context, comic),
                ),
            ]),
          ),
      onRefreshInformation: (comic) async {
        await ref.read(refreshComicInformationProvider)(comic);
      },
      loading: queue.isLoading,
      error: queue.hasError ? '无法加载稍后再看' : null,
      onRetry: () => ref.invalidate(readLaterEntriesProvider),
      onDelete: (ids) async {
        await ref.read(deleteReadLaterEntriesProvider)(
          entries
              .where((comic) => ids.contains(comic.identity.key))
              .map((comic) => comic.identity),
        );
      },
      deleteTitle: (count) => '移除 $count 部作品？',
      deleteMessage: '',
    );
  }
}
