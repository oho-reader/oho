import 'package:oho/app/providers.dart';

import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show mapEquals;

import '../../services/categories/categories.dart';
import '../../models/comics/comics.dart';
import '../../models/search/search_settings.dart';
import '../shared/comic_filter.dart';
import '../comic_detail/comic_detail_page.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import '../shared/library_metadata.dart';
import '../shared/comic_pagination_bar.dart';
import '../shared/source_filter_sheet.dart';
import '../shared/loading_overlay.dart';
import 'category_list_controller.dart';

class CategoryListPage extends ConsumerStatefulWidget {
  const CategoryListPage({super.key, required this.entry});
  final CategoryEntry entry;

  @override
  ConsumerState<CategoryListPage> createState() => _CategoryListPageState();
}

class _CategoryListPageState extends ConsumerState<CategoryListPage> {
  bool _filterEnabled = true;
  CategoryEntry get entry => widget.entry;

  @override
  Widget build(BuildContext context) => ComicFilterBuilder(builder: _buildPage);

  Widget _buildPage(BuildContext context, SearchSettingsModel settings) {
    final provider = categoryListControllerProvider(entry);
    final view = ref.watch(provider);
    final state = view.pagination;
    final controller = ref.read(provider.notifier);
    final catalog = ref.watch(categoryCatalogProvider);
    final page = state.current;
    final items =
        page?.items
            .where((comic) => !_filterEnabled || !settings.hides(comic))
            .toList() ??
        <ComicSummary>[];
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
          if (source != null)
            IconButton(
              tooltip: '筛选与排序',
              icon: const Icon(Icons.tune),
              onPressed: state.loading
                  ? null
                  : () async {
                      final values = await showSourceFilters(
                        context,
                        groups: view.groups,
                        values: view.filters,
                        filterEnabled: _filterEnabled,
                        matchCount:
                            page?.items.where(settings.hides).length ?? 0,
                      );
                      if (mounted && values != null) {
                        setState(() => _filterEnabled = values.filterEnabled);
                        if (!mapEquals(values.values, view.filters)) {
                          controller.setFilters(values.values);
                        }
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
        data: (catalog) => LoadingOverlay(
          loading: state.loading,
          child: Column(
            children: [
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
                      : LibraryComicList(
                          physics: const AlwaysScrollableScrollPhysics(),
                          key: PageStorageKey(
                            'category-list/${entry.source.id}/${entry.title}/${state.index}/${state.generation}',
                          ),
                          entries: [
                            for (final comic in items)
                              ComicListEntry(
                                id: comic.id,
                                identity: comic.identity,
                                title: comic.title,
                                summary: comic,
                                cover: _CategoryCover(
                                  key: ValueKey(
                                    '${comic.id}/${comic.coverUrl}',
                                  ),
                                  catalog: catalog!,
                                  entry: currentEntry,
                                  comic: comic,
                                ),
                                onOpen: () => openComicDetail(context, comic),
                                useSourceMetadata: true,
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
