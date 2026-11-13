import 'package:oho/ui/core/comics/comic_list.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_display.dart';

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/category_repository.dart';
import 'package:oho/data/preferences/search_filter_preferences.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/categories/category_list_view_model.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/search/search_page.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_filters.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_pagination_bar.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/comics/source_filter_dialog.dart';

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

  Widget _buildPage(BuildContext context, SearchFilterPreferences settings) {
    bool hides(ComicSummary comic) => settings.hides(
      comic,
      display: ref
          .read(sourceRepositoryProvider)
          ?.registry
          .display(comic.sourceId),
    );
    final provider = categoryListViewModelProvider(entry);
    final view = ref.watch(provider);
    final state = view.pagination;
    final controller = ref.read(provider.notifier);
    final annotations = ref.watch(comicAnnotationsProvider);
    final display = ref.watch(comicDisplayProvider);
    final catalog = ref.watch(categoryRepositoryProvider).unwrapPrevious();
    final page = state.current;
    final items =
        page?.items
            .where((comic) => !_filterEnabled || !hides(comic))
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
                        matchCount: page?.items.where(hides).length ?? 0,
                      );
                      if (mounted && values != null) {
                        setState(() => _filterEnabled = values.filterEnabled);
                        if (!mapEquals(values.values, view.filters)) {
                          controller.setFilters(values.values);
                        }
                      }
                    },
            ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_vert),
            onSelected: (action) {
              switch (action) {
                case 'refresh':
                  controller.refresh();
                case 'search':
                  Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => SearchPage(initialQuery: entry.title),
                    ),
                  );
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'refresh',
                enabled: !state.loading,
                child: const ListTile(
                  leading: Icon(Icons.refresh),
                  title: Text('刷新'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem(
                value: 'search',
                child: ListTile(
                  leading: Icon(Icons.search),
                  title: Text('在搜索页打开'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: catalog.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '$error',
          onRetry: () => ref.invalidate(categoryRepositoryProvider),
        ),
        data: (catalog) => LoadingOverlay(
          loading: state.loading,
          error: state.error,
          onRetry: controller.retry,
          child: Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: controller.refresh,
                  child: page == null || page.items.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [],
                        )
                      : ComicList(
                          physics: const AlwaysScrollableScrollPhysics(),
                          key: PageStorageKey(
                            'category-list/${entry.source.id}/${entry.title}/${state.index}/${state.generation}',
                          ),
                          entries: display.prepare(
                            annotations.decorate([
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
                                  scene: ComicListScene.source,
                                ),
                            ]),
                          ),
                        ),
                ),
              ),
              ComicPaginationBar(
                state: state,
                onPrevious: controller.previous,
                onNext: controller.next,
                onJump: controller.jumpTo,
                onSeek: controller.seek,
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
  final CategoryRepository catalog;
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
