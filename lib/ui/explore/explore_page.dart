import 'package:oho/app/providers.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/comics/comics.dart';
import '../../services/explore/explore.dart';
import '../comic_detail/comic_detail_page.dart';
import '../shared/comic_cover.dart';
import '../shared/comic_list.dart';
import '../shared/comic_pagination_bar.dart';
import '../shared/source_filter_sheet.dart';
import 'explore_controller.dart';

class ExplorePage extends ConsumerStatefulWidget {
  const ExplorePage({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  ConsumerState<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends ConsumerState<ExplorePage> {
  bool _showRefresh = false;

  bool _onScroll(UserScrollNotification notification) {
    if (notification.depth != 0 ||
        notification.metrics.axis != Axis.vertical ||
        notification.direction == ScrollDirection.idle) {
      return false;
    }
    final show = notification.direction == ScrollDirection.forward;
    _setRefreshVisible(show);
    return false;
  }

  void _setRefreshVisible(bool show) {
    if (show != _showRefresh) setState(() => _showRefresh = show);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(exploreCatalogProvider);
    final view = ref.watch(exploreControllerProvider);
    final controller = ref.read(exploreControllerProvider.notifier);
    controller.setActive(ModalRoute.isCurrentOf(context) ?? true);
    final tab = view.selected;
    final entry = view.entries
        .where((entry) => entry.key == view.selectedKey)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('探索'),
        actions: [
          if (entry != null && entry.filterGroups.isNotEmpty)
            IconButton(
              tooltip: '筛选与排序',
              icon: const Icon(Icons.tune),
              onPressed: () async {
                final values = await showSourceFilters(
                  context,
                  groups: entry.filterGroups,
                  values: controller.filters,
                );
                if (mounted &&
                    values != null &&
                    ref.read(exploreControllerProvider).selectedKey ==
                        entry.key) {
                  controller.setFilters(values);
                }
              },
            ),
          IconButton(
            tooltip: '设置',
            onPressed: widget.onOpenSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
        bottom: view.entries.isEmpty
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: SizedBox(
                  height: 48,
                  child: DefaultTabController(
                    key: ValueKey(
                      Object.hashAll([
                        ...view.entries.map((entry) => entry.key),
                        view.selectedKey,
                      ]),
                    ),
                    length: view.entries.length,
                    initialIndex: view.entries.indexWhere(
                      (entry) => entry.key == view.selectedKey,
                    ),
                    child: TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      onTap: (index) =>
                          controller.select(view.entries[index].key),
                      tabs: [
                        for (final entry in view.entries)
                          Tab(text: entry.label),
                      ],
                    ),
                  ),
                ),
              ),
      ),
      floatingActionButton: _showRefresh && view.selectedKey != null
          ? FloatingActionButton(
              tooltip: '刷新',
              onPressed: tab?.loading == true ? null : controller.refresh,
              child: const Icon(Icons.refresh),
            )
          : null,
      bottomNavigationBar:
          catalog.hasValue && view.entries.isNotEmpty && tab != null
          ? ComicPaginationBar(
              key: ValueKey(view.selectedKey),
              state: tab,
              onPrevious: controller.previous,
              onNext: controller.next,
              onJump: controller.jumpTo,
            )
          : null,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (details) {
          final delta = details.primaryDelta ?? 0;
          if (delta != 0) _setRefreshVisible(delta > 0);
        },
        child: NotificationListener<UserScrollNotification>(
          onNotification: _onScroll,
          child: catalog.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => _ErrorMessage(
              message: '$error',
              onRetry: () => ref.invalidate(exploreCatalogProvider),
            ),
            data: (catalog) {
              if (view.entries.isEmpty) return const SizedBox.expand();
              final page = tab?.current;
              if (tab == null) {
                return const Center(child: CircularProgressIndicator());
              }
              return Column(
                children: [
                  if (tab.loading && page != null)
                    const LinearProgressIndicator(),
                  if (tab.error != null)
                    _ErrorMessage(
                      message: tab.error!,
                      onRetry: controller.retry,
                    ),
                  Expanded(
                    child: page == null
                        ? tab.loading
                              ? const Center(child: CircularProgressIndicator())
                              : const SizedBox.expand()
                        : page.items.isEmpty
                        ? const Center(child: Text('暂无漫画'))
                        : ComicList(
                            key: PageStorageKey(
                              '${view.selectedKey}/${tab.index}/${tab.generation}',
                            ),
                            entries: [
                              for (final comic in page.items)
                                ComicListEntry(
                                  id: comic.id,
                                  title: comic.title,
                                  cover: _SourceCover(
                                    key: ValueKey(
                                      '${comic.sourceId}/${comic.id}/${comic.coverUrl}',
                                    ),
                                    catalog: catalog!,
                                    comic: comic,
                                  ),
                                  onOpen: () => openComicDetail(context, comic),
                                  footer: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (comic.authors.isNotEmpty)
                                        Text(
                                          comic.authors.join('、'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyMedium,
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
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ErrorMessage extends StatelessWidget {
  const _ErrorMessage({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        TextButton(onPressed: onRetry, child: const Text('重试')),
      ],
    ),
  );
}

class _SourceCover extends StatefulWidget {
  const _SourceCover({super.key, required this.catalog, required this.comic});
  final ExploreService catalog;
  final ComicSummary comic;

  @override
  State<_SourceCover> createState() => _SourceCoverState();
}

class _SourceCoverState extends State<_SourceCover> {
  late final Future<Uint8List>? _bytes = widget.comic.coverUrl == null
      ? null
      : widget.catalog.readCover(widget.comic);

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    initialData: widget.comic.coverUrl == null
        ? null
        : widget.catalog.cachedCover(widget.comic),
    builder: (_, snapshot) => ComicCover.snapshot(snapshot),
  );
}
