import 'package:oho/app/providers.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/categories/categories.dart';
import '../../models/comics/comics.dart';
import '../comic_detail/comic_detail_page.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import '../shared/comic_pagination_bar.dart';
import '../shared/source_filter_sheet.dart';
import 'category_list_controller.dart';

class CategoryListPage extends ConsumerWidget {
  const CategoryListPage({super.key, required this.entry});
  final CategoryEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = categoryListControllerProvider(entry);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final catalog = ref.watch(categoryCatalogProvider);
    final page = state.current;
    final source = catalog.value?.entries
        .where((source) => source.id == entry.source.id)
        .firstOrNull;
    final currentEntry = source == null
        ? entry
        : CategoryEntry(source, entry.title, entry.target);
    return Scaffold(
      appBar: AppBar(
        title: Text(entry.title),
        actions: [
          if (source != null && source.filters.isNotEmpty)
            IconButton(
              tooltip: '筛选与排序',
              icon: const Icon(Icons.tune),
              onPressed: () async {
                final values = await showSourceFilters(
                  context,
                  groups: source.filters,
                  values: catalog.value!.model.filtersFor(source),
                );
                if (context.mounted && values != null) {
                  controller.setFilters(values);
                }
              },
            ),
          IconButton(
            tooltip: '刷新',
            onPressed: state.loading ? null : controller.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('$error')),
        data: (catalog) => Column(
          children: [
            if (state.loading) const LinearProgressIndicator(),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      state.error!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    TextButton(
                      onPressed: state.loading ? null : controller.retry,
                      child: const Text('重试'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: controller.refresh,
                child: page == null || page.items.isEmpty
                    ? ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        children: [
                          if (!state.loading && state.error == null)
                            const Padding(
                              padding: EdgeInsets.all(48),
                              child: Center(child: Text('暂无漫画')),
                            ),
                        ],
                      )
                    : ComicList(
                        physics: const AlwaysScrollableScrollPhysics(),
                        key: PageStorageKey(
                          'category-list/${entry.source.id}/${entry.title}/${state.index}/${state.generation}',
                        ),
                        entries: [
                          for (final comic in page.items)
                            ComicListEntry(
                              id: comic.id,
                              title: comic.title,
                              cover: _CategoryCover(
                                key: ValueKey('${comic.id}/${comic.coverUrl}'),
                                catalog: catalog!,
                                entry: currentEntry,
                                comic: comic,
                              ),
                              onOpen: () => openComicDetail(context, comic),
                              footer: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (comic.authors.isNotEmpty)
                                    Text(
                                      comic.authors.join('、'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  if (comic.tagNames.isNotEmpty)
                                    Text(
                                      comic.tagNames.join(' · '),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
            ),
            ComicPaginationBar(
              state: state,
              onPrevious: controller.previous,
              onNext: controller.next,
              onJump: controller.jumpTo,
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryCover extends StatefulWidget {
  const _CategoryCover({
    super.key,
    required this.catalog,
    required this.entry,
    required this.comic,
  });
  final CategoryService catalog;
  final CategoryEntry entry;
  final ComicSummary comic;
  @override
  State<_CategoryCover> createState() => _CategoryCoverState();
}

class _CategoryCoverState extends State<_CategoryCover> {
  late final Future<Uint8List>? _bytes = widget.comic.coverUrl == null
      ? null
      : Future.sync(() => widget.catalog.readCover(widget.entry, widget.comic));
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
